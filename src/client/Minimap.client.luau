--!strict
-- Round minimap, bottom left. North is up. Drawn once from MapData into one container with Frames; every frame we only
-- move that container (and a handful of markers), never rebuild it.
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

-- A CanvasGroup, because a plain frame with round corners still shows its children outside the circle
local clip = Instance.new("CanvasGroup")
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

local container = Instance.new("Frame")
container.Name = "Map"
container.BackgroundTransparency = 1
container.Parent = clip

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

-- Static layer: river, streets, buildings. Built once per size (the size only changes with the layout mode).
local function drawStatic()
	for _, child in container:GetChildren() do
		child:Destroy()
	end
	container.Size = UDim2.fromOffset((bounds.maxX - bounds.minX) * scale, (bounds.maxZ - bounds.minZ) * scale)
	local function px(x: number, z: number): Vector2
		return Vector2.new((x - bounds.minX) * scale, (z - bounds.minZ) * scale)
	end
	local river = frame(container, WATER, 1)
	local mid = px(0, (MapData.river.z0 + MapData.river.z1) / 2)
	river.Position = UDim2.fromOffset(mid.X, mid.Y)
	river.Size = UDim2.fromOffset((bounds.maxX - bounds.minX) * scale, (MapData.river.z1 - MapData.river.z0) * scale)
	for _, street in MapData.streets do
		local pts = street.pts
		for i = 1, #pts / 2 - 1 do
			local ax, az, bx, bz = pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
			local center = px((ax + bx) / 2, (az + bz) / 2)
			local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			local seg = frame(container, ROAD, 2)
			seg.Position = UDim2.fromOffset(center.X, center.Y)
			seg.Size = UDim2.fromOffset(length * scale + 1, math.max(street.w * scale, 2))
			seg.Rotation = math.deg(math.atan2(bz - az, bx - ax))
		end
	end
	for _, b in MapData.buildings do
		if b.floors > 0 then
			local center = px(b.x, b.z)
			local f = frame(container, BUILDING, 3)
			f.Position = UDim2.fromOffset(center.X, center.Y)
			f.Size = UDim2.fromOffset(math.max(b.w * scale, 2), math.max(b.d * scale, 2))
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

-- Layout: bottom left. On phones smaller, and high enough to stay clear of the thumbstick.
local function layout()
	local compact = UI.isCompact()
	local newSize = if compact then 96 else 168
	clip.Size = UDim2.fromOffset(newSize, newSize)
	clip.Position = if compact then UDim2.new(0, 10, 1, -250) else UDim2.new(0, 14, 1, -66) -- above the button bar
	if newSize ~= size or #container:GetChildren() == 0 then
		size = newSize
		scale = size / 2 / VIEW_RADIUS
		drawStatic()
	end
end
UI.onCompactChanged(layout)
layout()

local EDGE = 10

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
	container.Position = UDim2.fromOffset(half - (pos.X - bounds.minX) * scale, half - (pos.Z - bounds.minZ) * scale)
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
