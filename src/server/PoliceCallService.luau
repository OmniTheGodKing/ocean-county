--!strict
-- Generated routine police calls (noise, suspicious person, welfare check, parking, minor collision,
-- alarm check). Registered with the event director so police always have something to do solo,
-- but it only fills quiet stretches: player calls come first (the director checks that).
--
-- Each call sits at a PoliceCallSpot (MapBuilder) with a marker. An officer clears it by staying within
-- ON_SCENE_RANGE for ON_SCENE_TIME seconds, or by using the "Check area" prompt. No cash, no XP: stats are
-- recorded by ProgressionService when the incident resolves, like any other call.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local Util = require(ReplicatedStorage.Shared.Util)

local GENERATOR_ID = "police_routine"
local COOLDOWN = 240
local MAX_CONCURRENT = 2
local PER_DUTY_PLAYER = 0.5
local IDLE_BEFORE_SPAWN = 120
local LIFETIME = 600 -- unanswered calls expire
local ON_SCENE_RANGE = 25
local ON_SCENE_TIME = 20
local TICK = 2

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

type CallType = {
	id: string,
	weight: number,
	priority: number,
	caller: string,
	text: (place: string) -> string,
	outcomes: { string },
}

local TYPES: { CallType } = {
	{
		id = "noise",
		weight = 3,
		priority = 3,
		caller = "Neighbor",
		text = function(place)
			return `Noise complaint near {place}`
		end,
		outcomes = { "Warned the occupants, area quiet", "Nobody answered, noise had stopped" },
	},
	{
		id = "suspicious",
		weight = 3,
		priority = 3,
		caller = "Passerby",
		text = function(place)
			return `Suspicious person or vehicle near {place}`
		end,
		outcomes = { "Checked the area, nothing found", "Spoke with a local, no concerns", "Subject moved along" },
	},
	{
		id = "welfare",
		weight = 2,
		priority = 3,
		caller = "Family member",
		text = function(place)
			return `Welfare check near {place}`
		end,
		outcomes = { "Person is fine, caller notified", "Spoke with the resident, all okay" },
	},
	{
		id = "parking",
		weight = 3,
		priority = 3,
		caller = "Resident",
		text = function(place)
			return `Parking complaint near {place}`
		end,
		outcomes = { "Vehicle moved along", "Left a notice on the vehicle", "Owner located, moved the car" },
	},
	{
		id = "collision",
		weight = 2,
		priority = 2,
		caller = "Driver",
		text = function(place)
			return `Minor collision report near {place}, no injuries reported`
		end,
		outcomes = { "Drivers exchanged info, report taken", "Report taken, vehicles cleared the road" },
	},
	{
		id = "alarm",
		weight = 2,
		priority = 2,
		caller = "Alarm company",
		text = function(place)
			return `Alarm check at a business near {place}`
		end,
		outcomes = { "False alarm, building secure", "Checked the doors, all secure" },
	},
}

type Case = {
	incidentId: number,
	marker: BasePart,
	spot: BasePart,
	outcomes: { string },
	presence: { [Player]: number },
}

local PoliceCallService = {}

local cases: { Case } = {}

local function pickType(): CallType
	local total = 0
	for _, t in TYPES do
		total += t.weight
	end
	local roll = math.random() * total
	for _, t in TYPES do
		roll -= t.weight
		if roll <= 0 then
			return t
		end
	end
	return TYPES[1]
end

-- Also true while a composite scene (CollisionService) has claimed the spot
local function spotInUse(spot: BasePart): boolean
	if spot:GetAttribute("SceneInUse") == true then
		return true
	end
	for _, case in cases do
		if case.spot == spot then
			return true
		end
	end
	return false
end

PoliceCallService.spotInUse = spotInUse

local function removeCase(case: Case)
	local i = table.find(cases, case)
	if i then
		table.remove(cases, i)
	end
	case.marker:Destroy()
end

local function finish(case: Case, officer: Player?)
	local outcome = case.outcomes[math.random(1, #case.outcomes)]
	local resolved = IncidentService.resolve(case.incidentId, outcome)
	if resolved and officer and officer.Parent then
		notify:FireClient(officer, outcome, 4)
	end
	removeCase(case)
end

local function buildMarker(spot: BasePart, label: string): BasePart
	local marker = Instance.new("Part")
	marker.Name = "PoliceCallMarker"
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.Size = Vector3.new(8, 0.3, 8)
	marker.Color = Color3.fromRGB(80, 140, 255)
	marker.Material = Enum.Material.Neon
	marker.Transparency = 0.5
	marker.Position = spot.Position - Vector3.new(0, 0.35, 0)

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

local function spotName(spot: BasePart): string
	local name = spot:GetAttribute("DisplayName")
	return if typeof(name) == "string" then name else "Greenville"
end

function PoliceCallService.spawnCall(): number?
	if #cases >= MAX_CONCURRENT then
		return nil
	end
	local options: { BasePart } = {}
	for _, s in CollectionService:GetTagged("PoliceCallSpot") do
		if s:IsA("BasePart") and not spotInUse(s) then
			table.insert(options, s)
		end
	end
	if #options == 0 then
		return nil
	end
	local spot = options[math.random(1, #options)]
	local callType = pickType()
	local place = spotName(spot)

	local incident = DispatchService.open({
		audience = "police",
		category = `routine_{callType.id}`,
		priority = callType.priority,
		text = callType.text(place),
		position = spot.Position,
		caller = callType.caller,
		lifetime = LIFETIME,
		source = "environment",
		origin = "automated",
		generatorId = GENERATOR_ID,
	})

	local case: Case = {
		incidentId = incident.id,
		marker = buildMarker(spot, incident.ref),
		spot = spot,
		outcomes = callType.outcomes,
		presence = {},
	}
	table.insert(cases, case)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Check area"
	prompt.ObjectText = incident.ref
	prompt.HoldDuration = 2
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	prompt.Parent = case.marker
	prompt.Triggered:Connect(function(player)
		if not table.find(cases, case) or not Util.isLaw(player) then
			return
		end
		local root = Util.rootOf(player)
		if not root or (root.Position - spot.Position).Magnitude > ON_SCENE_RANGE then
			return
		end
		if IncidentService.assignedTo(player) ~= IncidentService.get(case.incidentId) then
			IncidentService.assign(player, case.incidentId)
		end
		IncidentService.setStatus(player, "onscene")
		finish(case, player)
	end)
	return incident.id
end

function PoliceCallService.start()
	EventDirector.register({
		id = GENERATOR_ID,
		role = "police",
		cooldown = COOLDOWN,
		maxConcurrent = MAX_CONCURRENT,
		perDutyPlayer = PER_DUTY_PLAYER,
		idleBeforeSpawn = IDLE_BEFORE_SPAWN,
		canSpawn = function()
			return #cases < MAX_CONCURRENT
		end,
		spawn = PoliceCallService.spawnCall,
	})

	-- Presence timer, plus cleanup for calls that expired or were cleared from the board
	task.spawn(function()
		while true do
			task.wait(TICK)
			for i = #cases, 1, -1 do
				local case = cases[i]
				local incident = IncidentService.get(case.incidentId)
				if not incident or incident.status == "resolved" or incident.status == "cancelled" then
					removeCase(case)
					continue
				end
				for unit in incident.units do
					local root = if unit.Parent then Util.rootOf(unit) else nil
					if root and (root.Position - case.spot.Position).Magnitude <= ON_SCENE_RANGE then
						local seconds = (case.presence[unit] or 0) + TICK
						case.presence[unit] = seconds
						if incident.units[unit] ~= "onscene" then
							IncidentService.setStatus(unit, "onscene")
						end
						if seconds >= ON_SCENE_TIME then
							finish(case, unit)
							break
						end
					else
						case.presence[unit] = nil
					end
				end
			end
		end
	end)
end

return PoliceCallService
