--!strict
-- Investigations: evidence links people to incidents (Addendum v1 s6).
--
-- A robbery or an assault (someone shot down) leaves evidence at the scene for LAW players to collect:
--   Footage  (robbery only, at the store, appears ~30s after): a vague description ("Suspect: <body color>
--            clothing, fled toward <direction>") and, if the robber drove off within 30s, the GETAWAY PLATE.
--            Never a name.
--   Casings  (assault): 1-3 shell casings. Server records the shooter's UserId. Collected, they become a
--            "ballistics" item that matches only once the officer holds an identity grant on that person.
--   Witness  (robbery / assault): vague tone-of-clothing and heading. Nothing else.
-- Uncollected items vanish after 15 minutes. Collected evidence is attached to the incident (server side)
-- and shown on the MDT incident view to law players.
--
-- Linking: a collected getaway plate marks the driver as a suspect of that incident; ballistics marks the
-- shooter once the officer has an identity grant on them. incident.suspects is server memory only. A link
-- never makes anyone detainable by itself: the officer must also have been SHOWN the match on the MDT person
-- result ("Evidence match: <ref> ..."), see IncidentService.suspectLinkKnown (used by Grounds and warrants).
-- There is no "no match" answer anywhere, so nothing can be probed.
--
-- No money or XP for officers: collecting only bumps the "evidence" service stat.
-- Admin: ":evidence [name]" spawns test evidence at your position for a fake incident.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authorization = require(script.Parent.Authorization)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local VehicleService = require(script.Parent.VehicleService)
local Util = require(ReplicatedStorage.Shared.Util)

local EXPIRY = 900 -- uncollected items disappear after 15 minutes
local TRACK_SECONDS = 30 -- how long we watch the culprit for a getaway car and a heading
local COLLECT_RANGE = 14
local RETENTION = 3600 -- how long an incident's collected evidence stays on file
local MIN_FLEE_DISTANCE = 15

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

type Kind = "footage" | "casings" | "witness"

-- Server-only knowledge about one crime scene
type Scene = {
	culpritId: number,
	origin: Vector3,
	lastPos: Vector3,
	plate: string?, -- getaway car's plate, once seen
	torso: Color3?,
	shots: number,
}

type Item = {
	kind: Kind,
	incidentId: number,
	scene: Scene,
	part: BasePart,
	taken: boolean,
}

type Collected = {
	kind: Kind,
	text: string,
	by: number, -- officer userId
	plate: string?,
	shooterId: number?,
}

type Case = {
	ref: string,
	category: string,
	created: number,
	items: { Collected },
}

local EvidenceService = {}

local items: { [BasePart]: Item } = {}
local cases: { [number]: Case } = {}
local folder: Folder? = nil

local now = Util.now

local COLORS: { { name: string, color: Color3 } } = {
	{ name = "white", color = Color3.fromRGB(240, 240, 240) },
	{ name = "black", color = Color3.fromRGB(25, 25, 25) },
	{ name = "grey", color = Color3.fromRGB(130, 130, 130) },
	{ name = "red", color = Color3.fromRGB(200, 40, 40) },
	{ name = "orange", color = Color3.fromRGB(235, 130, 40) },
	{ name = "yellow", color = Color3.fromRGB(235, 215, 70) },
	{ name = "green", color = Color3.fromRGB(60, 160, 70) },
	{ name = "blue", color = Color3.fromRGB(50, 90, 200) },
	{ name = "purple", color = Color3.fromRGB(130, 70, 170) },
	{ name = "brown", color = Color3.fromRGB(110, 75, 45) },
	{ name = "tan", color = Color3.fromRGB(205, 175, 130) },
	{ name = "pink", color = Color3.fromRGB(230, 140, 170) },
}

local function colorName(c: Color3?): string
	if not c then
		return "unclear"
	end
	local best = "unclear"
	local bestDistance = math.huge
	for _, entry in COLORS do
		local d = (entry.color.R - c.R) ^ 2 + (entry.color.G - c.G) ^ 2 + (entry.color.B - c.B) ^ 2
		if d < bestDistance then
			bestDistance = d
			best = entry.name
		end
	end
	return best
end

local function toneName(c: Color3?): string
	if not c then
		return "unremarkable"
	end
	local luminance = 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
	return if luminance < 0.35 then "dark" elseif luminance > 0.65 then "light" else "mid-tone"
end

local DIRECTIONS = { "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" }

local function heading(from: Vector3, to: Vector3): string
	local dx, dz = to.X - from.X, to.Z - from.Z
	if math.sqrt(dx * dx + dz * dz) < MIN_FLEE_DISTANCE then
		return "an unknown direction"
	end
	local degrees = math.deg(math.atan2(dx, -dz)) -- Roblox -Z is north
	return DIRECTIONS[(math.floor((degrees + 22.5) / 45) % 8) + 1]
end

local function torsoOf(player: Player): Color3?
	local character = player.Character
	local colors = character and character:FindFirstChildOfClass("BodyColors")
	return if colors then colors.TorsoColor3 else nil
end

local function carPlateOf(player: Player): string?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat and seat:IsA("VehicleSeat") then
		local model = seat:FindFirstAncestorOfClass("Model")
		if model and CollectionService:HasTag(model, "OCVehicle") then
			local plate = model:GetAttribute("Plate")
			if typeof(plate) == "string" then
				return plate
			end
		end
	end
	return nil
end

-- Watches the culprit for a short while: last known position and, if they drive off, the plate they drove
local function track(scene: Scene, culprit: Player)
	task.spawn(function()
		for _ = 1, TRACK_SECONDS do
			task.wait(1)
			if culprit.Parent ~= Players then
				return
			end
			local root = Util.rootOf(culprit)
			if root then
				scene.lastPos = root.Position
			end
			if not scene.plate then
				scene.plate = carPlateOf(culprit)
			end
		end
	end)
end

local function caseFor(incident: IncidentService.Incident): Case
	local case = cases[incident.id]
	if not case then
		case = { ref = incident.ref, category = incident.category, created = now(), items = {} }
		cases[incident.id] = case
	end
	return case
end

local function isOpen(incident: IncidentService.Incident?): boolean
	return incident ~= nil and incident.status ~= "resolved" and incident.status ~= "cancelled"
end

-- Marks a suspect link and (when the officer sees it) records that they were shown the match.
local function link(incident: IncidentService.Incident, officer: Player, targetId: number, why: string)
	if not incident.suspects[targetId] then
		incident.suspects[targetId] = true
		ModerationService.logInteraction(officer, `Evidence link {incident.ref} ({why})`, Players:GetPlayerByUserId(targetId))
	end
end

-- Lines for the MDT person result. Only ever called for someone the officer holds an identity grant on.
-- Returns nothing when there is no match: never a "no match" line.
function EvidenceService.matchLines(officer: Player, target: Player): { string }
	local lines: { string } = {}
	if not Util.isLaw(officer) or not Authorization.has(officer, target, "identity") then
		return lines
	end
	for incidentId, case in cases do
		local incident = IncidentService.get(incidentId)
		if not incident or not isOpen(incident) then
			continue
		end
		local labels: { [string]: boolean } = {}
		for _, item in case.items do
			if item.by ~= officer.UserId then
				continue
			end
			if item.kind == "casings" and item.shooterId == target.UserId then
				labels.ballistics = true
				link(incident, officer, target.UserId, "ballistics")
			elseif item.kind == "footage" and item.plate ~= nil and item.shooterId == target.UserId then
				labels["getaway vehicle"] = true
				link(incident, officer, target.UserId, "getaway vehicle")
			end
		end
		for label in labels do
			incident.linkSeen[`{officer.UserId}:{target.UserId}`] = true
			table.insert(lines, `Evidence match: {case.ref} {label}`)
		end
	end
	table.sort(lines)
	return lines
end

-- "Linked to <ref> (getaway vehicle)" for a plate, for officers who collected that footage
function EvidenceService.plateLinkLine(officer: Player, plate: string): string?
	for _, case in cases do
		for _, item in case.items do
			if item.by == officer.UserId and item.plate == plate then
				return `Linked to {case.ref} (getaway vehicle)`
			end
		end
	end
	return nil
end

local function findCase(ref: string): Case?
	local upper = string.upper(string.sub(ref, 1, 20))
	for _, case in cases do
		if case.ref == upper then
			return case
		end
	end
	return nil
end

-- Getaway plate on file for an incident ref (any law player can BOLO it from the incident view)
function EvidenceService.plateForRef(ref: string): string?
	local case = findCase(ref)
	if case then
		for _, item in case.items do
			if item.plate then
				return item.plate
			end
		end
	end
	return nil
end

export type View = { ref: string?, lines: { string }, plates: { string } }

-- MDT incident view. ref blank = the call you're on, else the latest case you collected for.
function EvidenceService.viewFor(officer: Player, ref: string?): View
	local case: Case? = nil
	if ref ~= nil and ref ~= "" then
		case = findCase(ref)
	else
		local assigned = IncidentService.assignedTo(officer)
		case = if assigned then cases[assigned.id] else nil
		if not case then
			local newest = -1
			for _, candidate in cases do
				for _, item in candidate.items do
					if item.by == officer.UserId and candidate.created > newest then
						newest = candidate.created
						case = candidate
					end
				end
			end
		end
	end
	if not case then
		return { ref = nil, lines = { "No evidence on file." }, plates = {} }
	end
	local lines = { `Evidence for {case.ref}:` }
	local plates: { string } = {}
	for _, item in case.items do
		table.insert(lines, `  {item.text}`)
		if item.plate and not table.find(plates, item.plate) then
			table.insert(plates, item.plate)
		end
	end
	return { ref = case.ref, lines = lines, plates = plates }
end

local function collect(officer: Player, item: Item)
	if not Util.isLaw(officer) or item.taken or not item.part.Parent then
		return
	end
	if not RateLimit.allow(officer, "EvidenceCollect", 2) then
		return
	end
	local root = Util.rootOf(officer)
	if not root or (root.Position - item.part.Position).Magnitude > COLLECT_RANGE then
		return
	end
	item.taken = true
	items[item.part] = nil
	item.part:Destroy()

	local incident = IncidentService.get(item.incidentId)
	if not incident or not isOpen(incident) then
		notify:FireClient(officer, "This scene has been released.")
		return
	end
	local scene = item.scene
	local record: Collected
	if item.kind == "footage" then
		local text = `Footage: Suspect: {colorName(scene.torso)} clothing, fled toward {heading(scene.origin, scene.lastPos)}`
		if scene.plate then
			text ..= `. Getaway vehicle plate {scene.plate}`
		end
		record = { kind = "footage", text = text, by = officer.UserId, plate = scene.plate, shooterId = if scene.plate then scene.culpritId else nil }
	elseif item.kind == "casings" then
		record = { kind = "casings", text = `Casings: {scene.shots} (ballistics on file)`, by = officer.UserId, shooterId = scene.culpritId }
	else
		record = {
			kind = "witness",
			text = `Witness: a person in {toneName(scene.torso)} clothing, last seen heading {heading(scene.origin, scene.lastPos)}`,
			by = officer.UserId,
		}
	end
	table.insert(caseFor(incident).items, record)
	incident.evidenceBy[officer.UserId] = true
	ProgressionService.recordStat(officer, nil, "evidence") -- service stat only
	ModerationService.logInteraction(officer, `Evidence collected: {item.kind} ({incident.ref})`, nil)
	notify:FireClient(officer, `Collected: {if item.kind == "footage" then "store camera footage" elseif item.kind == "casings" then "shell casings" else "witness statement"} ({incident.ref}). Details are in the MDT.`, 5)

	-- A getaway plate identifies the driver at the time of the crime (server only; the officer isn't told who)
	if record.kind == "footage" and record.plate then
		link(incident, officer, scene.culpritId, "getaway plate")
	end
	-- Ballistics match right away only if the officer already has an identity grant on the shooter
	if record.kind == "casings" then
		local shooter = Players:GetPlayerByUserId(scene.culpritId)
		if shooter and Authorization.has(officer, shooter, "identity") then
			for _, line in EvidenceService.matchLines(officer, shooter) do
				notify:FireClient(officer, line, 6)
			end
		end
	end
end

local function evidenceFolder(): Folder
	local existing = folder
	if existing and existing.Parent then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = "Evidence"
	created.Parent = workspace
	folder = created
	return created
end

local function spawnItem(kind: Kind, incident: IncidentService.Incident, scene: Scene, at: Vector3)
	local part = Instance.new("Part")
	part.Name = "Evidence" -- generic: nothing about who or what is in the name or attributes
	part.Size = if kind == "footage" then Vector3.new(1.2, 0.8, 1.2) else Vector3.new(0.7, 0.25, 0.7)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.Material = Enum.Material.Neon
	part.Color = if kind == "footage" then Color3.fromRGB(90, 160, 255) elseif kind == "casings" then Color3.fromRGB(230, 190, 70) else Color3.fromRGB(240, 240, 240)
	part.Position = at + Vector3.new(math.random(-30, 30) / 10, -2.5, math.random(-30, 30) / 10)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Collect evidence"
	prompt.ObjectText = if kind == "footage" then "Store camera" elseif kind == "casings" then "Shell casings" else "Witness"
	prompt.HoldDuration = 2
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = part

	local item: Item = { kind = kind, incidentId = incident.id, scene = scene, part = part, taken = false }
	items[part] = item
	prompt.Triggered:Connect(function(player)
		collect(player, item)
	end)
	CollectionService:AddTag(part, "EvidenceItem") -- clients hide it unless they are law
	part.Parent = evidenceFolder()
	task.delay(EXPIRY, function()
		if items[part] == item then
			items[part] = nil
			part:Destroy()
		end
	end)
end

local function newScene(culprit: Player, origin: Vector3, shots: number): Scene
	local scene: Scene = { culpritId = culprit.UserId, origin = origin, lastPos = origin, plate = nil, torso = torsoOf(culprit), shots = shots }
	track(scene, culprit)
	return scene
end

-- Keep the incident on the board long enough to follow the evidence up
local function holdOpen(incident: IncidentService.Incident)
	incident.lifetime = math.max(incident.lifetime or 0, EXPIRY + 120)
	IncidentService.touch(incident.id)
end

-- CrimeService calls this when a robbery completes
function EvidenceService.onRobbery(robber: Player, origin: Vector3, storeName: string)
	local existing = IncidentService.findBySubject(robber, "robbery")
	local incident: IncidentService.Incident = existing or IncidentService.create({
		audience = "police",
		category = "robbery",
		priority = 1,
		text = `Robbery: {storeName}`,
		position = origin,
		subject = robber,
	})
	holdOpen(incident)
	local scene = newScene(robber, origin, 0)
	spawnItem("witness", incident, scene, origin + Vector3.new(6, 0, 4))
	-- The camera needs a moment to be pulled, and the getaway window has to play out first
	task.delay(TRACK_SECONDS + 1, function()
		if isOpen(IncidentService.get(incident.id)) then
			spawnItem("footage", incident, scene, origin)
		end
	end)
end

-- WeaponService calls this when a civilian shoots someone down. The incident has no subject on purpose
-- (the victim must never read as a suspect).
function EvidenceService.onAssault(shooter: Player, incident: IncidentService.Incident, origin: Vector3)
	holdOpen(incident)
	local scene = newScene(shooter, origin, math.random(1, 3))
	spawnItem("casings", incident, scene, origin)
	spawnItem("witness", incident, scene, origin + Vector3.new(-6, 0, 5))
end

-- Admin test: all three kinds at the admin's position, for a fake incident. The "culprit" is the named
-- player (or the admin). Returns the incident ref.
function EvidenceService.spawnTest(admin: Player, culprit: Player): string?
	local root = Util.rootOf(admin)
	if not root then
		return nil
	end
	local incident = IncidentService.create({
		audience = "police",
		category = "assault",
		priority = 3,
		text = "TEST evidence scene",
		position = root.Position,
		caller = "Admin test",
	})
	holdOpen(incident)
	local scene: Scene = {
		culpritId = culprit.UserId,
		origin = root.Position,
		lastPos = root.Position + Vector3.new(0, 0, -60),
		plate = carPlateOf(culprit) or (if VehicleService.ownedBy(culprit) then (VehicleService.ownedBy(culprit) :: Model):GetAttribute("Plate") :: string? else nil),
		torso = torsoOf(culprit),
		shots = 3,
	}
	spawnItem("footage", incident, scene, root.Position + Vector3.new(4, 0, 0))
	spawnItem("casings", incident, scene, root.Position)
	spawnItem("witness", incident, scene, root.Position + Vector3.new(-4, 0, 0))
	return incident.ref
end

function EvidenceService.start()
	-- Forget old cases
	task.spawn(function()
		while true do
			task.wait(120)
			local t = now()
			for id, case in cases do
				if t - case.created > RETENTION then
					cases[id] = nil
				end
			end
		end
	end)
end

return EvidenceService
