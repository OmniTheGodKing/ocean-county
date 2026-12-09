--!strict
-- Tow operator job (blueprint: "Tow: vehicles + dispatch"). Tow operators get real work from dispatch.
--
-- Two sources of tow calls:
--   * abandoned vehicles: an OCVehicle nobody has sat in for ABANDON_AFTER seconds whose owner is
--     gone or more than ABANDON_OWNER_RANGE studs away
--   * generated wrecks: the event director (generator "tow_wreck") spawns one while a tow operator is online and no wreck is open, at most once every
--     WRECK_INTERVAL seconds at a DropPoint / BusStop (tagged "TowTarget")
--
-- Calls go out as incidents with audience "tow" (civilians whose Job is "Tow" see them on the
-- calls board, C). Lifecycle: call -> drive a TowTruck within HOOK_RANGE -> "Hook up" (hold F) ->
-- the target is hidden and the truck gets attribute Towing = incident id (plus a TowLoad block on
-- the bed) -> drive within DROP_RANGE of an "Impound" part -> paid, incident resolved, an abandoned
-- vehicle is despawned through VehicleService, a wreck is destroyed. Unhooked calls cancel after
-- EXPIRE_AFTER seconds.
--
-- The HUD waypoint (JobTarget / JobTargetName) points tow operators at the nearest open call, or
-- at the impound lot while towing.
--
-- Map hooks (CollectionService tags): Impound (drop zone part), DropPoint / BusStop (wreck spots).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local VehicleService = require(script.Parent.VehicleService)
local Jobs = require(ReplicatedStorage.Shared.Jobs)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local ABANDON_AFTER = 300 -- seconds with nobody in the vehicle
local ABANDON_OWNER_RANGE = 500 -- owner this far away counts as gone
local WRECK_INTERVAL = 240
local EXPIRE_AFTER = 600 -- unhooked calls cancel after this
local HOOK_RANGE = 20
local HOOK_SLACK = 4 -- server tolerance on top of HOOK_RANGE (prompt range is measured from the player)
local HOOK_HOLD = 3
local DROP_RANGE = 40
local MAX_VEHICLE_CALLS = 4 -- open abandoned-vehicle calls at once
local RECALL_DELAY = 600 -- a vehicle whose call lapsed isn't called in again for this long
local HIDE_Y = -300 -- hooked targets wait here, anchored and out of sight

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local TowService = {}

type Call = {
	incidentId: number,
	kind: "wreck" | "vehicle",
	target: Model,
	label: string, -- plate, or "Wreck"
	vehicleName: string,
	ownerId: number?,
	created: number,
	hooked: boolean,
	done: boolean,
	hooker: Player?,
	truck: Model?,
	load: Part?,
	home: CFrame?, -- where the target was before it was hooked
	anchored: { [BasePart]: boolean }, -- original Anchored values, restored on release
	prompt: ProximityPrompt?,
	lastTouch: number,
}

local calls: { Call } = {}
local byTarget: { [Model]: Call } = {}
local idleSince: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local ignoreUntil: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local hasTarget: { [Player]: boolean } = {}

-- Helpers ------------------------------------------------------------------

local function taggedParts(tagName: string): { BasePart }
	local found = {}
	for _, item in CollectionService:GetTagged(tagName) do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			table.insert(found, item)
		end
	end
	return found
end

local function spots(): { BasePart }
	local found = taggedParts("DropPoint")
	for _, item in taggedParts("BusStop") do
		table.insert(found, item)
	end
	return found
end

local function spotName(spot: BasePart): string
	local display = spot:GetAttribute("DisplayName")
	if typeof(display) == "string" then
		return display
	end
	return if CollectionService:HasTag(spot, "BusStop") then "a bus stop" else spot.Name
end

local function nearestSpotName(position: Vector3): string
	local best = "the roadside"
	local bestDistance = math.huge
	for _, spot in spots() do
		local d = (spot.Position - position).Magnitude
		if d < bestDistance then
			best = spotName(spot)
			bestDistance = d
		end
	end
	return best
end

local function nearestImpound(position: Vector3): BasePart?
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, zone in taggedParts("Impound") do
		local d = (zone.Position - position).Magnitude
		if d < bestDistance then
			best = zone
			bestDistance = d
		end
	end
	return best
end

local function atImpound(position: Vector3): boolean
	local zone = nearestImpound(position)
	return zone ~= nil and (zone.Position - position).Magnitude <= DROP_RANGE
end

local function isTow(player: Player): boolean
	return Util.teamIdOf(player) == "Civilian" and player:GetAttribute("Job") == "Tow"
end

-- The Tow Truck this player is driving, if any
local function towTruckOf(player: Player): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat and seat:IsA("VehicleSeat") and seat.Name == "DriverSeat" then
		local model = seat.Parent
		if model and model:IsA("Model") and model:GetAttribute("VehicleId") == "TowTruck" then
			return model
		end
	end
	return nil
end

local function driverOf(truck: Model): Player?
	local seat = truck:FindFirstChild("DriverSeat")
	local occupant = if seat and seat:IsA("VehicleSeat") then seat.Occupant else nil
	local character = occupant and occupant.Parent
	if character and character:IsA("Model") then
		return Players:GetPlayerFromCharacter(character)
	end
	return nil
end

local function occupied(model: Model): boolean
	for _, child in model:GetChildren() do
		if (child:IsA("Seat") or child:IsA("VehicleSeat")) and child.Occupant ~= nil then
			return true
		end
	end
	return false
end

local function removeCall(call: Call)
	local i = table.find(calls, call)
	if i then
		table.remove(calls, i)
	end
	if byTarget[call.target] == call then
		byTarget[call.target] = nil
	end
	if call.prompt then
		call.prompt:Destroy()
		call.prompt = nil
	end
end

-- Wrecks -----------------------------------------------------------------------

local function buildWreck(position: Vector3, yaw: number): Model
	local model = Instance.new("Model")
	model.Name = "Wreck"
	local base = CFrame.new(position) * CFrame.Angles(0, yaw, math.rad(math.random(-6, 6)))
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.CFrame = base * CFrame.new(offset)
		p.Color = color
		p.Material = Enum.Material.Metal
		if shape then
			p.Shape = shape
		end
		p.Parent = model
		return p
	end
	local body = piece("Body", Vector3.new(6.4, 2, 13), Vector3.new(0, 1.6, 0), Color3.fromRGB(45, 42, 40))
	piece("Cabin", Vector3.new(5.4, 1.6, 6), Vector3.new(0, 3.4, 1), Color3.fromRGB(30, 32, 36))
	piece("Crumple", Vector3.new(6, 1.2, 2.4), Vector3.new(0, 2.9, -6.2), Color3.fromRGB(60, 50, 45))
	for _, x in { -3.4, 3.4 } do
		for _, z in { -4, 4 } do
			piece("Wheel", Vector3.new(1.2, 2.8, 2.8), Vector3.new(x, 1.2, z), Color3.fromRGB(20, 20, 20), Enum.PartType.Cylinder)
		end
	end
	model.PrimaryPart = body
	CollectionService:AddTag(model, "TowTarget")
	return model
end

-- Hooking ------------------------------------------------------------------------

-- Takes the hook off (load block, truck attribute) without touching the target
local function clearHook(call: Call)
	if call.load then
		call.load:Destroy()
		call.load = nil
	end
	local truck = call.truck
	if truck and truck.Parent and truck:GetAttribute("Towing") == call.incidentId then
		truck:SetAttribute("Towing", nil)
	end
	call.truck = nil
end

-- Closes a call without paying. Wrecks are destroyed; vehicles stay where they are.
local function cancel(call: Call, resolution: string)
	if call.done then
		return
	end
	call.done = true
	removeCall(call)
	clearHook(call)
	if call.kind == "wreck" then
		call.target:Destroy()
	else
		ignoreUntil[call.target] = os.clock() + RECALL_DELAY
	end
	local hooker = call.hooker
	if hooker and hooker.Parent == Players then
		IncidentService.unassign(hooker, call.incidentId)
	end
	IncidentService.resolve(call.incidentId, resolution, true)
end

-- Puts a hooked target back where it was and reopens the call (truck lost, driver left)
local function release(call: Call, reason: string)
	local hooker = call.hooker
	if call.home then
		call.target:PivotTo(call.home)
	end
	for part, was in call.anchored do
		part.Anchored = was
	end
	call.anchored = {}
	clearHook(call)
	call.hooked = false
	call.hooker = nil
	if hooker and hooker.Parent == Players then
		IncidentService.unassign(hooker, call.incidentId)
		notify:FireClient(hooker, reason, 4)
	end
end

local function hook(call: Call, player: Player, truck: Model)
	local target = call.target
	local chassis = truck.PrimaryPart
	if not chassis then
		return
	end
	call.hooked = true
	call.hooker = player
	call.truck = truck
	call.lastTouch = os.clock()
	if call.prompt then
		call.prompt:Destroy()
		call.prompt = nil
	end

	-- Tint the load like the target, then hide the target
	local tint = Color3.fromRGB(60, 60, 64)
	local body = target:FindFirstChild("Body")
	if body and body:IsA("BasePart") then
		tint = body.Color
	end
	call.home = target:GetPivot()
	call.anchored = {}
	for _, d in target:GetDescendants() do
		if d:IsA("BasePart") then
			call.anchored[d] = d.Anchored
			d.Anchored = true
		end
	end
	target:PivotTo(CFrame.new(0, HIDE_Y, 0))

	-- Something to see on the bed
	local load = Instance.new("Part")
	load.Name = "TowLoad"
	load.Size = Vector3.new(6, 1.6, 7.5)
	load.CFrame = chassis.CFrame * CFrame.new(0, 4.1, 3.9)
	load.Color = tint
	load.Material = Enum.Material.Metal
	load.Massless = true
	load.CanCollide = false
	load.CanQuery = false
	load.CanTouch = false
	load.Parent = truck
	local w = Instance.new("WeldConstraint")
	w.Part0 = chassis
	w.Part1 = load
	w.Parent = load
	call.load = load

	truck:SetAttribute("Towing", call.incidentId)
	IncidentService.assign(player, call.incidentId)
	IncidentService.setStatus(player, "transporting")
	if nearestImpound(chassis.Position) then
		notify:FireClient(player, `Hooked up {call.label}. Drive to the Impound lot.`, 5)
	else
		notify:FireClient(player, "Hooked up, but this map has no Impound lot yet.", 5)
	end
end

local function addPrompt(call: Call)
	local anchor = call.target.PrimaryPart
	if not anchor or call.prompt then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Hook up"
	prompt.ObjectText = call.label
	prompt.HoldDuration = HOOK_HOLD
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = HOOK_RANGE
	prompt:SetAttribute("Job", "Tow") -- the client hides prompts for other jobs
	prompt.Parent = anchor
	call.prompt = prompt
	prompt.Triggered:Connect(function(player)
		if call.done or call.hooked then
			return
		end
		if not isTow(player) then
			notify:FireClient(player, "Take the Tow Operator job at the Job Center first.")
			return
		end
		local truck = towTruckOf(player)
		if not truck or not truck.PrimaryPart or truck == call.target then
			notify:FireClient(player, "Drive a Tow Truck up to it to hook up.")
			return
		end
		if truck:GetAttribute("Towing") ~= nil then
			notify:FireClient(player, "Your truck is already towing something.")
			return
		end
		if (truck.PrimaryPart.Position - anchor.Position).Magnitude > HOOK_RANGE + HOOK_SLACK then
			notify:FireClient(player, "Pull the truck closer.")
			return
		end
		hook(call, player, truck)
	end)
end

-- Calls ---------------------------------------------------------------------------

local function openCall(kind: "wreck" | "vehicle", target: Model, label: string, vehicleName: string, ownerId: number?, caller: string, generatorId: string?, sceneId: string?): Call?
	local anchor = target.PrimaryPart
	if not anchor then
		return nil
	end
	local position = anchor.Position
	local incident = DispatchService.open({
		audience = "tow",
		category = "tow",
		priority = 3,
		text = `Tow: {label} at {nearestSpotName(position)}`,
		position = position,
		caller = caller,
		lifetime = EXPIRE_AFTER,
		source = "environment",
		generatorId = generatorId,
		sceneId = sceneId,
		origin = "automated",
	})
	local call: Call = {
		incidentId = incident.id,
		kind = kind,
		target = target,
		label = label,
		vehicleName = vehicleName,
		ownerId = ownerId,
		created = os.clock(),
		hooked = false,
		done = false,
		anchored = {},
		lastTouch = os.clock(),
	}
	table.insert(calls, call)
	byTarget[target] = call
	addPrompt(call)
	return call
end

local function countCalls(kind: "wreck" | "vehicle"): number
	local n = 0
	for _, call in calls do
		if call.kind == kind and not call.done then
			n += 1
		end
	end
	return n
end

local function ownerFarOrGone(model: Model): boolean
	local owner = VehicleService.ownerOf(model)
	if not owner then
		return true
	end
	local root = Util.rootOf(owner)
	local chassis = model.PrimaryPart
	return root ~= nil and chassis ~= nil and (root.Position - chassis.Position).Magnitude > ABANDON_OWNER_RANGE
end

local function scanAbandoned()
	local t = os.clock()
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if not model:IsA("Model") or not model.Parent or not model.PrimaryPart then
			continue
		end
		-- Agency cars (anything with a lightbar) get parked at scenes; never tow them
		if model:GetAttribute("Police") == true then
			continue
		end
		if occupied(model) then
			idleSince[model] = nil
			continue
		end
		local since = idleSince[model]
		if not since then
			idleSince[model] = t
			continue
		end
		if t - since < ABANDON_AFTER or byTarget[model] or (ignoreUntil[model] or 0) > t then
			continue
		end
		if model:GetAttribute("Towing") ~= nil or model.PrimaryPart.Position.Y < HIDE_Y / 2 then
			continue -- a truck mid-tow, or a vehicle already hooked
		end
		if not ownerFarOrGone(model) then
			continue
		end
		if countCalls("vehicle") >= MAX_VEHICLE_CALLS then
			break
		end
		local plate = model:GetAttribute("Plate")
		local config = Vehicles.byId[tostring(model:GetAttribute("VehicleId"))]
		local ownerId = VehicleService.ownerIdOf(model)
		openCall(
			"vehicle",
			model,
			if typeof(plate) == "string" then plate else "Wreck",
			if config then config.name else "vehicle",
			ownerId,
			"Parking enforcement"
		)
	end
end

-- Spawns a wreck call if none is open. Returns false if one is already open or the map has no spots.
function TowService.spawnWreck(): number?
	if countCalls("wreck") > 0 then
		return nil
	end
	local list = spots()
	if #list == 0 then
		return nil
	end
	local spot = list[math.random(1, #list)]
	local position = spot.Position + Vector3.new(math.random(-10, 10), 0, math.random(-10, 10))
	local model = buildWreck(position, math.rad(math.random(0, 359)))
	model.Parent = workspace
	local call = openCall("wreck", model, "Wreck", "wreck", nil, "Bystander", "tow_wreck")
	if not call then
		model:Destroy()
		return nil
	end
	return call.incidentId
end

-- A wreck model with no call (composite scenes own it when no tow operator is on duty)
function TowService.buildWreckAt(position: Vector3, yaw: number): Model
	local model = buildWreck(position, yaw)
	model.Parent = workspace
	return model
end

-- A wreck at a given spot as a normal tow job (same hook, pay and impound flow as any wreck call).
-- Returns the incident id and the wreck model; the call owns the model from here on.
function TowService.wreckAt(position: Vector3, yaw: number, generatorId: string?, sceneId: string?): (number?, Model?)
	local model = buildWreck(position, yaw)
	model.Parent = workspace
	local call = openCall("wreck", model, "Wreck", "wreck", nil, "Bystander", generatorId, sceneId)
	if not call then
		model:Destroy()
		return nil, nil
	end
	return call.incidentId, model
end

-- Removes an unfinished tow call without paying ("removed by county tow"). Destroys a wreck.
function TowService.cancelCall(incidentId: number, resolution: string): boolean
	for _, call in calls do
		if call.incidentId == incidentId and not call.done then
			cancel(call, resolution)
			return true
		end
	end
	return false
end

-- Finishing -----------------------------------------------------------------------

local function complete(call: Call, driver: Player)
	if call.done then
		return
	end
	call.done = true
	removeCall(call)
	clearHook(call)

	local job = Jobs.byId["Tow"]
	local pay = if job then job.pay else 250
	-- Same pay path as the other jobs (DataService.addCash). Job pay has no AFK gate; a driver
	-- who just reached the lot with a load is active by definition.
	if IncidentService.get(call.incidentId) and IncidentService.claimReward(call.incidentId, driver) then
		DataService.addCash(driver, pay, "tow")
		notify:FireClient(driver, `Towed to impound: +${pay}`, 4)
	end

	if call.kind == "vehicle" then
		VehicleService.impound(call.target)
		local ownerId = call.ownerId
		local owner = if ownerId then Players:GetPlayerByUserId(ownerId) else nil
		if owner then
			notify:FireClient(owner, `Your {call.vehicleName} was towed to impound.`, 5)
		end
	else
		call.target:Destroy()
	end
	IncidentService.resolve(call.incidentId, "Towed to impound", false)
end

local function tickCall(call: Call)
	if call.done then
		return
	end
	local target = call.target
	if not call.hooked then
		local incident = IncidentService.get(call.incidentId)
		if not target.Parent or not target.PrimaryPart then
			cancel(call, "Vehicle gone")
		elseif not incident or incident.status == "resolved" or incident.status == "cancelled" then
			cancel(call, "Call closed")
		elseif os.clock() - call.created >= EXPIRE_AFTER then
			cancel(call, "Expired")
		elseif call.kind == "vehicle" and occupied(target) then
			cancel(call, "Owner came back")
		elseif not call.prompt then
			addPrompt(call) -- reopened after a release
		end
		return
	end

	local truck = call.truck
	local chassis = truck and truck.PrimaryPart
	if not target.Parent then
		cancel(call, "Vehicle gone") -- e.g. the owner left and VehicleService removed it
		return
	end
	if not truck or not truck.Parent or not chassis then
		release(call, "Your truck is gone. The tow was dropped.")
		return
	end

	-- Keep the incident from expiring on a long tow
	local hooker = call.hooker
	if hooker and hooker.Parent == Players and os.clock() - call.lastTouch > 60 then
		call.lastTouch = os.clock()
		IncidentService.setStatus(hooker, "transporting")
	end

	if atImpound(chassis.Position) then
		local driver = driverOf(truck)
		if driver and isTow(driver) then
			complete(call, driver)
		end
	end
end

-- Waypoint: nearest open call, or the impound lot while towing
local function updateWaypoint(player: Player)
	if not isTow(player) then
		hasTarget[player] = nil
		return
	end
	local position: Vector3? = nil
	local name = ""
	local truck = towTruckOf(player)
	local root = Util.rootOf(player)
	if truck and truck.PrimaryPart and truck:GetAttribute("Towing") ~= nil then
		local zone = nearestImpound(truck.PrimaryPart.Position)
		if zone then
			position = zone.Position
			name = "Impound Lot"
		end
	elseif root then
		local bestDistance = math.huge
		for _, call in calls do
			local anchor = call.target.PrimaryPart
			if not call.hooked and not call.done and anchor then
				local d = (anchor.Position - root.Position).Magnitude
				if d < bestDistance then
					bestDistance = d
					position = anchor.Position
					name = `Tow: {call.label}`
				end
			end
		end
	end
	if position then
		player:SetAttribute("JobTarget", position)
		player:SetAttribute("JobTargetName", name)
		hasTarget[player] = true
	elseif hasTarget[player] then
		hasTarget[player] = nil
		player:SetAttribute("JobTarget", nil)
		player:SetAttribute("JobTargetName", nil)
	end
end

function TowService.start()
	Players.PlayerRemoving:Connect(function(player)
		hasTarget[player] = nil
		-- Driver left mid-tow: the target goes back where it was
		for _, call in calls do
			if call.hooked and call.hooker == player then
				release(call, "Tow dropped.")
			end
		end
	end)

	-- Generated wrecks (the event director decides when)
	EventDirector.register({
		id = "tow_wreck",
		role = "tow",
		cooldown = WRECK_INTERVAL,
		maxConcurrent = 1,
		perDutyPlayer = 1,
		idleBeforeSpawn = 0,
		canSpawn = function()
			return countCalls("wreck") == 0
		end,
		spawn = TowService.spawnWreck,
	})

	-- Abandoned vehicles
	task.spawn(function()
		while true do
			task.wait(10)
			scanAbandoned()
		end
	end)

	-- Hooks, drops, expiry, waypoints
	task.spawn(function()
		while true do
			task.wait(1)
			for i = #calls, 1, -1 do
				local call = calls[i]
				if call then
					tickCall(call)
				end
			end
			for _, player in Players:GetPlayers() do
				updateWaypoint(player)
			end
		end
	end)
end

return TowService
