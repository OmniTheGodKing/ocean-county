--!strict
-- Tow operator job (blueprint: "Tow: vehicles + dispatch"; addendum s2: towing is a real civilian profession).
--
-- Contract sources (all are tow incidents on the calls board for tow operators, with an `origin` chip):
--   * generated (origin "automated"): abandoned vehicles (an OCVehicle nobody has sat in for ABANDON_AFTER seconds
--     whose owner is gone or more than ABANDON_OWNER_RANGE studs away) and wrecks (the event director's
--     "tow_wreck" generator, at a DropPoint / BusStop tagged "TowTarget"). Delivered to the Impound.
--   * player roadside request (origin "service", source "player"): the owner asks for a tow of their own spawned
--     personal car (V menu / 911 menu, remote TowRequest "request"). Delivered to the Repair Bay (tag RepairBay).
--     The requester pays Economy.TOW_REQUEST_PRICE on delivery only; the operator is paid what was collected. A
--     requester who can't pay owes it as an unpaid "tow_bill" on that car's record (never affects registration).
--   * police-authorized impound (origin "officer", source "player"): TowService.orderImpound, only with grounds
--     (suspended registration, abandoned / wrecked car, or a grounded traffic stop). Delivered to the Impound; the
--     car's record gets impounded = true and the owner pays Economy.IMPOUND_FEE at the Impound lot to release it.
--
-- Lifecycle: call -> a tow operator accepts it on the board (or just hooks it up, which accepts it) -> drive a
-- TowTruck within HOOK_RANGE -> "Hook up" (hold F) -> the target is hidden and the truck gets attribute
-- Towing = incident id (plus a TowLoad block on the bed) -> drive within DROP_RANGE of the destination zone ->
-- paid, incident resolved, the car is despawned through VehicleService (record flags set), a wreck is destroyed.
-- Unhooked generated calls cancel after EXPIRE_AFTER seconds.
--
-- County tow (NPC fallback, requests and impounds only): if no tow operator is on duty, or nobody accepts within
-- Economy.TOW_ACCEPT_TIMEOUT, County tow is dispatched and arrives Economy.TOW_COUNTY_DELAY seconds later (an
-- operator accepting in the meantime stands it down). It despawns the car into its destination state: a request
-- leaves it "at Greenville Auto Repair" (the owner respawns it there free) and charges the higher county price; an
-- impound sets impounded = true. An operator who accepts but never hooks up is released after ASSIGN_GRACE.
--
-- Anti-farm: an operator can't take a contract on their own car; one open request per requester plus a cooldown;
-- the reward is claimed once per incident (IncidentService.claimReward); officers are rate limited and capped.
--
-- The HUD waypoint (JobTarget / JobTargetName) points tow operators at the contract they accepted (else the nearest
-- open call), or at the destination while towing.
--
-- Map hooks (CollectionService tags): Impound (drop zone and "Release vehicle" prompt), RepairBay (request drop
-- zone), DropPoint / BusStop (wreck spots).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local PrivateStatus = require(script.Parent.PrivateStatus)
local RateLimit = require(script.Parent.RateLimit)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Jobs = require(ReplicatedStorage.Shared.Jobs)
local Roles = require(ReplicatedStorage.Shared.Roles)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local ABANDON_AFTER = 300 -- seconds with nobody in the vehicle
local ABANDON_PAY_WINDOW = 3600 -- seconds: one paid abandoned-car tow per car owner per window
local abandonedPaidAt: { [number]: number } = {}
local ABANDON_OWNER_RANGE = 500 -- owner this far away counts as gone
local WRECK_INTERVAL = 100 -- one wreck open at a time, so a solo operator tops out near 34 tows/h (Economy.TOW_PAY)
local EXPIRE_AFTER = 600 -- unhooked generated calls cancel after this
local CONTRACT_LIFETIME = 1500 -- incident lifetime for requests and impounds (County tow resolves them well before)
local HOOK_RANGE = 20 * Vehicles.SCALE -- measured to the target car's middle; bigger cars, longer reach
local HOOK_SLACK = 4 * Vehicles.SCALE -- server tolerance on top of HOOK_RANGE (prompt range is measured from the player)
local HOOK_HOLD = 3
local DROP_RANGE = 40
local MAX_VEHICLE_CALLS = 4 -- open generated abandoned-vehicle calls at once
local RECALL_DELAY = 600 -- a vehicle whose call lapsed isn't called in again for this long
local HIDE_Y = -300 -- hooked targets wait here, anchored and out of sight
local ASSIGN_GRACE = 360 -- an operator who accepted but hasn't hooked up by now is released
local COUNTY_BUSY_RETRY = 30 -- County tow waits this long when someone is still in the car
local SCENE_TOW_RANGE = 150 -- MDT tow request: only vehicles this close to the call's scene are considered
local ORDER_RANGE = 250 -- an officer ordering an impound must be this close to the vehicle
local ORDER_COOLDOWN = 10 -- seconds between one officer's impound orders
local MAX_OFFICER_OPEN = 3 -- open impound contracts per officer
local RELEASE_COOLDOWN = 2
local REPAIR_NAME = "Greenville Auto Repair"
local NO_GROUNDS = "No grounds to impound this vehicle."

local remotes = ReplicatedStorage.Remotes
local notify = remotes.Notify :: RemoteEvent
local towRequest = remotes.TowRequest :: RemoteEvent

local TowService = {}

type Contract = "generated" | "request" | "officer"
type Dest = "impound" | "repair"

type Call = {
	incidentId: number,
	kind: "wreck" | "vehicle",
	contract: Contract,
	dest: Dest,
	target: Model,
	label: string, -- plate, or "Wreck"
	vehicleName: string,
	ownerId: number?,
	requesterId: number?, -- request: who asked and pays
	orderedBy: number?, -- officer: who ordered it
	price: number, -- what the operator is paid on delivery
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
	-- County tow fallback (requests and impounds)
	waitingSince: number, -- since when nobody has been working this contract
	assignedSince: number, -- 0 while nobody is assigned
	county: boolean, -- County tow dispatched
	countyAt: number, -- when it arrives
}

type Extra = {
	contract: Contract,
	dest: Dest,
	requesterId: number?,
	orderedBy: number?,
	price: number,
	text: string,
	caller: string,
	source: IncidentService.Source,
	origin: IncidentService.Origin,
}

local calls: { Call } = {}
local byTarget: { [Model]: Call } = {}
local idleSince: { [Model]: number } = InstanceMap() :: any
local ignoreUntil: { [Model]: number } = InstanceMap() :: any
local hasTarget: { [Player]: boolean } = {}
local openRequests: { [number]: Call } = {} -- requester user id -> their open request
local lastRequest: { [number]: number } = {} -- requester user id -> os.clock when they last asked (cooldown)
local lastOrder: { [number]: number } = {} -- officer user id -> os.clock of the last impound order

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

local function nearestZone(tagName: string, position: Vector3): BasePart?
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, zone in taggedParts(tagName) do
		local d = (zone.Position - position).Magnitude
		if d < bestDistance then
			best = zone
			bestDistance = d
		end
	end
	return best
end

-- Where a call's car gets dropped: the Impound, or the Repair Bay for roadside requests
local function destZone(call: Call, position: Vector3): BasePart?
	return nearestZone(if call.dest == "repair" then "RepairBay" else "Impound", position)
end

local function destName(call: Call): string
	return if call.dest == "repair" then REPAIR_NAME else "the Impound lot"
end

local function atDest(call: Call, position: Vector3): boolean
	local zone = destZone(call, position)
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

local function callOfIncident(id: number): Call?
	for _, call in calls do
		if call.incidentId == id and not call.done then
			return call
		end
	end
	return nil
end

-- Sends a requester their private "open request" state (the V menu shows Cancel while it is open)
local function pushRequestState(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	local call = openRequests[userId]
	PrivateStatus.set(player, { tow = if call then { open = true, price = call.price } else false })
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
	local requesterId = call.requesterId
	if requesterId and openRequests[requesterId] == call then
		openRequests[requesterId] = nil
		pushRequestState(requesterId)
	end
end

-- Wrecks -----------------------------------------------------------------------

local function buildWreck(position: Vector3, yaw: number): Model
	local K = Vehicles.SCALE -- wrecks are car-shaped props: same size as the cars
	local model = Instance.new("Model")
	model.Name = "Wreck"
	local base = CFrame.new(position) * CFrame.Angles(0, yaw, math.rad(math.random(-6, 6)))
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size * K
		p.CFrame = base * CFrame.new(offset * K)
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
	call.waitingSince = os.clock()
	call.assignedSince = 0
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
	call.county = false -- an operator has it: County tow stands down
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
	load.Size = Vector3.new(6, 1.6, 7.5) * Vehicles.SCALE
	load.CFrame = chassis.CFrame * CFrame.new(Vector3.new(0, 4.1, 3.9) * Vehicles.SCALE)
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
	if destZone(call, chassis.Position) then
		notify:FireClient(player, `Hooked up {call.label}. Drive to {destName(call)}.`, 5)
	else
		notify:FireClient(player, "Hooked up, but this map has no drop zone for it yet.", 5)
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
		if call.ownerId == player.UserId then
			notify:FireClient(player, "You can't tow your own vehicle. Ask another operator.")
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
		if call.kind == "vehicle" and occupied(call.target) then
			notify:FireClient(player, "Somebody is still in that vehicle.")
			return
		end
		hook(call, player, truck)
	end)
end

-- Calls ---------------------------------------------------------------------------

local function openCall(
	kind: "wreck" | "vehicle",
	target: Model,
	label: string,
	vehicleName: string,
	ownerId: number?,
	caller: string,
	generatorId: string?,
	sceneId: string?,
	extra: Extra?
): Call?
	local anchor = target.PrimaryPart
	if not anchor then
		return nil
	end
	local position = anchor.Position
	local job = Jobs.byId["Tow"]
	local contract: Contract = if extra then extra.contract else "generated"
	local incident = DispatchService.open({
		audience = "tow",
		category = "tow",
		priority = 3,
		text = if extra then extra.text else `Tow: {label} at {nearestSpotName(position)}`,
		position = position,
		caller = if extra then extra.caller else caller,
		lifetime = if contract == "generated" then EXPIRE_AFTER else CONTRACT_LIFETIME,
		source = if extra then extra.source else "environment",
		generatorId = generatorId,
		sceneId = sceneId,
		origin = if extra then extra.origin else "automated",
	})
	local t = os.clock()
	local call: Call = {
		incidentId = incident.id,
		kind = kind,
		contract = contract,
		dest = if extra then extra.dest else "impound",
		target = target,
		label = label,
		vehicleName = vehicleName,
		ownerId = ownerId,
		requesterId = if extra then extra.requesterId else nil,
		orderedBy = if extra then extra.orderedBy else nil,
		price = if extra then extra.price else (if job then job.pay else 250),
		created = t,
		hooked = false,
		done = false,
		anchored = {},
		lastTouch = t,
		waitingSince = t,
		assignedSince = 0,
		county = false,
		countyAt = 0,
	}
	table.insert(calls, call)
	byTarget[target] = call
	addPrompt(call)
	return call
end

local function countCalls(kind: "wreck" | "vehicle"): number
	local n = 0
	for _, call in calls do
		if call.kind == kind and call.contract == "generated" and not call.done then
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

-- Player requests and police impounds --------------------------------------------------

local function vehicleLabel(model: Model): (string, string)
	local plate = model:GetAttribute("Plate")
	local config = Vehicles.byId[tostring(model:GetAttribute("VehicleId"))]
	return if typeof(plate) == "string" then plate else "NO PLATE", if config then config.name else "vehicle"
end

-- Roadside request: tow the requester's own spawned personal car to the Repair Bay. The price is taken on delivery.
local function requestTow(player: Player)
	if CustodyState.isJailed(player) then
		return
	end
	local model = VehicleService.ownedBy(player)
	if not model or not model.Parent or not model.PrimaryPart or not VehicleService.recordIdOf(model) then
		notify:FireClient(player, "Spawn your own car first. Tow requests are for your personal cars.")
		return
	end
	if openRequests[player.UserId] then
		notify:FireClient(player, "You already have a tow request open.")
		return
	end
	if byTarget[model] or model:GetAttribute("Towing") ~= nil then
		notify:FireClient(player, "That car already has a tow on the way.")
		return
	end
	local t = os.clock()
	local readyAt = (lastRequest[player.UserId] or -math.huge) + Economy.TOW_REQUEST_COOLDOWN
	if t < readyAt then
		notify:FireClient(player, `You can request another tow in {math.ceil(readyAt - t)}s.`)
		return
	end

	local plate, name = vehicleLabel(model)
	local price = Economy.TOW_REQUEST_PRICE
	local call = openCall(
		"vehicle",
		model,
		plate,
		name,
		player.UserId,
		player.DisplayName,
		nil,
		nil,
		{
			contract = "request",
			dest = "repair",
			requesterId = player.UserId,
			price = price,
			text = `Tow request: {plate} ({name}) at {nearestSpotName(model.PrimaryPart.Position)}. Pays ${price}. To {REPAIR_NAME}.`,
			caller = player.DisplayName,
			source = "player",
			origin = "service",
		}
	)
	if not call then
		return
	end
	lastRequest[player.UserId] = t
	openRequests[player.UserId] = call
	pushRequestState(player.UserId)
	notify:FireClient(
		player,
		`Tow requested for {plate}: ${price}, taken only when it's delivered to {REPAIR_NAME}. If no operator takes it, County tow comes (${Economy.TOW_COUNTY_PRICE}).`,
		8
	)
end

local function cancelRequest(player: Player)
	local call = openRequests[player.UserId]
	if not call or call.done then
		notify:FireClient(player, "You have no open tow request.")
		return
	end
	if call.hooked then
		notify:FireClient(player, "An operator already has your car hooked up.")
		return
	end
	cancel(call, "Cancelled by requester")
	notify:FireClient(player, "Tow request cancelled.")
end

-- A wreck (Health 0) only counts after it has been out for a while and while its online owner isn't standing by it:
-- a fresh crash the owner is dealing with isn't grounds.
local WRECK_SPAWN_GRACE = 120
local WRECK_OWNER_NEAR = 40
local MDT_OWNER_NEAR = 60

local function ownerWithin(model: Model, range: number): boolean
	local owner = VehicleService.ownerOf(model)
	local root = if owner then Util.rootOf(owner) else nil
	local chassis = model.PrimaryPart
	return root ~= nil and chassis ~= nil and (root.Position - chassis.Position).Magnitude <= range
end

local function isWreck(model: Model): boolean
	local health = model:GetAttribute("Health")
	if typeof(health) ~= "number" or health > 0 then
		return false
	end
	local spawnedAt = model:GetAttribute("SpawnedAt")
	if typeof(spawnedAt) == "number" and os.clock() - spawnedAt < WRECK_SPAWN_GRACE then
		return false
	end
	return not ownerWithin(model, WRECK_OWNER_NEAR)
end

-- True if this spawned car counts as abandoned or wrecked (grounds for an officer-ordered impound)
local function abandonedOrWrecked(model: Model): boolean
	if isWreck(model) then
		return true
	end
	local since = idleSince[model]
	return since ~= nil and not occupied(model) and os.clock() - since >= ABANDON_AFTER
end

-- MDT "Request Units: Tow" grounds: only a wreck or a suspended registration, never "abandoned", and never a car
-- whose online owner is standing near it.
local function mdtGrounds(model: Model): boolean
	if ownerWithin(model, MDT_OWNER_NEAR) then
		return false
	end
	return VehicleRecords.isWantedVehicle(model) or isWreck(model)
end

-- An officer orders an impound. Server-validated: needs grounds (suspended registration, abandoned / wrecked car,
-- or `fromGroundedStop` = the car of a grounded traffic stop). Creates an Impound tow contract. Returns ok, text.
function TowService.orderImpound(officer: Player, model: Model, fromGroundedStop: boolean): (boolean, string)
	if not Util.isLaw(officer) or not CollectionService:HasTag(model, "OCVehicle") or not model.Parent or not model.PrimaryPart then
		return false, NO_GROUNDS
	end
	if model:GetAttribute("Police") == true then
		return false, NO_GROUNDS -- agency cars aren't impounded
	end
	local grounded = fromGroundedStop or VehicleRecords.isWantedVehicle(model) or abandonedOrWrecked(model)
	if not grounded then
		return false, NO_GROUNDS
	end
	local root = Util.rootOf(officer)
	if not root or (root.Position - model.PrimaryPart.Position).Magnitude > ORDER_RANGE then
		return false, "Get closer to the vehicle."
	end
	if byTarget[model] or model:GetAttribute("Towing") ~= nil then
		return false, "That vehicle already has a tow call."
	end
	local open = 0
	for _, call in calls do
		if call.orderedBy == officer.UserId then
			open += 1
		end
	end
	if open >= MAX_OFFICER_OPEN then
		return false, "You already have several impounds waiting. Let those finish first."
	end
	local t = os.clock()
	if t - (lastOrder[officer.UserId] or -math.huge) < ORDER_COOLDOWN then
		return false, "Wait a moment before ordering another impound."
	end

	local plate, name = vehicleLabel(model)
	local call = openCall(
		"vehicle",
		model,
		plate,
		name,
		VehicleService.ownerIdOf(model),
		officer.DisplayName,
		nil,
		nil,
		{
			contract = "officer",
			dest = "impound",
			orderedBy = officer.UserId,
			price = (Jobs.byId["Tow"] and Jobs.byId["Tow"].pay) or 250,
			text = `Impound: {plate} ({name}) at {nearestSpotName(model.PrimaryPart.Position)}`,
			caller = officer.DisplayName,
			source = "player",
			origin = "officer",
		}
	)
	if not call then
		return false, NO_GROUNDS
	end
	lastOrder[officer.UserId] = t
	ModerationService.logInteraction(officer, `Impound ordered {plate}`, VehicleService.ownerOf(model))
	return true, `Impound ordered for {plate}. A tow operator will pick it up.`
end

-- Charges the requester when their car is delivered. If they can't pay, it becomes an unpaid tow bill on the car.
-- Returns true if the price was actually collected (the operator is paid only what was collected).
local function chargeRequester(owner: Player, record: DataService.VehicleRecord, price: number, name: string): boolean
	local collected = DataService.takeCash(owner, price, "tow_request")
	if collected then
		notify:FireClient(owner, `Your {name} is at {REPAIR_NAME}. Tow paid: -${price}. Take it back from the Repair Bay (V menu), free.`, 7)
	else
		VehicleRecords.addTowBill(owner, record, price, os.time())
		notify:FireClient(owner, `Your {name} is at {REPAIR_NAME}. You couldn't pay the ${price} tow, so it's an unpaid tow bill on that car. Pay it in the V menu.`, 8)
	end
	VehicleRecords.setTowedTo(owner, record, "repair")
	return collected
end

-- Finishing -----------------------------------------------------------------------

local function complete(call: Call, driver: Player)
	if call.done then
		return
	end
	call.done = true
	removeCall(call)
	clearHook(call)

	-- Same pay path as the other jobs (DataService.addCash). Job pay has no AFK gate; a driver
	-- who just reached the drop zone with a load is active by definition. One claim per incident.
	-- Player requests: charge the requester first and pay the operator only what was collected,
	-- so a broke requester plus a friendly operator can't mint money.
	local requestCharged = false
	local collected = true
	if call.contract == "request" and call.kind == "vehicle" then
		local record, owner = VehicleRecords.recordOf(call.target)
		if record and owner then
			requestCharged = true
			collected = chargeRequester(owner, record, call.price, call.vehicleName)
		else
			collected = false
		end
	end
	-- Abandoned-car tows ("Parking enforcement") pay nothing when the owner is online and the car is a free
	-- starter vehicle: otherwise two accounts could farm $250 by abandoning the free Sedan. Logged for staff.
	local noPay = false
	if call.contract == "generated" and call.kind == "vehicle" then
		local ownerId = call.ownerId
		local who = if ownerId then Players:GetPlayerByUserId(ownerId) else nil
		if who then
			local config = Vehicles.byId[tostring(call.target:GetAttribute("VehicleId"))]
			noPay = config ~= nil and config.price <= 0
			ModerationService.logInteraction(driver, `Abandoned-car tow ({call.vehicleName}, owner online){if noPay then ", unpaid (free car)" else ""}`, who)
		end
	end
	-- Alt farming: one paid abandoned-car tow per car owner per hour (the tow still impounds, it just pays $0)
	local capped = false
	if call.contract == "generated" and call.kind == "vehicle" and call.ownerId and not noPay then
		local last = abandonedPaidAt[call.ownerId]
		if last and os.time() - last < ABANDON_PAY_WINDOW then
			capped = true
			ModerationService.logInteraction(driver, `Abandoned-car tow pay capped (owner {call.ownerId} already paid this hour)`, nil)
		end
	end
	local paid = 0
	if collected and not noPay and not capped and IncidentService.get(call.incidentId) and IncidentService.claimReward(call.incidentId, driver) then
		paid = call.price
		local reason = if call.contract == "request" then "tow_request" elseif call.contract == "officer" then "tow_impound" else "tow_generated"
		DataService.addCash(driver, paid, reason)
		if call.contract == "generated" and call.kind == "vehicle" and call.ownerId then
			abandonedPaidAt[call.ownerId] = os.time()
		end
		notify:FireClient(driver, `Delivered {call.label} to {destName(call)}: +${paid}`, 4)
	elseif capped then
		notify:FireClient(driver, `Delivered {call.label}. No contract pay for this car right now.`, 5)
	elseif noPay then
		notify:FireClient(driver, `Delivered {call.label}. No fee: the owner is online and this is a free starter car.`, 5)
	elseif not collected then
		notify:FireClient(driver, `Delivered {call.label}. The customer couldn't pay, so there was no fee.`, 5)
	end

	if call.kind == "vehicle" then
		local record, owner = VehicleRecords.recordOf(call.target)
		if call.contract == "request" then
			if not requestCharged and record and owner then
				chargeRequester(owner, record, call.price, call.vehicleName)
			end
		elseif call.contract == "officer" and record and owner then
			VehicleRecords.setImpounded(owner, record, true)
			notify:FireClient(owner, `Your {call.vehicleName} was impounded. Pay ${Economy.IMPOUND_FEE} at the Impound Lot to release it.`, 7)
		elseif call.contract == "generated" then
			local ownerId = call.ownerId
			local who = if ownerId then Players:GetPlayerByUserId(ownerId) else nil
			if who then
				notify:FireClient(who, `Your {call.vehicleName} was towed to impound.`, 5)
			end
		end
		VehicleService.impound(call.target)
	else
		call.target:Destroy()
	end
	IncidentService.resolve(call.incidentId, if call.dest == "repair" then `Delivered to {REPAIR_NAME}` else "Towed to impound", false)
end

-- County tow: nobody (or nobody in time) took a request or impound. The car is despawned into its destination state.
local function countyTow(call: Call)
	if call.done or call.hooked then
		return
	end
	local target = call.target
	if not target.Parent or not target.PrimaryPart then
		cancel(call, "Vehicle gone")
		return
	end
	if occupied(target) then
		call.countyAt = os.clock() + COUNTY_BUSY_RETRY -- never drop somebody out of their car
		return
	end
	call.done = true
	removeCall(call)
	clearHook(call)
	local record, owner = VehicleRecords.recordOf(target)
	if call.contract == "request" and record and owner then
		chargeRequester(owner, record, Economy.TOW_COUNTY_PRICE, call.vehicleName)
	elseif call.contract == "officer" then
		if record and owner then
			VehicleRecords.setImpounded(owner, record, true)
			notify:FireClient(owner, `County tow impounded your {call.vehicleName}. Pay ${Economy.IMPOUND_FEE} at the Impound Lot to release it.`, 7)
		end
		local officer = if call.orderedBy then Players:GetPlayerByUserId(call.orderedBy) else nil
		if officer then
			notify:FireClient(officer, `County tow impounded {call.label}.`, 5)
		end
	end
	VehicleService.impound(target)
	IncidentService.resolve(call.incidentId, "County tow", false)
end

-- Decides whether County tow should be dispatched for a not-yet-hooked service contract
local function serviceTick(call: Call, incident: IncidentService.Incident)
	local t = os.clock()
	if next(incident.units) ~= nil then
		if call.assignedSince == 0 then
			call.assignedSince = t
		end
		if t - call.assignedSince < ASSIGN_GRACE then
			call.county = false -- an operator has accepted: County tow stands down
			call.waitingSince = t
			return
		end
		-- Accepted but never hooked up: let go of it so the contract can't sit forever
		local units = {}
		for unit in incident.units do
			table.insert(units, unit)
		end
		for _, unit in units do
			IncidentService.unassign(unit, call.incidentId)
			notify:FireClient(unit, "Tow contract released: no hook-up in time.", 4)
		end
		call.assignedSince = 0
		call.waitingSince = t - Economy.TOW_ACCEPT_TIMEOUT -- County tow may start right away
	end
	call.assignedSince = 0
	if not call.county then
		-- With nobody on duty County tow is dispatched at once; otherwise operators get TOW_ACCEPT_TIMEOUT first
		local grace = if #Roles.onDuty("tow") == 0 then 0 else Economy.TOW_ACCEPT_TIMEOUT
		if t - call.waitingSince >= grace then
			call.county = true
			call.countyAt = t + Economy.TOW_COUNTY_DELAY
			local requesterId = call.requesterId
			local requester = if requesterId then Players:GetPlayerByUserId(requesterId) else nil
			if requester then
				notify:FireClient(requester, `County tow is on the way ({Economy.TOW_COUNTY_DELAY}s). Price ${Economy.TOW_COUNTY_PRICE}.`, 6)
			end
		end
	elseif t >= call.countyAt then
		countyTow(call)
	end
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
		elseif call.contract == "generated" and os.clock() - call.created >= EXPIRE_AFTER then
			cancel(call, "Expired")
		elseif call.contract == "generated" and call.kind == "vehicle" and occupied(target) then
			cancel(call, "Owner came back")
		elseif not call.prompt then
			addPrompt(call) -- reopened after a release
		end
		if not call.done and call.contract ~= "generated" and incident then
			serviceTick(call, incident)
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

	-- The operator quit the Tow job (or changed team) mid-tow: put the target back and reopen the call.
	-- Without this the call can never complete (completion needs a Tow worker) and the target stays hidden.
	local hooker = call.hooker
	if hooker and (hooker.Parent ~= Players or not isTow(hooker)) then
		release(call, "You're no longer a tow operator. The tow was dropped.")
		return
	end

	-- Keep the incident from expiring on a long tow
	if hooker and hooker.Parent == Players and os.clock() - call.lastTouch > 60 then
		call.lastTouch = os.clock()
		IncidentService.setStatus(hooker, "transporting")
	end

	if atDest(call, chassis.Position) then
		local driver = driverOf(truck)
		if driver and isTow(driver) and driver.UserId ~= call.ownerId then
			complete(call, driver)
		end
	end
end

-- Waypoint: the destination while towing, else the contract you accepted, else the nearest open call
local function updateWaypoint(player: Player)
	if not isTow(player) then
		hasTarget[player] = nil
		return
	end
	local position: Vector3? = nil
	local name = ""
	local root = Util.rootOf(player)
	local hooked: Call? = nil
	for _, call in calls do
		if call.hooked and call.hooker == player and not call.done then
			hooked = call
			break
		end
	end
	if hooked then
		local truck = towTruckOf(player)
		local from = if truck and truck.PrimaryPart then truck.PrimaryPart.Position elseif root then root.Position else nil
		local zone = if from then destZone(hooked, from) else nil
		if zone then
			position = zone.Position
			name = if hooked.dest == "repair" then "Repair Bay" else "Impound Lot"
		end
	elseif root then
		local accepted = IncidentService.assignedTo(player)
		local mine = if accepted then callOfIncident(accepted.id) else nil
		if mine and mine.target.PrimaryPart then
			position = mine.target.PrimaryPart.Position
			name = `Tow: {mine.label}`
		else
			local bestDistance = math.huge
			for _, call in calls do
				local anchor = call.target.PrimaryPart
				if not call.hooked and not call.done and anchor and call.ownerId ~= player.UserId then
					local d = (anchor.Position - root.Position).Magnitude
					if d < bestDistance then
						bestDistance = d
						position = anchor.Position
						name = `Tow: {call.label}`
					end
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

-- Impound lot: the owner pays the release fee here to spawn a police-impounded car again --------------

local function releaseVehicle(player: Player)
	if CustodyState.isJailed(player) then
		return
	end
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local list: { DataService.VehicleRecord } = {}
	for _, record in profile.vehicleRecords do
		if record.impounded == true then
			table.insert(list, record)
		end
	end
	if #list == 0 then
		notify:FireClient(player, "You have no impounded vehicles.")
		return
	end
	table.sort(list, function(a, b)
		return a.plate < b.plate
	end)
	local record = list[1]
	local ready = RateLimit.cooldown(player, "ImpoundRelease", RELEASE_COOLDOWN)
	if not ready then
		return
	end
	local fee = Economy.IMPOUND_FEE
	if not DataService.takeCash(player, fee, "impound_fee") then
		notify:FireClient(player, `Releasing {record.plate} costs ${fee}.`)
		return
	end
	VehicleRecords.setImpounded(player, record, false)
	VehicleService.applyImpoundFloor(record)
	local config = Vehicles.byId[record.type]
	local name = if config then config.name else record.type
	local text = `Released your {name} ({record.plate}): -${fee}. Pick it up at Greenville Motors.`
	if #list > 1 then
		text ..= ` {#list - 1} more impounded.`
	end
	notify:FireClient(player, text, 6)
end

local function addReleasePrompt(zone: Instance)
	if not zone:IsA("BasePart") or zone:FindFirstChild("ReleasePrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ReleasePrompt"
	prompt.ActionText = `Release vehicle (${Economy.IMPOUND_FEE})`
	prompt.ObjectText = "Impound Lot"
	prompt.HoldDuration = 1
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 30
	prompt.Parent = zone
	prompt.Triggered:Connect(releaseVehicle)
end

-- Remote ----------------------------------------------------------------------------

local function onTowRequest(player: Player, action: unknown, arg: unknown)
	if not RateLimit.allow(player, "TowRequest", 2) then
		return
	end
	if action == "request" then
		requestTow(player)
	elseif action == "cancel" then
		cancelRequest(player)
	elseif action == "impound" and typeof(arg) == "string" then
		if not Util.isLaw(player) then
			return
		end
		local plate = string.upper(string.sub(arg, 1, 12))
		local model = VehicleService.findByPlate(plate)
		if not model then
			notify:FireClient(player, NO_GROUNDS)
			return
		end
		local _, text = TowService.orderImpound(player, model, false)
		notify:FireClient(player, text, 5)
	end
end

function TowService.start()
	towRequest.OnServerEvent:Connect(onTowRequest)

	Players.PlayerRemoving:Connect(function(player)
		hasTarget[player] = nil
		lastOrder[player.UserId] = nil
		-- Driver left mid-tow: the target goes back where it was
		for _, call in calls do
			if call.hooked and call.hooker == player then
				release(call, "Tow dropped.")
			end
		end
	end)

	-- MDT "Request Units: Tow" from an attached call: opens an impound contract only for a vehicle at the scene
	-- that has real grounds (suspended registration, abandoned or wrecked). No grounds, no contract.
	DispatchService.setTowRequestHandler(function(officer, incident)
		if not Util.isLaw(officer) then
			return false, "Only law enforcement can order an impound."
		end
		local origin = incident.position
		local best: Model? = nil
		local bestDistance = SCENE_TOW_RANGE
		for _, model in CollectionService:GetTagged("OCVehicle") do
			if model:IsA("Model") and model.Parent and model.PrimaryPart and model:GetAttribute("Police") ~= true then
				local d = (model.PrimaryPart.Position - origin).Magnitude
				if d < bestDistance and mdtGrounds(model) then
					best = model
					bestDistance = d
				end
			end
		end
		if not best then
			return false, "No vehicle at the scene has grounds to impound."
		end
		ModerationService.logInteraction(officer, `MDT tow request: ${(best:GetAttribute("Plate") or "?")}`, VehicleService.ownerOf(best))
		return TowService.orderImpound(officer, best, false)
	end)

	-- Operators can't take contracts on their own car, and work one tow at a time
	DispatchService.setRespondGate(function(player, incident)
		if incident.audience ~= "tow" then
			return nil
		end
		local call = callOfIncident(incident.id)
		if call and call.ownerId == player.UserId then
			return "You can't take a tow contract on your own vehicle."
		end
		for _, other in calls do
			if other.hooked and other.hooker == player and other ~= call then
				return "Finish your current tow first."
			end
		end
		return nil
	end)

	-- Impound lot release prompt
	for _, zone in CollectionService:GetTagged("Impound") do
		addReleasePrompt(zone)
	end
	CollectionService:GetInstanceAddedSignal("Impound"):Connect(addReleasePrompt)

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

	-- Hooks, drops, expiry, County tow, waypoints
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
