--!strict
-- Round minimap, bottom left. North is up. Roblox can't clip turned frames to a circle, so the circle is done with math:
-- each frame, the streets and buildings near you are trimmed to the edge before they're placed. Frames are made once and reused.
--
-- Shows: you (arrow), the call you're attached to (marker, clamped to the edge when it is off the map circle), and
-- your own agency's units (positions come from MDTQuery "units": rounded unless the unit is on a call).
-- Never shows suspects: nothing here is told about anyone but responders and your own call.
-- Only on the downtown map (MapData doesn't describe the old one).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapConfig = require(Shared:WaitForChild("MapConfig"))
local MapData = require(Shared:WaitForChild("MapData"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local UI = require(script.Parent:WaitForChild("UI"))

if MapConfig.ACTIVE ~= "downtown" then
	return
end

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local dispatchUpdate = remotes:WaitForChild("DispatchUpdate") :: RemoteEvent
local mdtQuery = remotes:WaitForChild("MDTQuery") :: RemoteFunction

local player = Players.LocalPlayer

local VIEW_RADIUS = 260 -- studs from the center to the edge of the circle
local UNIT_POLL = 3 -- seconds between unit lists

local bounds = MapData.bounds
local gui = UI.screen("Minimap", 8)
gui.IgnoreGuiInset = false

local ground = Color3.fromRGB(70, 96, 58)
local ROAD = Color3.fromRGB(96, 100, 108)
local WATER = Color3.fromRGB(52, 96, 150)
local BUILDING = Color3.fromRGB(150, 140, 126)

local clip = Instance.new("Frame")
clip.Name = "Minimap"
clip.AnchorPoint = Vector2.new(0, 1)
clip.BackgroundColor3 = ground
clip.BorderSizePixel = 0
clip.Parent = gui
local circle = Instance.new("UICorner")
circle.CornerRadius = UDim.new(0.5, 0)
circle.Parent = clip
local ring = Instance.new("UIStroke")
ring.Color = UI.TEXT
ring.Transparency = 0.4
ring.Thickness = 2
ring.Parent = clip

local size = 160 -- pixels across, set by layout()
local scale = size / 2 / VIEW_RADIUS -- pixels per stud

local function frame(parent: Instance, color: Color3, order: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.ZIndex = order
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Parent = parent
	return f
end

-- Streets, buildings and the river in world studs, each with the one frame that draws it
type Street = { ax: number, az: number, dx: number, dz: number, length: number, w: number, frame: Frame }
type Block = { x0: number, x1: number, z0: number, z1: number, frame: Frame }
local streets: { Street } = {}
local blocks: { Block } = {}

local function addBlock(x0: number, x1: number, z0: number, z1: number, color: Color3, order: number)
	table.insert(blocks, { x0 = x0, x1 = x1, z0 = z0, z1 = z1, frame = frame(clip, color, order) })
end
-- The river in thin strips, so its ends follow the circle
for z = MapData.river.z0, MapData.river.z1 - 1, 12 do
	addBlock(bounds.minX, bounds.maxX, z, math.min(z + 12, MapData.river.z1), WATER, 1)
end
for _, street in MapData.streets do
	local pts = street.pts
	for i = 1, #pts / 2 - 1 do
		local ax, az, bx, bz = pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
		local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
		if length > 0.1 then
			local f = frame(clip, ROAD, 2)
			f.Rotation = math.deg(math.atan2(bz - az, bx - ax))
			table.insert(streets, { ax = ax, az = az, dx = (bx - ax) / length, dz = (bz - az) / length, length = length, w = street.w, frame = f })
		end
	end
end
for _, b in MapData.buildings do
	if b.floors > 0 then
		addBlock(b.x - b.w / 2, b.x + b.w / 2, b.z - b.d / 2, b.z + b.d / 2, BUILDING, 3)
	end
end

-- Places everything for a player at px, pz
local function drawMap(px: number, pz: number)
	local half = size / 2
	for _, s in streets do
		-- Along the street: how far its closest point to you is, and how much of it is inside the circle there
		local along = (px - s.ax) * s.dx + (pz - s.az) * s.dz
		local off = math.abs((px - s.ax) * -s.dz + (pz - s.az) * s.dx) + s.w / 2
		local reach = VIEW_RADIUS * VIEW_RADIUS - off * off
		local from, to = 0, 0
		if reach > 0 then
			local r = math.sqrt(reach)
			from, to = math.max(0, along - r), math.min(s.length, along + r)
		end
		local f = s.frame
		f.Visible = to > from
		if to > from then
			local mid = (from + to) / 2
			f.Position = UDim2.fromOffset(half + (s.ax + s.dx * mid - px) * scale, half + (s.az + s.dz * mid - pz) * scale)
			f.Size = UDim2.fromOffset((to - from) * scale + 1, math.max(s.w * scale, 2))
		end
	end
	for _, b in blocks do
		local x0, x1, z0, z1 = b.x0 - px, b.x1 - px, b.z0 - pz, b.z1 - pz
		-- Trim each way to the circle's width at the block's far edge (or near edge, when that would hide all of it)
		local farZ = math.min(math.max(math.abs(z0), math.abs(z1)), VIEW_RADIUS * 0.98)
		local wide = math.sqrt(VIEW_RADIUS * VIEW_RADIUS - farZ * farZ)
		x0, x1 = math.max(x0, -wide), math.min(x1, wide)
		z0, z1 = math.max(z0, -farZ), math.min(z1, farZ)
		local f = b.frame
		f.Visible = x1 > x0 and z1 > z0
		if f.Visible then
			f.Position = UDim2.fromOffset(half + (x0 + x1) / 2 * scale, half + (z0 + z1) / 2 * scale)
			f.Size = UDim2.fromOffset((x1 - x0) * scale, (z1 - z0) * scale)
		end
	end
end

-- Markers (children of the clip, positioned each frame relative to the center)
local selfArrow = Instance.new("TextLabel")
selfArrow.Name = "You"
selfArrow.AnchorPoint = Vector2.new(0.5, 0.5)
selfArrow.Position = UDim2.fromScale(0.5, 0.5)
selfArrow.Size = UDim2.fromOffset(20, 20)
selfArrow.BackgroundTransparency = 1
selfArrow.Text = "▲"
selfArrow.TextColor3 = Color3.fromRGB(255, 255, 255)
selfArrow.TextStrokeTransparency = 0.2
selfArrow.TextSize = 18
selfArrow.Font = Enum.Font.GothamBold
selfArrow.ZIndex = 20
selfArrow.Parent = clip

local callMarker = Instance.new("TextLabel")
callMarker.Name = "Call"
callMarker.AnchorPoint = Vector2.new(0.5, 0.5)
callMarker.Size = UDim2.fromOffset(18, 18)
callMarker.BackgroundColor3 = UI.BAD
callMarker.Text = "!"
callMarker.TextColor3 = UI.TEXT
callMarker.Font = Enum.Font.GothamBold
callMarker.TextSize = 14
callMarker.ZIndex = 15
callMarker.Visible = false
callMarker.Parent = clip
UI.corner(callMarker, 9)

local dotPool: { Frame } = {}
local function dot(i: number): Frame
	local existing: Frame? = dotPool[i]
	if existing then
		return existing
	end
	local d = frame(clip, UI.ACCENT, 10)
	d.Size = UDim2.fromOffset(8, 8)
	UI.corner(d, 4)
	dotPool[i] = d
	return d
end

-- State from the server
local callPosition: Vector3? = nil
local unitList: { { position: Vector3?, agency: string, userId: number } } = {}

dispatchUpdate.OnClientEvent:Connect(function(list: unknown)
	callPosition = nil
	if typeof(list) ~= "table" then
		return
	end
	for _, c in list :: { any } do
		if typeof(c) == "table" and c.attached == true and typeof(c.position) == "Vector3" then
			callPosition = c.position
		end
	end
end)

local function myAgency(): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return if config and id ~= "Civilian" then config.shortName else nil
end

task.spawn(function()
	while true do
		if myAgency() ~= nil then
			local ok, reply = pcall(function()
				return mdtQuery:InvokeServer("units")
			end)
			if ok and typeof(reply) == "table" and typeof((reply :: any).units) == "table" then
				unitList = (reply :: any).units
			else
				unitList = {}
			end
		else
			unitList = {}
		end
		task.wait(UNIT_POLL)
	end
end)

-- Layout: bottom left with the status plate to its right. On phones it is smaller and sits top left, clear of the
-- thumbstick (the plate sits beside it; see HUD.client).
local function layout()
	local compact = UI.isCompact()
	local newSize = UI.mapSize()
	clip.Size = UDim2.fromOffset(newSize, newSize)
	clip.AnchorPoint = if compact then Vector2.new(0, 0) else Vector2.new(0, 1)
	clip.Position = if compact then UDim2.fromOffset(8, 8) else UDim2.new(0, 16, 1, -16)
	size = newSize
	scale = size / 2 / VIEW_RADIUS
end
UI.onCompactChanged(layout)
layout()

local EDGE = 10
local drawnAt = Vector3.new(1e6, 0, 0)
local drawnSize = 0

RunService.RenderStepped:Connect(function()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		clip.Visible = false
		return
	end
	clip.Visible = true
	local pos = root.Position
	local half = size / 2
	if (pos - drawnAt).Magnitude > 0.5 or drawnSize ~= size then
		drawnAt, drawnSize = pos, size
		drawMap(pos.X, pos.Z)
	end
	local look = root.CFrame.LookVector
	selfArrow.Rotation = math.deg(math.atan2(look.X, -look.Z))

	local target = callPosition
	if target then
		local dx, dz = (target.X - pos.X) * scale, (target.Z - pos.Z) * scale
		local mag = math.sqrt(dx * dx + dz * dz)
		local limit = half - EDGE
		if mag > limit then
			dx, dz = dx / mag * limit, dz / mag * limit
		end
		callMarker.Position = UDim2.fromOffset(half + dx, half + dz)
		callMarker.Visible = true
	else
		callMarker.Visible = false
	end

	local used = 0
	local agency = myAgency()
	if agency then
		for _, u in unitList do
			if u.userId ~= player.UserId and u.agency == agency and u.position then
				local dx, dz = (u.position.X - pos.X) * scale, (u.position.Z - pos.Z) * scale
				if dx * dx + dz * dz < (half - 4) ^ 2 then
					used += 1
					local d = dot(used)
					d.Position = UDim2.fromOffset(half + dx, half + dz)
					d.Visible = true
				end
			end
		end
	end
	for i = used + 1, #dotPool do
		dotPool[i].Visible = false
	end
end)
