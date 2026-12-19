--!strict
-- Wind: trees near the camera sway, harder in rain, and rustle a little extra when a fast vehicle passes close.
-- Client only. Parts tagged "WindSway" (MapBuilder tags each tree's leaf part) move a few tenths of a stud;
-- parts tagged "WindFlag" turn a few degrees about their pole. Trunks and collisions are never touched.
-- Only the nearest MAX_ACTIVE within RADIUS studs move, the list is rebuilt about once a second from the tagged
-- set (no workspace scan), parts that leave the list snap back to rest, and nothing runs per frame when no
-- tagged part is near or effects are off. Moves go through workspace:BulkMoveTo.
-- Nothing here reads or shows any player, suspect or incident state: vehicles are treated alike.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))
local UI = require(script.Parent:WaitForChild("UI"))

local TREE_TAG = "WindSway"
local FLAG_TAG = "WindFlag"
local VEHICLE_TAG = "OCVehicle"

local MAX_ACTIVE = 80 -- parts: 40 downtown trees (2 leaf balls each); half that on reduced settings and phones
local MAX_ACTIVE_REDUCED = 40
local RADIUS = 150 -- studs from the camera (100 reduced)
local RADIUS_REDUCED = 100
local REBUILD_GAP = 1 -- seconds between nearest-list rebuilds
local STEP_GAP = 1 / 30 -- seconds between moves (1/20 reduced)
local STEP_GAP_REDUCED = 1 / 20

local SWAY_BASE = 0.12 -- studs of leaf travel in calm air
local SWAY_PER_WIND = 0.35 -- extra studs at wind 1 (heavy rain)
local GUST_EXTRA = 0.45 -- extra studs while a passing vehicle's gust is at full strength
local GUST_TIME = 1.3 -- seconds for a gust to die away
local GUST_RADIUS = 20 -- studs from a vehicle to a tree
local GUST_SPEED = 35 -- studs/s a vehicle needs to cause a gust
local GUST_CHECK_GAP = 0.2
local FLAG_YAW = 0.18 -- radians at wind 1

local WIND_BY_WEATHER: { [string]: number } = {
	clear = 0.15,
	cloudy = 0.3,
	fog = 0.1,
	snow = 0.35,
	light_rain = 0.55,
	heavy_rain = 1,
}

type Record = {
	part: BasePart,
	rest: CFrame,
	phase: number,
	flag: boolean,
	hinge: CFrame, -- flags turn about this point (attribute WindHinge, in the part's own space)
	unhinge: CFrame,
	gust: number,
	stamp: number,
}

local records: { Record } = {} -- every tagged part currently streamed in
local recordOf: { [Instance]: Record } = InstanceMap() :: any
local active: { Record } = {} -- the nearest, being moved
local activeCount = 0

-- Preallocated for BulkMoveTo: no tables are made per frame or per rebuild
local movePartList: { BasePart } = {}
local moveCFrameList: { CFrame } = {}
local moveLast = 0
local restoreParts: { BasePart } = {}
local restoreCFrames: { CFrame } = {}
local restoreLast = 0
local candidates: { Record } = {}
local candidateDist: { number } = {}

local vehicles: { Model } = {}
local connections: { RBXScriptConnection } = {}
local stepConnection: RBXScriptConnection? = nil

local tier = 2
local windNow = 0.15
local windTarget = 0.15
local stamp = 0

-- Moves -----------------------------------------------------------------------------

local function bulkMove(parts: { BasePart }, cframes: { CFrame }, count: number, last: number): number
	for i = count + 1, last do
		parts[i] = nil :: any
		cframes[i] = nil :: any
	end
	if count > 0 then
		workspace:BulkMoveTo(parts :: any, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	return count
end

local function restoreRecord(rec: Record)
	if rec.part.Parent then
		restoreLast += 1
		restoreParts[restoreLast] = rec.part
		restoreCFrames[restoreLast] = rec.rest
	end
end

local function flushRestores()
	if restoreLast > 0 then
		bulkMove(restoreParts, restoreCFrames, restoreLast, restoreLast)
		for i = 1, restoreLast do
			restoreParts[i] = nil :: any
			restoreCFrames[i] = nil :: any
		end
		restoreLast = 0
	end
end

local function stepFrame(dt: number, now: number)
	local n = activeCount
	local calm = SWAY_BASE + SWAY_PER_WIND * windNow
	for i = 1, n do
		local rec = active[i]
		local g = rec.gust
		if g > 0 then
			g = math.max(0, g - dt / GUST_TIME)
			rec.gust = g
		end
		local t = now + rec.phase
		local base = rec.rest
		if rec.flag then
			local yaw = (math.sin(t * 2.1) + 0.4 * math.sin(t * 5.3)) * FLAG_YAW * (0.3 + windNow) * (1 + g)
			moveCFrameList[i] = base * rec.hinge * CFrame.Angles(0, yaw, 0) * rec.unhinge
		else
			local a = calm + GUST_EXTRA * g * g
			local x = (math.sin(t * 1.1) + 0.35 * math.sin(t * 2.7 + 1.3)) * a
			local z = math.sin(t * 0.8 + 0.7) * a * 0.6
			moveCFrameList[i] = base + Vector3.new(x, 0, z)
		end
		movePartList[i] = rec.part
	end
	moveLast = bulkMove(movePartList, moveCFrameList, n, moveLast)
end

-- Vehicle gust: the sway list is checked against fast vehicles a few times a second
local function gustCheck()
	for v = 1, #vehicles do
		local model = vehicles[v]
		local root = model.PrimaryPart
		if not root then
			continue
		end
		local velocity = root.AssemblyLinearVelocity
		if velocity.X * velocity.X + velocity.Z * velocity.Z < GUST_SPEED * GUST_SPEED then
			continue
		end
		local p = root.Position
		for i = 1, activeCount do
			local rec = active[i]
			local d = rec.rest.Position - p
			if d.X * d.X + d.Z * d.Z < GUST_RADIUS * GUST_RADIUS and math.abs(d.Y) < 40 then
				rec.gust = 1
			end
		end
	end
end

local function startStepping()
	if stepConnection then
		return
	end
	local accumulated = 0
	local sinceGust = 0
	stepConnection = RunService.Heartbeat:Connect(function(dt: number)
		accumulated += dt
		sinceGust += dt
		if sinceGust >= GUST_CHECK_GAP then
			sinceGust = 0
			gustCheck()
		end
		if accumulated >= (if tier == 1 then STEP_GAP_REDUCED else STEP_GAP) then
			local step = accumulated
			accumulated = 0
			windNow += (windTarget - windNow) * math.min(1, step * 0.4)
			stepFrame(step, os.clock())
		end
	end)
end

local function stopStepping()
	if stepConnection then
		stepConnection:Disconnect()
		stepConnection = nil
	end
end

-- Nearest list ---------------------------------------------------------------------

local function rebuild()
	local camera = workspace.CurrentCamera
	local previousTier = tier
	tier = UI.effectsTier()
	local limit = 0
	if tier > 0 and camera and #records > 0 then
		limit = if tier == 1 then MAX_ACTIVE_REDUCED else MAX_ACTIVE
	end
	if previousTier ~= tier then
		windNow = windTarget
	end

	local kind = workspace:GetAttribute("Weather")
	windTarget = (if typeof(kind) == "string" then WIND_BY_WEATHER[kind] else nil) or 0.15

	-- Pick the nearest `limit` records within range, kept sorted by distance in a fixed-size list
	local found = 0
	if limit > 0 and camera then
		local from = camera.CFrame.Position
		local radius = if tier == 1 then RADIUS_REDUCED else RADIUS
		local radiusSq = radius * radius
		for i = 1, #records do
			local rec = records[i]
			local d = rec.rest.Position - from
			local distSq = d.X * d.X + d.Y * d.Y + d.Z * d.Z
			if distSq <= radiusSq and (found < limit or distSq < candidateDist[found]) then
				local slot = if found < limit then found + 1 else found
				while slot > 1 and distSq < candidateDist[slot - 1] do
					candidateDist[slot] = candidateDist[slot - 1]
					candidates[slot] = candidates[slot - 1]
					slot -= 1
				end
				candidateDist[slot] = distSq
				candidates[slot] = rec
				if found < limit then
					found += 1
				end
			end
		end
	end

	-- Whatever left the list goes back to rest
	stamp += 1
	for i = 1, found do
		candidates[i].stamp = stamp
	end
	for i = 1, activeCount do
		local rec = active[i]
		if rec.stamp ~= stamp then
			restoreRecord(rec)
			rec.gust = 0
		end
	end
	flushRestores()

	for i = 1, found do
		active[i] = candidates[i]
	end
	for i = found + 1, activeCount do
		active[i] = nil :: any
	end
	activeCount = found

	if found > 0 then
		startStepping()
	else
		stopStepping()
		moveLast = bulkMove(movePartList, moveCFrameList, 0, moveLast)
	end
end

-- Tagged parts (streaming in and out) ----------------------------------------------------

local function register(instance: Instance)
	if not instance:IsA("BasePart") or recordOf[instance] then
		return
	end
	local at = instance:GetAttribute("WindHinge")
	local hinge = CFrame.new(if typeof(at) == "Vector3" then at else Vector3.zero)
	local rec: Record = {
		part = instance,
		rest = instance.CFrame,
		phase = (instance.Position.X * 0.37 + instance.Position.Z * 0.61) % (math.pi * 2),
		flag = CollectionService:HasTag(instance, FLAG_TAG),
		hinge = hinge,
		unhinge = hinge:Inverse(),
		gust = 0,
		stamp = 0,
	}
	recordOf[instance] = rec
	table.insert(records, rec)
end

local function unregister(instance: Instance)
	local rec = recordOf[instance]
	if not rec then
		return
	end
	recordOf[instance] = nil :: any
	local at = table.find(records, rec)
	if at then
		table.remove(records, at)
	end
	local activeAt = table.find(active, rec)
	if activeAt and activeAt <= activeCount then
		restoreRecord(rec) -- only moves it if it is still in the world (tag removed, not streamed out)
		flushRestores()
		table.remove(active, activeAt)
		activeCount -= 1
		if activeCount == 0 then
			stopStepping()
		end
	end
end

for _, tagName in { TREE_TAG, FLAG_TAG } do
	table.insert(connections, CollectionService:GetInstanceAddedSignal(tagName):Connect(register))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(tagName):Connect(unregister))
	for _, instance in CollectionService:GetTagged(tagName) do
		register(instance)
	end
end

local function addVehicle(instance: Instance)
	if instance:IsA("Model") and not table.find(vehicles, instance) then
		table.insert(vehicles, instance)
	end
end
local function removeVehicle(instance: Instance)
	local at = table.find(vehicles, instance :: any)
	if at then
		table.remove(vehicles, at)
	end
end
table.insert(connections, CollectionService:GetInstanceAddedSignal(VEHICLE_TAG):Connect(addVehicle))
table.insert(connections, CollectionService:GetInstanceRemovedSignal(VEHICLE_TAG):Connect(removeVehicle))
for _, instance in CollectionService:GetTagged(VEHICLE_TAG) do
	addVehicle(instance)
end

-- Cleanup ------------------------------------------------------------------------------

local running = true
script.Destroying:Once(function()
	running = false
	stopStepping()
	for _, c in connections do
		c:Disconnect()
	end
	table.clear(connections)
	for i = 1, activeCount do
		restoreRecord(active[i])
	end
	flushRestores()
end)

while running do
	rebuild()
	task.wait(REBUILD_GAP)
end
