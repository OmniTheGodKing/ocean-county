--!strict
-- Traffic signals (living county pass 2). Server-side controller for the signal heads MapBuilder places
-- (parts tagged "TrafficSignal", attributes IntersectionId, Axis NS/EW, Approach, Center).
--
--   Cycle per intersection (Traffic.SIGNAL_*): NS green 20s, NS yellow 4s, all red 2s, EW green 20s, EW yellow 4s,
--   all red 2s. Intersections start staggered so the whole county doesn't flip at once.
--   Lamps are lit by changing the Red/Yellow/Green child parts' Material and Color (public, no secrets here).
--   Power: if the intersection's district is in a power outage (PowerService), the controller stops and every approach
--   flashes red (all-way stop). When power returns the cycle restarts from its start offset.
--
--   SignalService.stateOf(id, axis) -> "green" | "yellow" | "red" | "flash" | nil
--   SignalService.redFor(id, axis)  -> seconds the axis has been solid red (0 if not solid red; flashing is never red here)
--   SignalService.describe()        -> { string }   (admin ":signals")

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PowerService = require(script.Parent.PowerService)
local Districts = require(ReplicatedStorage.Shared.Districts)
local Places = require(ReplicatedStorage.Shared.Places)
local Traffic = require(ReplicatedStorage.Shared.Traffic)

type Head = { part: BasePart, axis: string, lit: string }

type Intersection = {
	id: string,
	center: Vector3,
	heads: { Head },
	clock: number, -- seconds into the cycle
	offset: number,
	state: { [string]: string }, -- axis -> state
	redSince: { [string]: number },
	flashOn: boolean,
	out: boolean,
}

local SignalService = {}

local intersections: { [string]: Intersection } = {}
local announced: { [string]: boolean } = {} -- district id -> a signal outage was already put on the radio
local order: { string } = {}

local ON: { [string]: Color3 } = {
	Red = Color3.fromRGB(255, 50, 40),
	Yellow = Color3.fromRGB(255, 200, 40),
	Green = Color3.fromRGB(60, 255, 110),
}
local OFF = Color3.fromRGB(35, 35, 38)

local G, Y, R = Traffic.SIGNAL_GREEN, Traffic.SIGNAL_YELLOW, Traffic.SIGNAL_ALL_RED
local CYCLE = 2 * (G + Y + R)

local function stateAt(clock: number): (string, string)
	local t = clock % CYCLE
	if t < G then
		return "green", "red"
	elseif t < G + Y then
		return "yellow", "red"
	elseif t < G + Y + R then
		return "red", "red"
	elseif t < 2 * G + Y + R then
		return "red", "green"
	elseif t < 2 * G + 2 * Y + R then
		return "red", "yellow"
	end
	return "red", "red"
end

local function lamp(head: Head, name: string, on: boolean)
	local child = head.part:FindFirstChild(name)
	if child and child:IsA("BasePart") then
		child.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
		child.Color = if on then ON[name] else OFF
	end
end

-- state: "green" | "yellow" | "red" | "dark" (flash off phase)
local function show(head: Head, state: string)
	if head.lit == state then
		return
	end
	head.lit = state
	lamp(head, "Red", state == "red")
	lamp(head, "Yellow", state == "yellow")
	lamp(head, "Green", state == "green")
end

local function setState(inter: Intersection, axis: string, state: string, at: number)
	if inter.state[axis] == state then
		return
	end
	inter.state[axis] = state
	inter.redSince[axis] = if state == "red" then at else nil :: any
end

local function districtKey(inter: Intersection): (string, string)
	local district = Districts.districtAt(inter.center)
	return if district then district.id else "county", if district then district.name else "Ocean County"
end

-- One radio line per outage (not per intersection). RadioService is required when needed so load order can't loop.
local function announceOutage(inter: Intersection)
	local key, name = districtKey(inter)
	if announced[key] then
		return
	end
	announced[key] = true
	local ok, RadioService = pcall(function()
		return require(script.Parent.RadioService)
	end)
	if ok then
		RadioService.broadcast("Primary", `Requesting Public Works units for a traffic light outage on {Places.streetLabel(inter.center)} in {name}.`, nil)
	end
end

local function update(inter: Intersection, dt: number, at: number)
	local out = PowerService.isOutAt(inter.center)
	if out then
		-- Flashing red, controller stopped
		if not inter.out then
			inter.out = true
			announceOutage(inter)
		end
		local on = (at % Traffic.SIGNAL_FLASH_PERIOD) < Traffic.SIGNAL_FLASH_PERIOD / 2
		inter.flashOn = on
		setState(inter, "NS", "flash", at)
		setState(inter, "EW", "flash", at)
		for _, head in inter.heads do
			show(head, if on then "red" else "dark")
		end
		return
	end
	if inter.out then
		inter.out = false
		inter.clock = inter.offset -- power restored: fresh cycle
		-- The next outage in this district may be announced again once every signal there is back
		local key = districtKey(inter)
		local stillOut = false
		for _, other in intersections do
			if other.out and (districtKey(other)) == key then
				stillOut = true
				break
			end
		end
		if not stillOut then
			announced[key] = nil
		end
	end
	inter.clock += dt
	local ns, ew = stateAt(inter.clock)
	setState(inter, "NS", ns, at)
	setState(inter, "EW", ew, at)
	for _, head in inter.heads do
		show(head, inter.state[head.axis] :: string)
	end
end

function SignalService.stateOf(id: string, axis: string): string?
	local inter = intersections[id]
	return inter and inter.state[axis]
end

function SignalService.redFor(id: string, axis: string): number
	local inter = intersections[id]
	if not inter or inter.state[axis] ~= "red" then
		return 0
	end
	local since = inter.redSince[axis]
	return if since then os.clock() - since else 0
end

function SignalService.describe(): { string }
	local lines: { string } = {}
	for _, id in order do
		local inter = intersections[id]
		local detail = if inter.out then "POWER OUT, flashing red" else `cycle {math.floor(inter.clock % CYCLE)}s/{CYCLE}s`
		table.insert(lines, `{id} ({inter.center.X}, {inter.center.Z}): NS {inter.state.NS}, EW {inter.state.EW}, {detail}`)
	end
	if #lines == 0 then
		table.insert(lines, "No traffic signals in this map.")
	end
	return lines
end

function SignalService.start()
	local at = os.clock()
	for _, item in CollectionService:GetTagged("TrafficSignal") do
		local id = item:GetAttribute("IntersectionId")
		local axis = item:GetAttribute("Axis")
		local center = item:GetAttribute("Center")
		if not item:IsA("BasePart") or typeof(id) ~= "string" or typeof(axis) ~= "string" or typeof(center) ~= "Vector3" then
			continue
		end
		local inter = intersections[id]
		if not inter then
			local offset = (#order * 9) % CYCLE
			inter = {
				id = id,
				center = center,
				heads = {},
				clock = offset,
				offset = offset,
				state = {},
				redSince = {},
				flashOn = false,
				out = false,
			}
			intersections[id] = inter
			table.insert(order, id)
		end
		table.insert(inter.heads, { part = item, axis = axis, lit = "" })
	end
	for _, id in order do
		local inter = intersections[id]
		local ns, ew = stateAt(inter.clock)
		setState(inter, "NS", ns, at - 60) -- already red before the server started looking
		setState(inter, "EW", ew, at - 60)
		for _, head in inter.heads do
			show(head, inter.state[head.axis] :: string)
		end
	end

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(Traffic.SIGNAL_TICK)
			local t = os.clock()
			local dt = t - last
			last = t
			for _, id in order do
				local inter = intersections[id]
				local ok, err = pcall(function()
					update(inter, dt, t)
				end)
				if not ok then
					warn(`[SignalService] update failed: {err}`)
				end
			end
		end
	end)
end

return SignalService
