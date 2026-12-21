--!strict
-- Mechanic job and repair orders (addendum s2, s5; Phase 3 "mechanics").
--
-- Orders are incidents for the new "mechanic" audience (calls board for Civilians with Job == "Mechanic"):
--   * car order (origin "service", source "player"): a player's damaged / limp / wrecked personal car is parked at
--     the Repair Bay (an order opens by itself after PARK_SECONDS, so the owner can still use the instant
--     self-service repair first) or the owner uses the "Request repair" prompt at the Repair Desk.
--   * stored order (same origin): the car was towed to the bay (record.towedTo == "repair"). The mechanic works
--     it at the Mechanic Workstation and the car is repaired in the owner's record.
--   * customer order (origin "automated", source "npc"): an NPC customer car at the bay, made by the event director
--     generator "mechanic_customer" when the mechanic role is staffed and no player order is open.
--
-- Work: two hold-prompt stages, Diagnose (F, MECHANIC_DIAGNOSE_HOLD s) then Repair (G, MECHANIC_REPAIR_HOLD s).
-- Prompts sit on the car (car / customer orders) or on the workstation (stored orders). Triggering a stage
-- accepts the order. Completion restores Health to 100 (Limp clears through VehicleCareService).
--
-- Money: the price is shown to the owner up front (notification and the board text) and charged on completion.
-- The mechanic is paid what was collected (customer orders: the generated rate). If the owner can't pay, the
-- repair still happens and an unpaid "repair_bill" goes on the car record (like tow_bill); the mechanic gets
-- nothing. Self-service at the Repair Bay stays as the instant option, priced above these (Economy).
--
-- County shop (fallback, car and stored orders): with no mechanic on duty, or nobody accepting within
-- Economy.MECHANIC_ACCEPT_TIMEOUT, the County shop repairs it MECHANIC_COUNTY_DELAY seconds later at
-- MECHANIC_COUNTY_MULT x the price. A mechanic accepting in the meantime stands it down.
--
-- Anti-farm: a mechanic can't take an order on their own car; one open order per vehicle record; one order at a
-- time per mechanic (IncidentService.assign); reward claimed once per incident; hold time checked server side;
-- NPC customers come from the director with a cooldown and a cap, and never while a player order is open.
--
-- Map hooks (tags): RepairBay (where cars are), RepairStation (workstation), RepairDesk (request prompt).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Roles = require(ReplicatedStorage.Shared.Roles)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local BAY_RANGE = 26 * Vehicles.SCALE -- a car this close (flat) to a RepairBay counts as at the bay
local PARK_SECONDS = 12 -- parked and damaged this long at the bay before an order opens by itself
local PARK_SPEED = 8 -- studs/s
local WORK_RANGE = 24 * Vehicles.SCALE -- the mechanic must be this close to the car's middle when a stage finishes
local STATION_RANGE = 25
local PROMPT_RANGE = 14 -- workstation and desk prompts (car prompts use CAR_PROMPT_RANGE)
local CAR_PROMPT_RANGE = PROMPT_RANGE * Vehicles.SCALE -- the car prompt sits on its middle and the car is bigger
local HOLD_SLACK = 0.7 -- fraction of the prompt hold that must really have been held
local ORDER_LIFETIME = 900
local ASSIGN_GRACE = 300 -- accepted but no progress in this long: released
local COUNTY_BUSY_RETRY = 30
local CUSTOMER_LIFETIME = 600
local NO_MECHANIC_CLEANUP = 120 -- NPC customers leave when nobody has been on duty this long
local SCAN_EVERY = 5
local DESK_COOLDOWN = 6
local SLOT_X = { -5 * Vehicles.SCALE, 5 * Vehicles.SCALE } -- customer car slots across the bay

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local MechanicService = {}

type Kind = "car" | "stored" | "customer"
type Stage = "diagnose" | "repair"

type Order = {
	incidentId: number,
	kind: Kind,
	car: Model?, -- car / customer: the model the prompts sit on
	ownerId: number?,
	recordId: string?,
	vehicleType: string?,
	label: string,
	vehicleName: string,
	position: Vector3, -- waypoint
	price: number, -- the owner pays this (customer orders: the generated rate)
	countyPrice: number,
	stage: Stage,
	created: number,
	waitingSince: number, -- since when nobody has been working this order
	assignedSince: number, -- 0 while nobody is assigned
	lastProgress: number,
	county: boolean,
	countyAt: number,
	done: boolean,
	prompts: { ProximityPrompt },
}

local orders: { Order } = {}
local byRecord: { [string]: Order } = {}
local byCar: { [Model]: Order } = {}
local parkedSince: { [Model]: number } = InstanceMap() :: any
local hasTarget: { [Player]: boolean } = {}
local noMechanicSince = 0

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

local function nearestPart(tagName: string, position: Vector3): BasePart?
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, part in taggedParts(tagName) do
		local d = (part.Position - position).Magnitude
		if d < bestDistance then
			best = part
			bestDistance = d
		end
	end
	return best
end

local function flat(a: Vector3, b: Vector3): number
	return (Vector3.new(a.X, 0, a.Z) - Vector3.new(b.X, 0, b.Z)).Magnitude
end

local function inBay(model: Model): boolean
	local chassis = model.PrimaryPart
	if not chassis then
		return false
	end
	local bay = nearestPart("RepairBay", chassis.Position)
	return bay ~= nil and flat(bay.Position, chassis.Position) <= BAY_RANGE
end

local function isMechanic(player: Player): boolean
	return Roles.roleOf(player) == "mechanic"
end

local function occupied(model: Model): boolean
	for _, child in model:GetChildren() do
		if (child:IsA("Seat") or child:IsA("VehicleSeat")) and child.Occupant ~= nil then
			return true
		end
	end
	return false
end

local function healthOf(model: Model): number
	local health = model:GetAttribute("Health")
	return if typeof(health) == "number" then health else 100
end

local function roundTo5(n: number): number
	return math.floor(n / 5 + 0.5) * 5
end

local function priceFor(health: number): number
	local missing = math.clamp(100 - health, 0, 100)
	return roundTo5(Economy.MECHANIC_BASE + missing * Economy.MECHANIC_PER_POINT)
end

local function orderOfIncident(id: number): Order?
	for _, order in orders do
		if order.incidentId == id and not order.done then
			return order
		end
	end
	return nil
end

local function removeOrder(order: Order)
	local i = table.find(orders, order)
	if i then
		table.remove(orders, i)
	end
	local recordId = order.recordId
	if recordId and byRecord[recordId] == order then
		byRecord[recordId] = nil
	end
	local car = order.car
	if car and byCar[car] == order then
		byCar[car] = nil
	end
	for _, prompt in order.prompts do
		prompt:Destroy()
	end
	order.prompts = {}
end

local function findRecord(owner: Player, recordId: string): DataService.VehicleRecord?
	local profile = DataService.get(owner)
	return if profile then profile.vehicleRecords[recordId] else nil
end

-- Closes an order without repairing or paying
local function cancelOrder(order: Order, resolution: string)
	if order.done then
		return
	end
	order.done = true
	removeOrder(order)
	if order.kind == "customer" and order.car then
		order.car:Destroy()
	end
	local incident = IncidentService.get(order.incidentId)
	if incident then
		local units = {}
		for unit in incident.units do
			table.insert(units, unit)
		end
		for _, unit in units do
			IncidentService.unassign(unit, order.incidentId)
		end
	end
	IncidentService.resolve(order.incidentId, resolution, true)
end

-- Customer car prop ------------------------------------------------------------

local function buildCustomerCar(cf: CFrame, health: number): Model
	local K = Vehicles.SCALE -- car-shaped prop, same size as the real cars
	local model = Instance.new("Model")
	model.Name = "CustomerCar"
	local colors = { Color3.fromRGB(150, 60, 55), Color3.fromRGB(70, 90, 130), Color3.fromRGB(190, 180, 150), Color3.fromRGB(60, 100, 80) }
	local color = colors[math.random(1, #colors)]
	local function piece(name: string, size: Vector3, offset: Vector3, c: Color3, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size * K
		p.CFrame = cf * CFrame.new(offset * K)
		p.Color = c
		p.Material = Enum.Material.Metal
		if shape then
			p.Shape = shape
		end
		p.Parent = model
		return p
	end
	local body = piece("Body", Vector3.new(6.4, 2, 12.5), Vector3.new(0, 1.6, 0), color)
	piece("Cabin", Vector3.new(5.4, 1.6, 6), Vector3.new(0, 3.4, 0.8), Color3.fromRGB(30, 34, 40))
	for _, x in { -3.4, 3.4 } do
		for _, z in { -4, 4 } do
			piece("Wheel", Vector3.new(1.2, 2.8, 2.8), Vector3.new(x, 1.2, z), Color3.fromRGB(20, 20, 20), Enum.PartType.Cylinder)
		end
	end
	model.PrimaryPart = body
	model:SetAttribute("Health", health)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "DamageSmoke"
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Lifetime = NumberRange.new(1.2, 2.2)
	smoke.Speed = NumberRange.new(4, 8)
	smoke.Rate = 10
	smoke.Color = ColorSequence.new(Color3.fromRGB(110, 110, 110))
	smoke.EmissionDirection = Enum.NormalId.Top
	smoke.Parent = body
	CollectionService:AddTag(model, "RepairCustomer")
	return model
end

-- A free customer slot in the bay (no car or other customer in the way)
local function freeSlot(): CFrame?
	local bay = nearestPart("RepairBay", Vector3.zero)
	if not bay then
		return nil
	end
	local others = {}
	for _, model in CollectionService:GetTagged("OCVehicle") do
		table.insert(others, model)
	end
	for _, model in CollectionService:GetTagged("RepairCustomer") do
		table.insert(others, model)
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = others
	for _, x in SLOT_X do
		local cf = CFrame.new(bay.Position + Vector3.new(x, 1.6, 0))
		if #workspace:GetPartBoundsInBox(cf, Vector3.new(9, 6, 16) * Vehicles.SCALE, params) == 0 then
			return cf
		end
	end
	return nil
end

-- Orders ---------------------------------------------------------------------

local setPrompts: (Order) -> ()

type OpenArgs = {
	kind: Kind,
	car: Model?,
	ownerId: number?,
	recordId: string?,
	vehicleType: string?,
	label: string,
	vehicleName: string,
	health: number,
	position: Vector3,
	text: string,
	caller: string,
	source: IncidentService.Source,
	origin: IncidentService.Origin,
	generatorId: string?,
}

local function openOrder(args: OpenArgs): Order
	local price = priceFor(args.health)
	local incident = DispatchService.open({
		audience = "mechanic",
		category = "repair",
		priority = 3,
		text = args.text,
		position = args.position,
		caller = args.caller,
		lifetime = if args.kind == "customer" then CUSTOMER_LIFETIME else ORDER_LIFETIME,
		source = args.source,
		generatorId = args.generatorId,
		origin = args.origin,
	})
	local t = os.clock()
	local order: Order = {
		incidentId = incident.id,
		kind = args.kind,
		car = args.car,
		ownerId = args.ownerId,
		recordId = args.recordId,
		vehicleType = args.vehicleType,
		label = args.label,
		vehicleName = args.vehicleName,
		position = args.position,
		price = price,
		countyPrice = roundTo5(price * Economy.MECHANIC_COUNTY_MULT),
		stage = "diagnose",
		created = t,
		waitingSince = t,
		assignedSince = 0,
		lastProgress = t,
		county = false,
		countyAt = 0,
		done = false,
		prompts = {},
	}
	table.insert(orders, order)
	if args.recordId then
		byRecord[args.recordId] = order
	end
	if args.car then
		byCar[args.car] = order
	end
	setPrompts(order)
	return order
end

-- Tells the owner the price up front
local function announce(owner: Player, order: Order)
	notify:FireClient(
		owner,
		`Repair ordered for {order.label}: ${order.price}, charged when it's done. No mechanic in {Economy.MECHANIC_ACCEPT_TIMEOUT}s and the County shop does it for ${order.countyPrice}. Instant self-service is ${Economy.REPAIR_BASIC}-{Economy.REPAIR_MAJOR}.`,
		9
	)
end

local function createCarOrder(owner: Player, model: Model): Order?
	local recordId = VehicleService.recordIdOf(model)
	local chassis = model.PrimaryPart
	if not recordId or not chassis or byRecord[recordId] or byCar[model] then
		return nil
	end
	local config = Vehicles.byId[tostring(model:GetAttribute("VehicleId"))]
	local plate = model:GetAttribute("Plate")
	local label = if typeof(plate) == "string" then plate else "car"
	local name = if config then config.name else "vehicle"
	local health = healthOf(model)
	local order = openOrder({
		kind = "car",
		car = model,
		ownerId = owner.UserId,
		recordId = recordId,
		vehicleType = nil,
		label = label,
		vehicleName = name,
		health = health,
		position = chassis.Position,
		text = `Repair: {label} ({name}) at the Repair Bay, health {math.floor(health)}%. Pays ${priceFor(health)}, paid by the owner.`,
		caller = owner.DisplayName,
		source = "player",
		origin = "service",
		generatorId = nil,
	})
	announce(owner, order)
	return order
end

local function createStoredOrder(owner: Player, record: DataService.VehicleRecord, health: number): Order?
	if byRecord[record.id] then
		return nil
	end
	local config = Vehicles.byId[record.type]
	local name = if config then config.name else record.type
	local station = nearestPart("RepairStation", Vector3.zero) or nearestPart("RepairBay", Vector3.zero)
	if not station then
		return nil
	end
	local order = openOrder({
		kind = "stored",
		car = nil,
		ownerId = owner.UserId,
		recordId = record.id,
		vehicleType = record.type,
		label = record.plate,
		vehicleName = name,
		health = health,
		position = station.Position,
		text = `Repair: {record.plate} ({name}) towed in, health {math.floor(health)}%. Work it at the Mechanic Workstation. Pays ${priceFor(health)}.`,
		caller = owner.DisplayName,
		source = "player",
		origin = "service",
		generatorId = nil,
	})
	announce(owner, order)
	return order
end

local function spawnCustomer(): number?
	local cf = freeSlot()
	if not cf then
		return nil
	end
	local health = math.random(20, 70)
	local model = buildCustomerCar(cf, health)
	model.Parent = workspace
	local names = { "Mrs. Carter", "Mr. Dawson", "Tyrell", "Ms. Alvarez", "Old Pete", "Janelle" }
	local customer = names[math.random(1, #names)]
	local order = openOrder({
		kind = "customer",
		car = model,
		ownerId = nil,
		recordId = nil,
		vehicleType = nil,
		label = "customer car",
		vehicleName = "customer car",
		health = health,
		position = cf.Position,
		text = `Repair: {customer}'s car at the Repair Bay, health {health}%. Pays ${priceFor(health)}.`,
		caller = customer,
		source = "npc",
		origin = "automated",
		generatorId = "mechanic_customer",
	})
	return order.incidentId
end

-- Opens one NPC customer order now, ignoring the director (admin test command)
function MechanicService.spawnCustomer(): number?
	return spawnCustomer()
end

-- Work -----------------------------------------------------------------------

local DIAGNOSES = {
	"worn brake pads and a bent bumper bracket",
	"a cracked radiator hose and dented panels",
	"a loose suspension arm and a rattling exhaust",
	"a misfiring cylinder and a leaking gasket",
	"a sagging subframe and a busted headlight",
}

-- Pays out and restores the car. worker is nil for the County shop.
local function completeOrder(order: Order, worker: Player?, county: boolean)
	if order.done then
		return
	end
	local owner = if order.ownerId then Players:GetPlayerByUserId(order.ownerId) else nil
	if order.kind ~= "customer" and not owner then
		cancelOrder(order, "Owner left")
		return
	end
	order.done = true
	removeOrder(order)

	local price = if county then order.countyPrice else order.price
	local collected = true
	if order.kind == "customer" then
		local car = order.car
		if car then
			car:SetAttribute("Health", 100)
			local smoke = car.PrimaryPart and car.PrimaryPart:FindFirstChild("DamageSmoke")
			if smoke then
				smoke:Destroy()
			end
			task.delay(6, function()
				car:Destroy()
			end)
		end
	elseif owner then
		local record = findRecord(owner, order.recordId or "")
		collected = DataService.takeCash(owner, price, "repair_order")
		if not collected and record then
			VehicleRecords.addRepairBill(owner, record, price, os.time())
		end
		if order.kind == "car" then
			if order.car then
				order.car:SetAttribute("Health", 100) -- VehicleCareService clears Limp / smoke from this
			end
		elseif order.vehicleType then
			VehicleService.setSavedHealth(owner, order.vehicleType, 100)
		end
		local by = if county then "The County shop" else "A mechanic"
		if collected then
			notify:FireClient(owner, `{by} repaired your {order.vehicleName}: -${price}.`, 6)
		else
			notify:FireClient(owner, `{by} repaired your {order.vehicleName}. You couldn't pay ${price}, so it's an unpaid repair bill. Pay it in the V menu or the phone.`, 8)
		end
	end

	local resolution = "County shop repair"
	if worker and not county then
		resolution = `Repaired by {worker.DisplayName}`
		if collected and IncidentService.get(order.incidentId) and IncidentService.claimReward(order.incidentId, worker) then
			DataService.addCash(worker, price, if order.kind == "customer" then "repair_customer" else "repair_order")
			notify:FireClient(worker, `Repair done: +${price}`, 4)
		elseif not collected then
			notify:FireClient(worker, "Repair done, but the customer couldn't pay, so no fee.", 5)
		end
	end
	IncidentService.resolve(order.incidentId, resolution, false)
end

local function stageHold(stage: Stage): number
	return if stage == "diagnose" then Economy.MECHANIC_DIAGNOSE_HOLD else Economy.MECHANIC_REPAIR_HOLD
end

-- A mechanic finished a prompt stage on this order. All checks are here (the prompt only says "held").
local function attemptStage(player: Player, order: Order, stage: Stage, held: number)
	if order.done then
		return
	end
	if not isMechanic(player) or CustodyState.isJailed(player) then
		notify:FireClient(player, "Take the Mechanic job at the Job Center first.")
		return
	end
	if order.ownerId == player.UserId then
		notify:FireClient(player, "You can't take a repair order on your own car. Ask another mechanic.")
		return
	end
	local incident = IncidentService.get(order.incidentId)
	if not incident then
		return
	end
	for unit in incident.units do
		if unit ~= player then
			notify:FireClient(player, "Another mechanic has this order.")
			return
		end
	end
	if stage ~= order.stage then
		notify:FireClient(player, if order.stage == "repair" then "Already diagnosed. Hold G to repair." else "Diagnose it first (hold F).")
		return
	end
	if held < stageHold(stage) * HOLD_SLACK then
		return -- the prompt fired without the hold being held
	end
	local root = Util.rootOf(player)
	if not root then
		return
	end
	if order.kind == "stored" then
		local station = nearestPart("RepairStation", root.Position)
		if not station or (station.Position - root.Position).Magnitude > STATION_RANGE then
			return
		end
	else
		local car = order.car
		local chassis = car and car.PrimaryPart
		if not car or not chassis or (chassis.Position - root.Position).Magnitude > WORK_RANGE then
			notify:FireClient(player, "Stay close to the car.")
			return
		end
		if order.kind == "car" and (occupied(car) or chassis.AssemblyLinearVelocity.Magnitude > PARK_SPEED) then
			notify:FireClient(player, "Ask the driver to step out and park it.")
			return
		end
	end

	if not incident.units[player] then
		if not IncidentService.assign(player, order.incidentId) then
			return
		end
		order.county = false
	end
	order.assignedSince = os.clock()
	order.lastProgress = os.clock()
	order.waitingSince = os.clock()

	if stage == "diagnose" then
		order.stage = "repair"
		setPrompts(order)
		IncidentService.setStatus(player, "onscene")
		notify:FireClient(player, `Diagnosis: {DIAGNOSES[math.random(1, #DIAGNOSES)]}. Now repair it (hold G).`, 6)
	else
		completeOrder(order, player, false)
	end
end

local function makePrompt(parent: Instance, stage: Stage, objectText: string, onDone: (Player, number) -> (), range: number?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = if stage == "diagnose" then "DiagnosePrompt" else "RepairPrompt"
	prompt.ActionText = if stage == "diagnose" then "Diagnose" else "Repair"
	prompt.ObjectText = objectText
	prompt.HoldDuration = stageHold(stage)
	prompt.KeyboardKeyCode = if stage == "diagnose" then Enum.KeyCode.F else Enum.KeyCode.G
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = range or PROMPT_RANGE
	prompt:SetAttribute("Job", "Mechanic") -- the client hides prompts for other jobs
	local began: { [Player]: number } = {}
	prompt.PromptButtonHoldBegan:Connect(function(player)
		began[player] = os.clock()
	end)
	prompt.Triggered:Connect(function(player)
		local start = began[player]
		began[player] = nil
		onDone(player, if start then os.clock() - start else 0)
	end)
	prompt.Parent = parent
	return prompt
end

-- Car and customer orders carry their own prompt for the current stage. Stored orders use the workstation.
setPrompts = function(order: Order)
	for _, prompt in order.prompts do
		prompt:Destroy()
	end
	order.prompts = {}
	local car = order.car
	local anchor = car and car.PrimaryPart
	if not anchor then
		return
	end
	local stage: Stage = order.stage
	table.insert(
		order.prompts,
		makePrompt(anchor, stage, order.label, function(player, held)
			attemptStage(player, order, stage, held)
		end, CAR_PROMPT_RANGE)
	)
end

-- Workstation: works the player's accepted stored order, or accepts the oldest open one
local function onStation(player: Player, stage: Stage, held: number)
	if not isMechanic(player) then
		notify:FireClient(player, "Take the Mechanic job at the Job Center first.")
		return
	end
	local order: Order? = nil
	local mine = IncidentService.assignedTo(player)
	local assigned = if mine then orderOfIncident(mine.id) else nil
	if assigned and assigned.kind == "stored" then
		order = assigned
	else
		local oldest = math.huge
		for _, candidate in orders do
			if candidate.kind == "stored" and not candidate.done and candidate.created < oldest and candidate.ownerId ~= player.UserId then
				local incident = IncidentService.get(candidate.incidentId)
				if incident and next(incident.units) == nil then
					order = candidate
					oldest = candidate.created
				end
			end
		end
	end
	if not order then
		notify:FireClient(player, "No towed-in cars waiting at the workstation.")
		return
	end
	attemptStage(player, order, stage, held)
end

-- Owner side -------------------------------------------------------------------

local function requestRepair(owner: Player)
	if CustodyState.isJailed(owner) or not DataService.isLoaded(owner) then
		return
	end
	local ready = RateLimit.cooldown(owner, "RepairRequest", DESK_COOLDOWN)
	if not ready then
		return
	end
	local model = VehicleService.ownedBy(owner)
	if model and model.Parent and VehicleService.recordIdOf(model) and inBay(model) then
		if healthOf(model) >= 100 then
			notify:FireClient(owner, "Nothing to fix.")
		elseif byCar[model] or byRecord[VehicleService.recordIdOf(model) or ""] then
			notify:FireClient(owner, "Your car already has a repair order open.")
		else
			createCarOrder(owner, model)
		end
		return
	end
	local profile = DataService.get(owner)
	if profile then
		for _, record in profile.vehicleRecords do
			if record.towedTo == "repair" then
				local health = VehicleService.savedHealth(owner, record.type) or 100
				if byRecord[record.id] then
					notify:FireClient(owner, "Your car already has a repair order open.")
				elseif health >= 100 then
					notify:FireClient(owner, "Nothing to fix.")
				else
					createStoredOrder(owner, record, health)
				end
				return
			end
		end
	end
	notify:FireClient(owner, "Park your damaged car in the Repair Bay first (or get it towed here).")
end

-- Per-second upkeep -------------------------------------------------------------

local function serviceTick(order: Order, incident: IncidentService.Incident)
	local t = os.clock()
	if next(incident.units) ~= nil then
		if order.assignedSince == 0 then
			order.assignedSince = t
		end
		order.county = false -- a mechanic has it: the County shop stands down
		order.waitingSince = t
		if t - math.max(order.assignedSince, order.lastProgress) > ASSIGN_GRACE then
			local units = {}
			for unit in incident.units do
				table.insert(units, unit)
			end
			for _, unit in units do
				IncidentService.unassign(unit, order.incidentId)
				notify:FireClient(unit, "Repair order released: no progress in time.", 4)
			end
			order.assignedSince = 0
			order.stage = "diagnose"
			setPrompts(order)
			order.waitingSince = t - Economy.MECHANIC_ACCEPT_TIMEOUT -- the County shop may start right away
		end
		return
	end
	order.assignedSince = 0
	if not order.county then
		local grace = if #Roles.onDuty("mechanic") == 0 then 0 else Economy.MECHANIC_ACCEPT_TIMEOUT
		if t - order.waitingSince >= grace then
			order.county = true
			order.countyAt = t + Economy.MECHANIC_COUNTY_DELAY
			local owner = if order.ownerId then Players:GetPlayerByUserId(order.ownerId) else nil
			if owner then
				notify:FireClient(owner, `The County shop will repair your {order.vehicleName} in {Economy.MECHANIC_COUNTY_DELAY}s for ${order.countyPrice}.`, 6)
			end
		end
	elseif t >= order.countyAt then
		local car = order.car
		if order.kind == "car" and car and occupied(car) then
			order.countyAt = t + COUNTY_BUSY_RETRY -- never work on a car somebody is sitting in
			return
		end
		completeOrder(order, nil, true)
	end
end

local function tickOrder(order: Order)
	if order.done then
		return
	end
	local incident = IncidentService.get(order.incidentId)
	if not incident or incident.status == "resolved" or incident.status == "cancelled" then
		cancelOrder(order, "Call closed")
		return
	end
	local owner = if order.ownerId then Players:GetPlayerByUserId(order.ownerId) else nil
	if order.kind == "customer" then
		if #Roles.onDuty("mechanic") == 0 then
			if noMechanicSince == 0 then
				noMechanicSince = os.clock()
			elseif os.clock() - noMechanicSince > NO_MECHANIC_CLEANUP then
				cancelOrder(order, "No mechanic on duty")
			end
		else
			noMechanicSince = 0
		end
		return
	end
	if not owner then
		cancelOrder(order, "Owner left")
		return
	end
	if order.kind == "car" then
		local car = order.car
		if not car or not car.Parent or not car.PrimaryPart or VehicleService.ownerOf(car) ~= owner then
			cancelOrder(order, "Car gone")
			return
		end
		if healthOf(car) >= 100 then
			cancelOrder(order, "Already repaired")
			return
		end
		if not inBay(car) then
			cancelOrder(order, "Car left the bay")
			return
		end
	else
		local record = findRecord(owner, order.recordId or "")
		if not record or record.towedTo ~= "repair" then
			cancelOrder(order, "Owner took the car back")
			return
		end
	end
	serviceTick(order, incident)
end

-- Opens orders for damaged cars parked at the bay and for towed-in cars nobody has ordered yet
local function scan()
	local t = os.clock()
	for _, player in Players:GetPlayers() do
		if not DataService.isLoaded(player) then
			continue
		end
		local model = VehicleService.ownedBy(player)
		local chassis = model and model.PrimaryPart
		local recordId = if model then VehicleService.recordIdOf(model) else nil
		if model and chassis and recordId and inBay(model) and healthOf(model) < Economy.MECHANIC_ORDER_BELOW and not byRecord[recordId] then
			if chassis.AssemblyLinearVelocity.Magnitude <= PARK_SPEED then
				local since = parkedSince[model]
				if not since then
					parkedSince[model] = t
				elseif t - since >= PARK_SECONDS then
					parkedSince[model] = nil
					createCarOrder(player, model)
				end
			else
				parkedSince[model] = nil
			end
		elseif model then
			parkedSince[model] = nil
		end

		local profile = DataService.get(player)
		if profile then
			for _, record in profile.vehicleRecords do
				if record.towedTo == "repair" and not byRecord[record.id] then
					local health = VehicleService.savedHealth(player, record.type) or 100
					if health < Economy.MECHANIC_ORDER_BELOW then
						createStoredOrder(player, record, health)
					end
				end
			end
		end
	end
end

-- Waypoint: the order you accepted, else the nearest open order, else the garage
local function updateWaypoint(player: Player)
	if not isMechanic(player) then
		hasTarget[player] = nil
		return
	end
	local root = Util.rootOf(player)
	local position: Vector3? = nil
	local name = ""
	local mine = IncidentService.assignedTo(player)
	local assigned = if mine then orderOfIncident(mine.id) else nil
	if assigned then
		position = assigned.position
		name = `Repair: {assigned.label}`
	elseif root then
		local best = math.huge
		for _, order in orders do
			if not order.done and order.ownerId ~= player.UserId then
				local d = (order.position - root.Position).Magnitude
				if d < best then
					best = d
					position = order.position
					name = `Repair: {order.label}`
				end
			end
		end
		if not position then
			local bay = nearestPart("RepairBay", root.Position)
			if bay then
				position = bay.Position
				name = "Greenville Auto Repair"
			end
		end
	end
	if position then
		player:SetAttribute("JobTarget", position)
		player:SetAttribute("JobTargetName", name)
		hasTarget[player] = true
	end
end

-- Start ---------------------------------------------------------------------------

local function setupStation(station: Instance)
	if not station:IsA("BasePart") or station:FindFirstChild("DiagnosePrompt") then
		return
	end
	makePrompt(station, "diagnose", "Workstation", function(player, held)
		onStation(player, "diagnose", held)
	end)
	makePrompt(station, "repair", "Workstation", function(player, held)
		onStation(player, "repair", held)
	end)
end

local function setupDesk(desk: Instance)
	if not desk:IsA("BasePart") or desk:FindFirstChild("RequestPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RequestPrompt"
	prompt.ActionText = "Request repair"
	prompt.ObjectText = "Repair Desk"
	prompt.HoldDuration = 1
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_RANGE
	prompt.Parent = desk
	prompt.Triggered:Connect(requestRepair)
end

local function openCustomerOrders(): number
	local n = 0
	for _, order in orders do
		if order.kind == "customer" and not order.done then
			n += 1
		end
	end
	return n
end

local function playerOrderOpen(): boolean
	for _, order in orders do
		if order.kind ~= "customer" and not order.done then
			return true
		end
	end
	return false
end

function MechanicService.start()
	for _, station in CollectionService:GetTagged("RepairStation") do
		setupStation(station)
	end
	CollectionService:GetInstanceAddedSignal("RepairStation"):Connect(setupStation)
	for _, desk in CollectionService:GetTagged("RepairDesk") do
		setupDesk(desk)
	end
	CollectionService:GetInstanceAddedSignal("RepairDesk"):Connect(setupDesk)

	-- A mechanic can't take an order on their own car
	DispatchService.setRespondGate(function(player, incident)
		if incident.audience ~= "mechanic" then
			return nil
		end
		local order = orderOfIncident(incident.id)
		if order and order.ownerId == player.UserId then
			return "You can't take a repair order on your own car."
		end
		return nil
	end)

	Players.PlayerRemoving:Connect(function(player)
		hasTarget[player] = nil
	end)

	-- NPC customers: only while the mechanic role is staffed (the director checks) and no player order is open
	EventDirector.register({
		id = "mechanic_customer",
		role = "mechanic",
		cooldown = Economy.MECHANIC_CUSTOMER_COOLDOWN,
		maxConcurrent = 2,
		perDutyPlayer = 1,
		idleBeforeSpawn = 0,
		canSpawn = function()
			return not playerOrderOpen() and openCustomerOrders() < 2 and freeSlot() ~= nil
		end,
		spawn = spawnCustomer,
	})

	task.spawn(function()
		local sinceScan = 0
		while true do
			task.wait(1)
			sinceScan += 1
			if sinceScan >= SCAN_EVERY then
				sinceScan = 0
				scan()
			end
			for i = #orders, 1, -1 do
				local order = orders[i]
				if order then
					tickOrder(order)
				end
			end
			for _, player in Players:GetPlayers() do
				updateWaypoint(player)
			end
		end
	end)
end

return MechanicService
