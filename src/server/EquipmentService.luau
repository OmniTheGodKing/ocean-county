--!strict
-- Equipment (system 8): placed gear (cone, flare, evidence marker, spike strip, stop stick), held tools (clipboard,
-- riot shield, flashlight, radar gun) and flat tires.
--
-- Placing: the client shows a ghost and sends EquipmentAction("place", itemId, position, yaw). The server only
-- trusts the XZ it gets: it re-finds the ground, checks reach, slope, line of sight, spawn clearance and limits, then
-- builds the model itself. Placed gear is gone after StoreItems.PLACED_LIFETIME, when its owner leaves, or on pickup.
--
-- Flat tires: EquipmentService.flatten(model). Spike strips and stop sticks are checked on the server from the path
-- a car swept since the last step (segment against the strip's box), so fast cars can't skip over one, and nothing
-- uses Touched. The loop only runs while strips exist.
--   Attributes set on a flattened car: FlatTires (bool), FlatSpeed (0.35), FlatPull (-1 or 1). VehicleController
--   multiplies top speed by FlatSpeed and steers by FlatPull.
--   EquipmentService.repair(model) clears it. Repairs that raise Health clear it too.
--
-- Radar gun: shows a speed number only. It never grants grounds; TrafficService observation stays the only source.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local CustodyState = require(script.Parent.CustodyState)
local RateLimit = require(script.Parent.RateLimit)
local StoreItems = require(ReplicatedStorage.Shared.StoreItems)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Traffic = require(ReplicatedStorage.Shared.Traffic)
local Util = require(ReplicatedStorage.Shared.Util)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local remotes = ReplicatedStorage.Remotes
local equipmentAction = remotes.EquipmentAction :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local MAX_SLOPE_NORMAL_Y = 0.88 -- about 28 degrees
local MAX_PLACED_TOTAL = 90
local MAX_FLAT_STRIPS = 40
local STEP = 1 / 30 -- strip checks per second
local TELEPORT_JUMP = 400 -- a bigger move than this in one step is a respawn, not driving

type Placed = {
	model: Model,
	owner: Player,
	itemId: string,
	number: number?,
	at: number,
	strip: boolean,
}

type Flat = {
	untilAt: number,
	side: number,
	healthConn: RBXScriptConnection?,
	lastHealth: number,
}

local EquipmentService = {}

local placed: { Placed } = {}
local placedByOwner: { [Player]: { Placed } } = {}
local flats: { [Model]: Flat } = {}
local lastPos: { [Model]: Vector3 } = InstanceMap() :: any
local vehicleCache: { Model } = {}
local vehicleCacheAt = 0
local spawnCache: { BasePart } = {}
local spawnCacheAt = -1000
local stripConn: RBXScriptConnection? = nil
local flatConn: RBXScriptConnection? = nil
local stepAccum = 0
local folder: Folder
local radarToken: { [Tool]: number } = InstanceMap() :: any

local isLaw = Util.isLaw
local now = Util.now

-- Held tools ---------------------------------------------------------------------------------------------------

-- A Tool for a non-gun StoreItems entry (guns come from WeaponService.makeTool)
function EquipmentService.makeTool(itemId: string): Tool?
	local item = StoreItems.byId[itemId]
	if not item or item.kind ~= "tool" then
		return nil
	end
	local model = StoreItems.build(itemId, { held = true })
	local tool = Instance.new("Tool")
	tool.Name = item.name
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool:SetAttribute("ItemId", itemId)
	if item.place then
		tool:SetAttribute("Placeable", true)
		tool.ToolTip = "Click to place, R to turn"
	elseif itemId == "flashlight" then
		tool.ToolTip = "Click to turn the light on or off"
	elseif itemId == "radar" then
		tool.ToolTip = "Aim at a car and click"
	elseif itemId == "riot_shield" then
		tool.ToolTip = "Blocks shots from the front while held"
	end
	for _, child in model:GetChildren() do
		child.Parent = tool
	end
	model:Destroy()

	if itemId == "flashlight" then
		local function setLight(on: boolean)
			tool:SetAttribute("On", on)
			local beam = tool:FindFirstChild("Beam", true)
			if beam and beam:IsA("SpotLight") then
				beam.Enabled = on
			end
		end
		tool.Equipped:Connect(function()
			setLight(true)
		end)
		tool.Unequipped:Connect(function()
			setLight(false)
		end)
	end
	return tool
end

local function equippedItem(player: Player, itemId: string): Tool?
	local tool = if player.Character then player.Character:FindFirstChildOfClass("Tool") else nil
	if tool and tool:GetAttribute("ItemId") == itemId then
		return tool
	end
	return nil
end

-- Hands tied, down, jailed, hands up or tased: no using gear
local function free(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil
		and humanoid.Health > 0
		and not (
			player:GetAttribute("Cuffed")
			or player:GetAttribute("Downed")
			or player:GetAttribute("Surrendered")
			or player:GetAttribute("Tased")
			or CustodyState.isJailed(player)
		)
end

-- Flat tires -------------------------------------------------------------------------------------------------------

local function clearFlat(model: Model)
	local flat = flats[model]
	if not flat then
		return
	end
	flats[model] = nil
	if flat.healthConn then
		flat.healthConn:Disconnect()
	end
	if model.Parent then
		model:SetAttribute("FlatTires", nil)
		model:SetAttribute("FlatSpeed", nil)
		model:SetAttribute("FlatPull", nil)
	end
	if next(flats) == nil and flatConn then
		flatConn:Disconnect()
		flatConn = nil
	end
end

local function flatStep()
	local t = now()
	for model, flat in flats do
		if not model.Parent or t >= flat.untilAt then
			if model.Parent then
				local driver = model:FindFirstChildWhichIsA("VehicleSeat")
				local occupant = driver and driver.Occupant
				local character = occupant and occupant.Parent
				local player = if character then Players:GetPlayerFromCharacter(character) else nil
				if player then
					notify:FireClient(player, "Your tires hold air again.", 4)
				end
			end
			clearFlat(model)
		end
	end
end

-- Slows a car to 35 percent and pulls it sideways for 3 minutes or until repaired. Works on any vehicle, emergency
-- vehicles included. Flattening an already flat car restarts the timer.
function EquipmentService.flatten(model: Model)
	local chassis = model.PrimaryPart
	if not chassis or not CollectionService:HasTag(model, "OCVehicle") then
		return
	end
	local existing = flats[model]
	if existing then
		existing.untilAt = now() + StoreItems.FLAT_SECONDS
		return
	end
	local side = if math.random() < 0.5 then -1 else 1
	local health = model:GetAttribute("Health")
	local flat: Flat = {
		untilAt = now() + StoreItems.FLAT_SECONDS,
		side = side,
		lastHealth = if typeof(health) == "number" then health else 100,
	}
	flats[model] = flat
	model:SetAttribute("FlatTires", true)
	model:SetAttribute("FlatSpeed", StoreItems.FLAT_SPEED)
	model:SetAttribute("FlatPull", side)

	-- A repair that raises Health clears the flat. VehicleCareService / MechanicService can also call repair() directly.
	flat.healthConn = model:GetAttributeChangedSignal("Health"):Connect(function()
		local h = model:GetAttribute("Health")
		if typeof(h) == "number" then
			if h > flat.lastHealth then
				clearFlat(model)
			else
				flat.lastHealth = h
			end
		end
	end)
	if not flatConn then
		local accum = 0
		flatConn = RunService.Heartbeat:Connect(function(dt)
			accum += dt
			if accum >= 0.5 then
				accum = 0
				flatStep()
			end
		end)
	end
	local seat = model:FindFirstChildWhichIsA("VehicleSeat")
	local occupant = seat and seat.Occupant
	local character = occupant and occupant.Parent
	local driver = if character then Players:GetPlayerFromCharacter(character) else nil
	if driver then
		notify:FireClient(driver, "Your tires blew out. The car pulls to one side.", 5)
	end
end

function EquipmentService.repair(model: Model)
	clearFlat(model)
end

function EquipmentService.isFlat(model: Model): boolean
	return flats[model] ~= nil
end

-- Strip crossings ---------------------------------------------------------------------------------------------------

-- Slab test for one axis of a segment against a box centered at the origin
local function slab(origin: number, delta: number, half: number, tmin: number, tmax: number): (boolean, number, number)
	if math.abs(delta) < 1e-6 then
		return math.abs(origin) <= half, tmin, tmax
	end
	local t1, t2 = (-half - origin) / delta, (half - origin) / delta
	if t1 > t2 then
		t1, t2 = t2, t1
	end
	tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
	return tmin <= tmax, tmin, tmax
end

local function segmentHitsBox(a: Vector3, b: Vector3, half: Vector3): boolean
	local d = b - a
	local ok, tmin, tmax = slab(a.X, d.X, half.X, 0, 1)
	if not ok then
		return false
	end
	ok, tmin, tmax = slab(a.Y, d.Y, half.Y, tmin, tmax)
	if not ok then
		return false
	end
	ok = slab(a.Z, d.Z, half.Z, tmin, tmax)
	return ok
end

local function refreshVehicles()
	local t = os.clock()
	if t - vehicleCacheAt > 1 then
		vehicleCacheAt = t
		vehicleCache = {}
		for _, v in CollectionService:GetTagged("OCVehicle") do
			if v:IsA("Model") and v.PrimaryPart and v:IsDescendantOf(workspace) then
				table.insert(vehicleCache, v)
			end
		end
	end
end

local function stripCount(): number
	local n = 0
	for _, p in placed do
		if p.strip then
			n += 1
		end
	end
	return n
end

local function stripStep()
	refreshVehicles()
	local strips: { { cf: CFrame, half: Vector3 } } = {}
	for _, p in placed do
		local item = StoreItems.byId[p.itemId]
		local place = item and item.place
		if p.strip and place and p.model.PrimaryPart then
			table.insert(strips, { cf = p.model:GetPivot(), half = place.size / 2 })
		end
	end
	for _, vehicle in vehicleCache do
		local chassis = vehicle.PrimaryPart
		if not chassis then
			continue
		end
		local current = chassis.Position
		local previous = lastPos[vehicle]
		lastPos[vehicle] = current
		if not previous or (current - previous).Magnitude > TELEPORT_JUMP then
			continue
		end
		local reach = math.min(chassis.Size.X / 2, 6)
		for _, strip in strips do
			-- Quick reject: the path's midpoint is too far for this strip to matter
			local mid = (current + previous) / 2
			local radius = (current - previous).Magnitude / 2 + strip.half.X + reach + 8
			if (mid - strip.cf.Position).Magnitude > radius then
				continue
			end
			local a = strip.cf:PointToObjectSpace(previous)
			local b = strip.cf:PointToObjectSpace(current)
			local half = Vector3.new(strip.half.X + reach, 6, strip.half.Z + 1)
			if segmentHitsBox(a, b, half) then
				EquipmentService.flatten(vehicle)
				break
			end
		end
	end
end

local function updateStripLoop()
	local any = stripCount() > 0
	if any and not stripConn then
		stepAccum = 0
		stripConn = RunService.Heartbeat:Connect(function(dt)
			stepAccum += dt
			if stepAccum >= STEP then
				stepAccum = 0
				stripStep()
			end
		end)
	elseif not any and stripConn then
		stripConn:Disconnect()
		stripConn = nil
		table.clear(lastPos)
	end
end

-- Placed gear ----------------------------------------------------------------------------------------------------------

local function removePlaced(record: Placed)
	local index = table.find(placed, record)
	if index then
		table.remove(placed, index)
	end
	local mine = placedByOwner[record.owner]
	if mine then
		local i = table.find(mine, record)
		if i then
			table.remove(mine, i)
		end
	end
	record.model:Destroy()
	updateStripLoop()
end

local function removeOwned(owner: Player)
	local mine = placedByOwner[owner]
	if mine then
		for _, record in table.clone(mine) do
			removePlaced(record)
		end
	end
	placedByOwner[owner] = nil
end

local function spawnPads(): { BasePart }
	local t = os.clock()
	if t - spawnCacheAt > 30 then
		spawnCacheAt = t
		spawnCache = {}
		for _, d in workspace:GetDescendants() do
			if d:IsA("SpawnLocation") then
				table.insert(spawnCache, d)
			end
		end
	end
	return spawnCache
end

local function nearSpawn(position: Vector3, buffer: number): boolean
	for _, pad in spawnPads() do
		local delta = pad.Position - position
		-- Pad footprint counts: measure to its edge on the ground plane
		local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude - math.max(pad.Size.X, pad.Size.Z) / 2
		if flat < buffer then
			return true
		end
	end
	return false
end

local function characterList(): { Instance }
	local list: { Instance } = { folder }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	return list
end

local function holdsItem(player: Player, itemId: string): boolean
	local containers: { Instance } = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, c in containers do
		for _, child in c:GetChildren() do
			if child:GetAttribute("ItemId") == itemId then
				return true
			end
		end
	end
	return false
end

local function pickUp(player: Player, record: Placed)
	if not RateLimit.allow(player, "EquipmentPickup", 3) or not free(player) or not record.model.Parent then
		return
	end
	local item = StoreItems.byId[record.itemId]
	local root = Util.rootOf(player)
	local handle = record.model.PrimaryPart
	if not item or not root or not handle or (root.Position - handle.Position).Magnitude > 16 then
		return
	end
	-- The owner, or any officer (cleaning up a scene)
	if player ~= record.owner and not isLaw(player) then
		notify:FireClient(player, "That isn't yours.")
		return
	end
	if item.who == "law" and not isLaw(player) then
		return
	end
	removePlaced(record)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack and not (item.place and not item.place.consume and holdsItem(player, record.itemId)) then
		local tool = EquipmentService.makeTool(record.itemId)
		if tool then
			tool.Parent = backpack
		end
	end
end

local function nextMarkerNumber(owner: Player): number?
	local used: { [number]: boolean } = {}
	local mine: { Placed } = placedByOwner[owner] or {}
	for _, record in mine do
		if record.number then
			used[record.number] = true
		end
	end
	for n = 1, StoreItems.MARKER_LIMIT do
		if not used[n] then
			return n
		end
	end
	return nil
end

local function tell(player: Player, text: string)
	notify:FireClient(player, text, 3)
end

local function place(player: Player, itemId: unknown, position: unknown, yaw: unknown)
	if typeof(itemId) ~= "string" or typeof(position) ~= "Vector3" or typeof(yaw) ~= "number" then
		return
	end
	if position ~= position or yaw ~= yaw or math.abs(position.X) > 1e5 or math.abs(position.Z) > 1e5 then
		return
	end
	local item = StoreItems.byId[itemId]
	local info = item and item.place
	local tool = equippedItem(player, itemId)
	local root = Util.rootOf(player)
	local head = player.Character and player.Character:FindFirstChild("Head")
	if not item or not info or not tool or not root or not head or not head:IsA("BasePart") or not free(player) then
		return
	end
	if info.lawOnly and not isLaw(player) then
		tell(player, "Police only.")
		return
	end
	if (Vector3.new(position.X, root.Position.Y, position.Z) - root.Position).Magnitude > info.range then
		tell(player, "Too far away.")
		return
	end
	local mine = placedByOwner[player]
	if not mine then
		mine = {}
		placedByOwner[player] = mine
	end
	local number: number? = nil
	if info.numbered then
		number = nextMarkerNumber(player)
		if not number then
			tell(player, "All nine markers are down. Pick one up first.")
			return
		end
	else
		local count = 0
		for _, r in mine do
			local rItem = StoreItems.byId[r.itemId]
			if not (rItem and rItem.place and rItem.place.numbered) then
				count += 1
			end
		end
		if count >= StoreItems.PLACE_LIMIT then
			tell(player, `You can only have {StoreItems.PLACE_LIMIT} things down at once.`)
			return
		end
	end
	if #placed >= MAX_PLACED_TOTAL or (info.flatten and stripCount() >= MAX_FLAT_STRIPS) then
		tell(player, "Too much gear is down already.")
		return
	end

	-- Find the ground ourselves; the client's height is ignored
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characterList()
	local ground = workspace:Raycast(Vector3.new(position.X, root.Position.Y + 8, position.Z), Vector3.new(0, -24, 0), params)
	if not ground then
		tell(player, "No ground there.")
		return
	end
	if ground.Normal.Y < MAX_SLOPE_NORMAL_Y then
		tell(player, "Too steep.")
		return
	end
	local groundModel = ground.Instance:FindFirstAncestorOfClass("Model")
	if groundModel and CollectionService:HasTag(groundModel, "OCVehicle") then
		tell(player, "Not on a car.")
		return
	end
	if info.spawnBuffer > 0 and nearSpawn(ground.Position, info.spawnBuffer) then
		tell(player, `Not within {info.spawnBuffer} studs of a spawn.`)
		return
	end
	-- Line of sight from the head to the spot (a wall in between: no)
	local toSpot = ground.Position + Vector3.new(0, 1.5, 0) - head.Position
	local sight = workspace:Raycast(head.Position, toSpot, params)
	if sight and (sight.Position - head.Position).Magnitude < toSpot.Magnitude - 3 then
		tell(player, "You can't reach that spot.")
		return
	end

	local model = StoreItems.build(itemId, { number = number })
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.Massless = false
			if itemId == "cone" and d.Name == "Handle" then
				d.CanCollide = true
			end
		end
	end
	model:PivotTo(CFrame.new(ground.Position + Vector3.new(0, info.lift, 0)) * CFrame.Angles(0, yaw, 0))
	model.Name = item.name
	model:SetAttribute("PlacedItem", itemId)
	model.Parent = folder

	local record: Placed = { model = model, owner = player, itemId = itemId, number = number, at = os.clock(), strip = info.flatten == true }
	table.insert(placed, record)
	table.insert(mine, record)

	local handle = model.PrimaryPart
	if handle then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Pick up"
		prompt.ObjectText = item.name
		prompt.HoldDuration = 0.4
		prompt.MaxActivationDistance = 8
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.Parent = handle
		prompt.Triggered:Connect(function(who)
			pickUp(who, record)
		end)
	end

	if info.burn then
		local glow = model:FindFirstChild("Glow", true)
		local sparks = model:FindFirstChild("Sparks", true)
		local tip = model:FindFirstChild("Tip")
		if glow and glow:IsA("PointLight") then
			glow.Enabled = true
		end
		if sparks and sparks:IsA("ParticleEmitter") then
			sparks.Enabled = true
		end
		if tip and tip:IsA("BasePart") then
			tip.Material = Enum.Material.Neon
			tip.Color = Color3.fromRGB(255, 80, 60)
		end
		task.delay(info.burn, function()
			if model.Parent then
				if glow and glow:IsA("PointLight") then
					glow.Enabled = false
				end
				if sparks and sparks:IsA("ParticleEmitter") then
					sparks.Enabled = false
				end
				if tip and tip:IsA("BasePart") then
					tip.Material = Enum.Material.Slate
					tip.Color = Color3.fromRGB(40, 25, 25)
				end
			end
		end)
	end

	if info.consume then
		tool:Destroy()
	end
	updateStripLoop()
end

-- Radar and flashlight ---------------------------------------------------------------------------------------------

local function vehicleOf(instance: Instance): Model?
	local model = instance:FindFirstAncestorOfClass("Model")
	while model do
		if CollectionService:HasTag(model, "OCVehicle") then
			return model
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function showReading(tool: Tool, text: string)
	local label = tool:FindFirstChild("Reading", true)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
	tool:SetAttribute("Reading", text)
	local token = (radarToken[tool] or 0) + 1
	radarToken[tool] = token
	task.delay(5, function()
		if radarToken[tool] == token then
			if label and label:IsA("TextLabel") then
				label.Text = "---"
			end
			tool:SetAttribute("Reading", nil)
		end
	end)
end

local function radar(player: Player, direction: unknown)
	local tool = equippedItem(player, "radar")
	local head = player.Character and player.Character:FindFirstChild("Head")
	if not tool or not isLaw(player) or not free(player) or typeof(direction) ~= "Vector3" or direction.Magnitude < 0.5 or direction.Magnitude ~= direction.Magnitude then
		return
	end
	if not head or not head:IsA("BasePart") or not (RateLimit.cooldown(player, "Radar", 0.4)) then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Model, folder }
	local result = workspace:Raycast(head.Position, direction.Unit * StoreItems.RADAR_RANGE, params)
	local vehicle = if result then vehicleOf(result.Instance) else nil
	local chassis = vehicle and vehicle.PrimaryPart
	if not chassis then
		showReading(tool, "---")
		return
	end
	local v = chassis.AssemblyLinearVelocity
	local mph = Traffic.toMph(Vector3.new(v.X, 0, v.Z).Magnitude)
	showReading(tool, tostring(math.floor(mph + 0.5)))
end

local function onAction(player: Player, action: unknown, a: unknown)
	if not RateLimit.allow(player, "EquipmentAction", 8) or typeof(action) ~= "string" then
		return
	end
	if action == "toggle" then
		local tool = equippedItem(player, "flashlight")
		if tool and free(player) then
			local beam = tool:FindFirstChild("Beam", true)
			if beam and beam:IsA("SpotLight") then
				beam.Enabled = not beam.Enabled
				tool:SetAttribute("On", beam.Enabled)
			end
		end
	elseif action == "radar" then
		radar(player, a)
	end
end

function EquipmentService.start()
	folder = Instance.new("Folder")
	folder.Name = "PlacedEquipment"
	folder.Parent = workspace

	-- place needs (itemId, position, yaw): unpack it here since the remote carries up to three values
	equipmentAction.OnServerEvent:Connect(function(player: Player, action: unknown, a: unknown, b: unknown, c: unknown)
		if action == "place" then
			if not RateLimit.allow(player, "EquipmentAction", 8) then
				return
			end
			place(player, a, b, c)
		else
			onAction(player, action, a)
		end
	end)

	-- Police, fire and EMS are issued a flashlight; radar guns go to police only (taser, baton, cuffs come from other services)
	local loadouts = ServerStorage:WaitForChild("Loadouts")
	for _, config in TeamConfig.list do
		if config.id ~= "Civilian" then
			local kit = loadouts:FindFirstChild(config.id)
			if not kit and not config.isLaw then
				kit = Instance.new("Folder")
				kit.Name = config.id
				kit.Parent = loadouts
			end
			if kit then
				local ids: { string } = if config.isLaw then { "flashlight", "radar" } else { "flashlight" }
				for _, id in ids do
					local tool = if not kit:FindFirstChild(StoreItems.byId[id].name) then EquipmentService.makeTool(id) else nil
					if tool then
						tool.Parent = kit
					end
				end
			end
		end
	end

	Players.PlayerRemoving:Connect(removeOwned)
	task.spawn(function()
		while true do
			task.wait(5)
			local t = os.clock()
			for _, record in table.clone(placed) do
				if t - record.at > StoreItems.PLACED_LIFETIME then
					removePlaced(record)
				end
			end
		end
	end)
end

return EquipmentService
