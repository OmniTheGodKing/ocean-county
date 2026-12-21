--!strict
-- Composite generated collision (addendum section 3, event director step 2).
--
-- One scene at a PoliceCallSpot: a wreck, an injured NPC patient, and a police scene. Each role
-- with someone on duty gets its own incident (all sharing a sceneId); roles with nobody on duty
-- get no incident and are handled by AI after a delay, so one player alone can always finish it.
--
--   police  "Collision: <place>", secure the scene (on scene ON_SCENE_TIME seconds, like routine calls)
--   ems     NPC patient via MedicalService.spawnAt (assess, treat, release or transport)
--   tow     the wreck as a normal tow job via TowService.wreckAt (civilian job pay, handled there)
--   fire    sometimes a vehicle fire beside the wreck, only when OCFD is on duty (no AI fallback: no firefighters, no fire)
--
-- Fallbacks (seconds after spawn):
--   AI parts (nobody on duty for that role): props are removed at max(AI_DELAY, time every player
--     incident of the scene is closed): "transported by county ambulance", "removed by county tow".
--   player incident nobody has picked up by UNCLAIMED_DELAY: cancelled "Handled by county units" and
--     its props removed, so nobody is stranded.
--   the whole scene is force-closed at SCENE_MAX.
-- No cash or XP here: tow pay is the tow service's own job pay (claimReward-guarded); stats for the
-- other roles are recorded by ProgressionService when an incident resolves.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local FireService = require(script.Parent.FireService)
local IncidentService = require(script.Parent.IncidentService)
local MedicalService = require(script.Parent.MedicalService)
local PoliceCallService = require(script.Parent.PoliceCallService)
local TowService = require(script.Parent.TowService)
local WeatherService = require(script.Parent.WeatherService)
local Roles = require(ReplicatedStorage.Shared.Roles)
local Weather = require(ReplicatedStorage.Shared.Weather)
local Util = require(ReplicatedStorage.Shared.Util)

local GENERATOR_ID = "collision"
local COOLDOWN = 600
local IDLE_BEFORE_SPAWN = 180
local AI_DELAY = 180 -- AI parts complete this long after spawn (or once player parts are done, if later)
local UNCLAIMED_DELAY = 300 -- player incident with no units after this: handled by county units
local SCENE_MAX = 900 -- everything is force-closed
local INCIDENT_LIFETIME = 600
local ON_SCENE_RANGE = 25
local ON_SCENE_TIME = 20
local TICK = 2
local FIRE_CHANCE = 0.6 -- share of generated collisions that also burn (when OCFD is on duty)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local now = Util.now

type PartRole = "police" | "ems" | "tow" | "fire"

type Part = {
	role: PartRole,
	incidentId: number?, -- set when a player-facing incident exists for this role
	done: boolean,
	prop: Instance?, -- scene-owned prop (only AI parts own one; incident parts' props belong to their service)
}

type Scene = {
	id: string,
	spot: BasePart,
	created: number,
	parts: { Part },
	marker: BasePart?,
	presence: { [Player]: number },
	closed: boolean,
}

local CollisionService = {}

local scene: Scene? = nil
local sceneCounter = 0

local function placeName(spot: BasePart): string
	local name = spot:GetAttribute("DisplayName")
	return if typeof(name) == "string" then name else "Greenville"
end

local function buildMarker(position: Vector3, label: string): BasePart
	local marker = Instance.new("Part")
	marker.Name = "CollisionSceneMarker"
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.Size = Vector3.new(8, 0.3, 8)
	marker.Color = Color3.fromRGB(255, 170, 60)
	marker.Material = Enum.Material.Neon
	marker.Transparency = 0.5
	marker.Position = position - Vector3.new(0, 0.35, 0)

	local gui = Instance.new("BillboardGui")
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(180, 36)
	gui.StudsOffset = Vector3.new(0, 5, 0)
	gui.MaxDistance = 150
	gui.Parent = marker
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = Color3.fromRGB(30, 36, 48)
	text.BackgroundTransparency = 0.2
	text.TextColor3 = Color3.fromRGB(235, 238, 245)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 14
	text.Text = label
	text.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = text

	marker.Parent = workspace
	return marker
end

local function incidentOpen(id: number?): IncidentService.Incident?
	local incident = IncidentService.get(id)
	if incident and (incident.status == "pending" or incident.status == "active") then
		return incident
	end
	return nil
end

-- Cancels a player-facing incident through its owning service so props go with it
local function cancelIncidentPart(part: Part, note: string)
	local id = part.incidentId
	if id then
		if part.role == "ems" then
			MedicalService.closeCase(id, note, true)
		elseif part.role == "tow" then
			TowService.cancelCall(id, note)
		elseif part.role == "fire" then
			FireService.closeFire(id)
		end
		IncidentService.resolve(id, note, true) -- police, or anything the service no longer held
	end
	part.done = true
end

local function destroyProp(part: Part)
	local prop = part.prop
	part.prop = nil
	if prop then
		prop:Destroy()
	end
end

-- Idempotent: closes anything still open and removes every scene-owned instance
local function destroyScene(s: Scene)
	if s.closed then
		return
	end
	s.closed = true
	for _, part in s.parts do
		if not part.done then
			cancelIncidentPart(part, "Scene closed")
		end
		destroyProp(part)
	end
	if s.marker then
		s.marker:Destroy()
		s.marker = nil
	end
	if s.spot.Parent then
		s.spot:SetAttribute("SceneInUse", nil)
	end
	if scene == s then
		scene = nil
	end
end

local function pickSpot(): BasePart?
	local options: { BasePart } = {}
	for _, s in CollectionService:GetTagged("PoliceCallSpot") do
		if s:IsA("BasePart") and s:IsDescendantOf(workspace) and not PoliceCallService.spotInUse(s) then
			table.insert(options, s)
		end
	end
	if #options == 0 then
		return nil
	end
	return options[math.random(1, #options)]
end

-- Creates the scene. Returns the first player-facing incident id, or nil if nothing was created.
-- force = admin command: allowed to build a scene made only of AI parts.
function CollisionService.spawnScene(force: boolean?): number?
	if scene then
		return nil
	end
	local spot = pickSpot()
	if not spot then
		return nil
	end

	sceneCounter += 1
	local sceneId = `S{sceneCounter}`
	local place = placeName(spot)
	local position = spot.Position
	local s: Scene = {
		id = sceneId,
		spot = spot,
		created = now(),
		parts = {},
		marker = nil,
		presence = {},
		closed = false,
	}
	spot:SetAttribute("SceneInUse", true)
	scene = s

	local firstId: number? = nil
	local function remember(id: number?)
		if id and not firstId then
			firstId = id
		end
	end

	-- Police: secure the scene
	local policePart: Part = { role = "police", incidentId = nil, done = false, prop = nil }
	if #Roles.onDuty("police") > 0 then
		local incident = DispatchService.open({
			audience = "police",
			category = "collision",
			priority = 2,
			text = `Collision: {place}`,
			position = position,
			caller = "Passing motorist",
			lifetime = INCIDENT_LIFETIME,
			source = "environment",
			origin = "automated",
			generatorId = GENERATOR_ID,
			sceneId = sceneId,
		})
		policePart.incidentId = incident.id
		s.marker = buildMarker(position + Vector3.new(-9, 0, 6), incident.ref)
		remember(incident.id)
	end
	table.insert(s.parts, policePart)

	-- EMS: NPC patient
	local emsPart: Part = { role = "ems", incidentId = nil, done = false, prop = nil }
	if #Roles.onDuty("ems") > 0 then
		emsPart.incidentId = MedicalService.spawnAt(position + Vector3.new(7, 0, 4), `Collision: injured person near {place}`, {
			generatorId = GENERATOR_ID,
			sceneId = sceneId,
			lifetime = INCIDENT_LIFETIME,
		})
		remember(emsPart.incidentId)
	end
	if not emsPart.incidentId then
		emsPart.prop = MedicalService.makePatient(position + Vector3.new(7, 0, 4)) -- AI part: nobody (or no free case)
	end
	table.insert(s.parts, emsPart)

	-- Tow: the wreck
	local towPart: Part = { role = "tow", incidentId = nil, done = false, prop = nil }
	local yaw = math.rad(math.random(0, 359))
	if #Roles.onDuty("tow") > 0 then
		local id = TowService.wreckAt(position, yaw, GENERATOR_ID, sceneId)
		towPart.incidentId = id
		remember(id)
	end
	if not towPart.incidentId then
		towPart.prop = TowService.buildWreckAt(position, yaw)
	end
	table.insert(s.parts, towPart)

	-- Fire: a vehicle fire beside the wreck, for OCFD (combined call). Not every collision burns; the admin command always does.
	if #Roles.onDuty("fire") > 0 and (force or math.random() < FIRE_CHANCE) then
		local fireId = FireService.startFire(spot, "vehicle", {
			sceneId = sceneId,
			generatorId = GENERATOR_ID,
			offset = Vector3.new(0, 0, -18),
		})
		if fireId then
			table.insert(s.parts, { role = "fire", incidentId = fireId, done = false, prop = nil } :: Part)
			remember(fireId)
		end
	end

	if not firstId and not force then
		destroyScene(s) -- nothing for a player to do, so nothing spawned
		return nil
	end
	return firstId
end

function CollisionService.isActive(): boolean
	return scene ~= nil
end

local function allIncidentPartsDone(s: Scene): boolean
	for _, part in s.parts do
		if part.incidentId and not part.done then
			return false
		end
	end
	return true
end

local function tickScene(s: Scene)
	local t = now()
	local age = t - s.created

	for _, part in s.parts do
		local id = part.incidentId
		if not id or part.done then
			continue
		end
		local incident = incidentOpen(id)
		if not incident then
			part.done = true -- resolved, cancelled or expired elsewhere; services remove their own props
			if part.role == "police" and s.marker then
				s.marker:Destroy()
				s.marker = nil
			end
			continue
		end

		if part.role == "police" then
			for unit in incident.units do
				local root = if unit.Parent then Util.rootOf(unit) else nil
				if root and (root.Position - s.spot.Position).Magnitude <= ON_SCENE_RANGE then
					local seconds = (s.presence[unit] or 0) + TICK
					s.presence[unit] = seconds
					if incident.units[unit] ~= "onscene" then
						IncidentService.setStatus(unit, "onscene")
					end
					if seconds >= ON_SCENE_TIME then
						if IncidentService.resolve(id, "Scene secured") then
							notify:FireClient(unit, "Scene secured.", 4)
						end
						part.done = true
						if s.marker then
							s.marker:Destroy()
							s.marker = nil
						end
						break
					end
				else
					s.presence[unit] = nil
				end
			end
			if part.done then
				continue
			end
		end

		if age >= SCENE_MAX then
			cancelIncidentPart(part, "Scene expired")
		elseif age >= UNCLAIMED_DELAY and next(incident.units) == nil and not (part.role == "fire" and FireService.recentlyFought(id, 60)) then
			cancelIncidentPart(part, "Handled by county units")
		end
		if part.done and part.role == "police" and s.marker then
			s.marker:Destroy()
			s.marker = nil
		end
	end

	-- AI parts: after the delay, once every player incident of the scene is closed
	if age >= AI_DELAY and allIncidentPartsDone(s) then
		for _, part in s.parts do
			if not part.incidentId and not part.done then
				destroyProp(part) -- "transported by county ambulance" / "removed by county tow"
				part.done = true
			end
		end
	end

	local finished = true
	for _, part in s.parts do
		if not part.done then
			finished = false
			break
		end
	end
	if finished then
		destroyScene(s)
	end
end

function CollisionService.start()
	local generator: EventDirector.Generator = {
		id = GENERATOR_ID,
		role = "any",
		roles = { "police", "ems", "tow" },
		cooldown = COOLDOWN,
		maxConcurrent = 1,
		perDutyPlayer = 1,
		idleBeforeSpawn = IDLE_BEFORE_SPAWN,
		canSpawn = function()
			return scene == nil
		end,
		spawn = function()
			return CollisionService.spawnScene(false)
		end,
	}
	EventDirector.register(generator)

	-- Wet weather: wrecks come more often (cooldown x0.75 light rain, x0.5 heavy rain or snow). Everything else
	-- (maxConcurrent 1, on-duty and idle rules, player demand first) is still the director's call.
	WeatherService.onChanged(function(kind)
		generator.cooldown = COOLDOWN * (Weather.collisionCooldownScale[kind] or 1)
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			local s = scene
			if s then
				local ok, err = pcall(tickScene :: (Scene) -> any, s)
				if not ok then
					warn(`[CollisionService] tick failed: {err}`)
					pcall(destroyScene, s) -- never leave a broken scene (and its props) behind
				end
			end
		end
	end)
end

return CollisionService
