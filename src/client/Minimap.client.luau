--!strict
-- The rounded-square minimap at the top of the HUD cluster (docs/UI_SPEC.md "Visual pass v2", point 2).
--
-- The map is a ViewportFrame, built ONCE: the river, every street at its real width (MapData.streets) and every building
-- footprint tinted by kind (MapData.buildings) are flat anchored Parts in a Model inside it. A camera far above looks
-- straight down with a narrow field of view (everything is flat, so it reads as orthographic). Each frame we only move that
-- camera: north is up on foot, and while driving the camera turns so your heading is up. A ViewportFrame clips to its own
-- rectangle, so nothing can spill (the earlier canvas of rotated Frames could).
--
-- Over the viewport, in a clipped overlay, are plain 2D (never rotated) objects placed by projecting world points with the
-- same math the camera uses: street name labels (a pool of 5 handed to the nearest roads 4 times a second), place icons
-- (police, fire, jobs, plus the hospital and dealer when the world has them), your agency's unit dots (MDTQuery "units",
-- rounded unless the unit is on a call), you (arrow), and one waypoint pin that clamps to the edge with an arrow when it is
-- off the map. Never shows suspects: nothing here is told about anyone but responders and your own call.
-- Only on the downtown map (MapData doesn't describe the old one).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapConfig = require(Shared:WaitForChild("MapConfig"))
local MapData = require(Shared:WaitForChild("MapData"))
local Places = require(Shared:WaitForChild("Places"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local Objective = require(script.Parent:WaitForChild("Objective"))
local UI = require(script.Parent:WaitForChild("UI"))

if MapConfig.ACTIVE ~= "downtown" then
	return
end

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local mdtQuery = remotes:WaitForChild("MDTQuery") :: RemoteFunction

local player = Players.LocalPlayer

local VIEW_FOOT = 420 -- studs from the center to the edge of the map, walking
local VIEW_DRIVE = 330 -- and driving (the map also turns)
local UNIT_POLL = 3 -- seconds between unit lists
local LABEL_POOL = 5
local LABEL_EVERY = 260 -- studs between street label spots
local EDGE_PIN = 12 -- how far inside the edge the off-map pin sits
local FOV = 30 -- the top-down camera's field of view
local REF_Y = 7 -- the road layer: the plane the overlay math is exact for

local bounds = MapData.bounds
local worldW = bounds.maxX - bounds.minX

local GROUND = Color3.fromRGB(24, 33, 41)
local WATER = Color3.fromRGB(34, 74, 116)
local ROAD_BY_WIDTH = { Color3.fromRGB(78, 88, 106), Color3.fromRGB(96, 107, 128), Color3.fromRGB(116, 127, 148) } -- 32, 44, 60 and up
local KIND_COLOR: { [string]: Color3 } = {
	law = Color3.fromRGB(52, 98, 150),
	svc = Color3.fromRGB(62, 70, 84),
	shop = Color3.fromRGB(122, 104, 80),
	gov = Color3.fromRGB(106, 96, 136),
	home = Color3.fromRGB(116, 92, 88),
	park = Color3.fromRGB(38, 82, 56),
}
local PAVED = Color3.fromRGB(52, 60, 72)

-- Frames ---------------------------------------------------------------------------------------

local cluster = UI.slot("cluster")

local viewport = Instance.new("ViewportFrame")
viewport.Name = "Minimap"
viewport.BackgroundColor3 = GROUND
viewport.BorderSizePixel = 0
viewport.Ambient = Color3.new(1, 1, 1) -- flat colors: no shading
viewport.LightColor = Color3.new(0, 0, 0)
viewport.Parent = cluster
local corners = Instance.new("UICorner")
corners.CornerRadius = UDim.new(0, 10)
corners.Parent = viewport

local camera = Instance.new("Camera")
camera.FieldOfView = FOV
camera.Parent = viewport
viewport.CurrentCamera = camera

local world = Instance.new("Model")
world.Name = "MapWorld"
world.Parent = viewport

-- 2D things over the map. Nothing in here is rotated except the small You arrow and the edge pin, and the overlay
-- clips to its rectangle.
local overlay = Instance.new("Frame")
overlay.Name = "MapOverlay"
overlay.BackgroundTransparency = 1
overlay.ClipsDescendants = true
overlay.ZIndex = 3
overlay.Parent = cluster

-- The thin border, on top
local border = Instance.new("Frame")
border.Name = "Ring"
border.BackgroundTransparency = 1
border.ZIndex = 4
border.Parent = cluster
local borderCorners = Instance.new("UICorner")
borderCorners.CornerRadius = UDim.new(0, 10)
borderCorners.Parent = border
local borderStroke = Instance.new("UIStroke")
borderStroke.Color = Color3.fromRGB(168, 186, 214)
borderStroke.Transparency = 0.45
borderStroke.Thickness = 2
borderStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
borderStroke.Parent = border

local mapSize = 160 -- pixels across, set by layout()
local viewRadius = VIEW_FOOT
local scale = 0.2 -- pixels per stud

-- Static map: flat Parts in layers, each 1 stud thick and 3 apart so nothing z-fights from far above ----

local function flat(color: Color3, top: number, size: Vector3, position: Vector3, lookAt: Vector3?, cylinder: boolean?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = color
	local at = Vector3.new(position.X, top - 0.5, position.Z)
	if cylinder then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(1, size.Z, size.Z)
		p.CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2)
	else
		p.Size = size
		p.CFrame = if lookAt then CFrame.lookAt(at, Vector3.new(lookAt.X, at.Y, lookAt.Z)) else CFrame.new(at)
	end
	p.Parent = world
	return p
end

local function roadColor(width: number): Color3
	return if width >= 56 then ROAD_BY_WIDTH[3] elseif width >= 40 then ROAD_BY_WIDTH[2] else ROAD_BY_WIDTH[1]
end

local LAYER_WATER, LAYER_LAND, LAYER_ROAD, LAYER_BUILDING = 1, 4, REF_Y, 10

-- River, parks and lots under the roads; buildings on top
flat(WATER, LAYER_WATER, Vector3.new(worldW, 1, MapData.river.z1 - MapData.river.z0), Vector3.new((bounds.minX + bounds.maxX) / 2, 0, (MapData.river.z0 + MapData.river.z1) / 2))
for _, b in MapData.buildings do
	if b.floors == 0 then
		flat(if b.kind == "park" then KIND_COLOR.park else PAVED, LAYER_LAND, Vector3.new(b.w, 1, b.d), Vector3.new(b.x, 0, b.z))
	end
end

-- Label spots along each street
type Spot = { x: number, z: number }
type StreetSpots = { name: string, spots: { Spot } }
local streetSpots: { StreetSpots } = {}

for _, street in MapData.streets do
	local color = roadColor(street.w)
	local pts = street.pts
	local spots: { Spot } = {}
	local carried = LABEL_EVERY / 2
	for i = 1, #pts / 2 - 1 do
		local ax, az, bx, bz = pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
		local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
		if length > 0.1 then
			local mid = Vector3.new((ax + bx) / 2, 0, (az + bz) / 2)
			flat(color, LAYER_ROAD, Vector3.new(street.w, 1, length), mid, Vector3.new(bx, 0, bz))
			-- A round cap at each joint so bends and ends are smooth
			flat(color, LAYER_ROAD, Vector3.new(1, 1, street.w), Vector3.new(ax, 0, az), nil, true)
			local at = carried
			while at < length do
				local k = at / length
				table.insert(spots, { x = ax + (bx - ax) * k, z = az + (bz - az) * k })
				at += LABEL_EVERY
			end
			carried = at - length
		end
	end
	flat(color, LAYER_ROAD, Vector3.new(1, 1, street.w), Vector3.new(pts[#pts - 1], 0, pts[#pts]), nil, true)
	table.insert(streetSpots, { name = street.name, spots = spots })
end

for _, b in MapData.buildings do
	if b.floors > 0 then
		flat(KIND_COLOR[b.kind] or KIND_COLOR.svc, LAYER_BUILDING, Vector3.new(b.w - 4, 1, b.d - 4), Vector3.new(b.x, 0, b.z))
	end
end

-- Place icons (a lit disc with a glyph). Hospital and dealer are looked up in the world (they are not in MapData).
type Poi = { frame: Frame, x: number, z: number }
local pois: { Poi } = {}
local poiNames: { [string]: boolean } = {}
local poiPx = 24

local function addPoi(name: string, glyph: string, color: Color3, x: number, z: number)
	if poiNames[name] then
		return
	end
	poiNames[name] = true
	local disc = Instance.new("Frame")
	disc.Name = `Poi_{name}`
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Size = UDim2.fromOffset(poiPx, poiPx)
	disc.BackgroundColor3 = Color3.fromRGB(230, 236, 246)
	disc.BorderSizePixel = 0
	disc.ZIndex = 8
	disc.Visible = false
	disc.Parent = overlay
	UI.corner(disc, 100)
	local inner = Instance.new("TextLabel")
	inner.Name = "Glyph"
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	inner.Size = UDim2.fromScale(0.8, 0.8)
	inner.BackgroundColor3 = color
	inner.BorderSizePixel = 0
	inner.Text = glyph
	inner.TextColor3 = Color3.fromRGB(255, 255, 255)
	inner.Font = UI.FONT_BOLD
	inner.TextSize = UI.SIZE.body
	inner.ZIndex = 9
	inner.Parent = disc
	UI.corner(inner, 100)
	table.insert(pois, { frame = disc, x = x, z = z })
end

for _, b in MapData.buildings do
	if b.kind == "law" or string.find(b.name, "Job Center", 1, true) then
		local glyph, color = "P", Color3.fromRGB(46, 110, 190)
		if string.find(b.name, "Fire", 1, true) then
			glyph, color = "F", Color3.fromRGB(200, 120, 30)
		elseif string.find(b.name, "Job Center", 1, true) then
			glyph, color = "J", Color3.fromRGB(110, 120, 140)
		end
		addPoi(b.name, glyph, color, b.x, b.z)
	end
end

local function locate(name: string): Vector3?
	local ok, found = pcall(function()
		return workspace:FindFirstChild(name, true)
	end)
	if ok and found then
		if found:IsA("Model") then
			return found:GetPivot().Position
		elseif found:IsA("BasePart") then
			return found.Position
		end
	end
	return nil
end

-- The hospital and the dealer live in the built world, not in MapData: look for them a few times after joining
task.spawn(function()
	for _, delaySeconds in { 2, 6, 15, 40 } do
		task.wait(delaySeconds)
		if not poiNames.Hospital then
			local at = locate("Ocean County Medical Center")
			if not at then
				for _, tagged in CollectionService:GetTagged("Hospital") do
					if tagged:IsA("BasePart") then
						at = tagged.Position
						break
					end
				end
			end
			if at then
				addPoi("Hospital", "+", Color3.fromRGB(34, 140, 90), at.X, at.Z)
			end
		end
		if not poiNames.Dealer then
			local at = locate("Greenville Motors")
			if at then
				addPoi("Dealer", "V", Color3.fromRGB(176, 142, 70), at.X, at.Z)
			end
		end
		if poiNames.Hospital and poiNames.Dealer then
			break
		end
	end
end)

-- Street labels: a small pool, handed to the nearest roads 4 times a second, then placed every frame. Level text
-- (not turned along the road), so it can never leave the clipped overlay turned.
local labelPool: { TextLabel } = {}
local labelSpot: { Spot? } = {}
for i = 1, LABEL_POOL do
	local l = Instance.new("TextLabel")
	l.Name = `StreetLabel{i}`
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Size = UDim2.fromOffset(130, 16)
	l.BackgroundTransparency = 1
	l.Text = ""
	l.TextColor3 = Color3.fromRGB(236, 240, 248)
	l.TextTransparency = 0.1
	l.TextStrokeColor3 = Color3.fromRGB(12, 18, 26)
	l.TextStrokeTransparency = 0.3
	l.Font = UI.FONT_BOLD
	l.TextSize = 12
	l.ZIndex = 7
	l.Visible = false
	l.Parent = overlay
	labelPool[i] = l
end

-- Unit dots (your agency)
local dotPool: { Frame } = {}
local dotWorld: { Vector2 } = {}
local function dot(i: number): Frame
	local existing: Frame? = dotPool[i]
	if existing then
		return existing
	end
	local d = Instance.new("Frame")
	d.Name = "Unit"
	d.AnchorPoint = Vector2.new(0.5, 0.5)
	d.BackgroundColor3 = Color3.fromRGB(96, 178, 240)
	d.BorderSizePixel = 0
	d.ZIndex = 6
	d.Size = UDim2.fromOffset(10, 10)
	d.Visible = false
	d.Parent = overlay
	UI.corner(d, 100)
	dotPool[i] = d
	return d
end

-- You, and the waypoint pin -----------------------------------------------------------------------------------

local selfArrow = Instance.new("TextLabel")
selfArrow.Name = "You"
selfArrow.AnchorPoint = Vector2.new(0.5, 0.5)
selfArrow.Position = UDim2.fromScale(0.5, 0.5)
selfArrow.Size = UDim2.fromOffset(22, 22)
selfArrow.BackgroundTransparency = 1
selfArrow.Text = "▲"
selfArrow.TextColor3 = Color3.fromRGB(255, 255, 255)
selfArrow.TextStrokeColor3 = UI.EDGE
selfArrow.TextStrokeTransparency = 0
selfArrow.TextSize = 20
selfArrow.Font = Enum.Font.GothamBold
selfArrow.ZIndex = 20
selfArrow.Parent = overlay

local pin = Instance.new("TextLabel")
pin.Name = "Waypoint"
pin.AnchorPoint = Vector2.new(0.5, 0.5)
pin.Size = UDim2.fromOffset(22, 22)
pin.BackgroundColor3 = UI.SAND
pin.Text = "!"
pin.TextColor3 = UI.DARK
pin.Font = UI.FONT_BOLD
pin.TextSize = 16
pin.ZIndex = 15
pin.Visible = false
pin.Parent = overlay
UI.corner(pin, 100)
local pinStroke = Instance.new("UIStroke")
pinStroke.Color = Color3.fromRGB(255, 255, 255)
pinStroke.Thickness = 1.5
pinStroke.Parent = pin

-- Current street, a small pill on the map's bottom edge
local streetPill = Instance.new("TextLabel")
streetPill.Name = "StreetName"
streetPill.AnchorPoint = Vector2.new(0.5, 0.5)
streetPill.Size = UDim2.fromOffset(120, 20)
streetPill.AutomaticSize = Enum.AutomaticSize.X
streetPill.Text = ""
streetPill.TextColor3 = UI.TEXT
streetPill.Font = UI.FONT_BOLD
streetPill.TextSize = UI.SIZE.body
streetPill.TextTruncate = Enum.TextTruncate.AtEnd
streetPill.ZIndex = 12
streetPill.Parent = cluster
UI.glass(streetPill, 100, 0.12)
local pillPad = Instance.new("UIPadding")
pillPad.PaddingLeft = UDim.new(0, 10)
pillPad.PaddingRight = UDim.new(0, 10)
pillPad.Parent = streetPill
local pillLimit = Instance.new("UISizeConstraint")
pillLimit.Parent = streetPill

-- State from the server ---------------------------------------------------------------------------------

local unitList: { { position: Vector3?, agency: string, userId: number } } = {}

local function myAgency(): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return if config and id ~= "Civilian" then config.shortName else nil
end

local function collectUnits()
	table.clear(dotWorld)
	local agency = myAgency()
	if agency then
		for _, u in unitList do
			if u.userId ~= player.UserId and u.agency == agency and u.position then
				table.insert(dotWorld, Vector2.new(u.position.X, u.position.Z))
				dot(#dotWorld)
			end
		end
	end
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
		collectUnits()
		task.wait(UNIT_POLL)
	end
end)

-- Layout ---------------------------------------------------------------------------------------------------

local function layout()
	local compact = UI.isCompact()
	mapSize = UI.mapSize()
	local square = UDim2.fromOffset(mapSize, mapSize)
	viewport.Size = square
	viewport.Position = UDim2.fromOffset(0, 0)
	overlay.Size = square
	overlay.Position = UDim2.fromOffset(0, 0)
	border.Size = square
	border.Position = UDim2.fromOffset(0, 0)
	streetPill.Position = UDim2.fromOffset(mapSize / 2, mapSize - 2)
	streetPill.Size = UDim2.fromOffset(0, if compact then 22 else 20)
	streetPill.TextSize = UI.SIZE.body
	pillLimit.MaxSize = Vector2.new(mapSize + (if compact then 140 else 100), math.huge)
	local arrowPx = if compact then 18 else 22
	selfArrow.Size = UDim2.fromOffset(arrowPx, arrowPx)
	selfArrow.TextSize = arrowPx - 2
	pin.Size = UDim2.fromOffset(arrowPx, arrowPx)
	poiPx = if compact then 26 else 24
	for _, poi in pois do
		poi.frame.Size = UDim2.fromOffset(poiPx, poiPx)
	end
	for _, l in labelPool do
		l.TextSize = UI.caption()
		l.Visible = l.Visible and not compact
	end
end
UI.onCompactChanged(layout)
layout()

-- Street labels and the street name, 4 times a second ---------------------------------------------------------------

local lastLabelPos = Vector3.new(1e6, 0, 0)

local function assignLabels(pos: Vector3)
	if UI.isCompact() then
		for i, l in labelPool do
			l.Visible = false
			labelSpot[i] = nil
		end
		return
	end
	local reach = viewRadius * 0.85
	local picks: { { name: string, spot: Spot, d: number } } = {}
	for _, street in streetSpots do
		local best: Spot? = nil
		local bestD = reach * reach
		for _, spot in street.spots do
			local d = (spot.x - pos.X) ^ 2 + (spot.z - pos.Z) ^ 2
			if d < bestD then
				best, bestD = spot, d
			end
		end
		if best then
			table.insert(picks, { name = street.name, spot = best, d = bestD })
		end
	end
	table.sort(picks, function(a, b)
		return a.d < b.d
	end)
	for i, l in labelPool do
		local pick = picks[i]
		if pick then
			l.Text = pick.name
			labelSpot[i] = pick.spot
		else
			labelSpot[i] = nil
			l.Visible = false
		end
	end
end

local lastStreetPos = Vector3.new(1e6, 0, 0)
task.spawn(function()
	while true do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local pos = root.Position
			if (pos - lastLabelPos).Magnitude > 8 then
				lastLabelPos = pos
				assignLabels(pos)
			end
			if (pos - lastStreetPos).Magnitude > 4 then
				lastStreetPos = pos
				local ok, described = pcall(Places.describe, pos)
				local text = ""
				if ok then
					text = described.street or described.district -- the nearest street only, no cross street
					local abbreviations: { { string } } =
						{ { "Street", "St" }, { "Avenue", "Ave" }, { "Road", "Rd" }, { "Drive", "Dr" }, { "Boulevard", "Blvd" } }
					for _, pair in abbreviations do
						local replaced = string.gsub(text, pair[1] .. "$", pair[2])
						text = replaced
					end
				end
				if streetPill.Text ~= text then
					streetPill.Text = text
					-- Size to the text (capped), instead of relying on automatic sizing
					local wide = TextService:GetTextSize(text, UI.SIZE.body, UI.FONT_BOLD, Vector2.new(600, 40)).X + 22
					streetPill.AutomaticSize = Enum.AutomaticSize.None
					streetPill.Size = UDim2.fromOffset(math.min(wide, mapSize + (if UI.isCompact() then 140 else 100)), if UI.isCompact() then 22 else 20)
				end
			end
		end
		task.wait(0.25)
	end
end)

-- Every frame: move the camera and place the 2D things --------------------------------------------------------------

local shownRotation = 0 -- map turn, degrees clockwise (0 on foot, minus your heading while driving)

local function isDriving(): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	return seat ~= nil and seat:IsA("VehicleSeat")
end

local function waypoint(): Vector3?
	local call = Objective.getCall()
	if call then
		return call.position
	end
	local target = player:GetAttribute("JobTarget")
	return if typeof(target) == "Vector3" then target else nil
end

local lastPos = Vector3.new(1e6, 0, 0)
local lastRotation = math.huge
local lastRadius = -1

RunService.RenderStepped:Connect(function(dt: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		viewport.Visible = false
		overlay.Visible = false
		border.Visible = false
		streetPill.Visible = false
		return
	end
	viewport.Visible = true
	overlay.Visible = true
	border.Visible = true
	streetPill.Visible = streetPill.Text ~= ""
	local pos = root.Position
	local look = root.CFrame.LookVector
	local heading = math.deg(math.atan2(look.X, -look.Z)) -- 0 north, clockwise
	local driving = isDriving()

	-- Zoom out a little when driving's view differs
	local targetRadius = if driving then VIEW_DRIVE else VIEW_FOOT
	if viewRadius ~= targetRadius then
		viewRadius += (targetRadius - viewRadius) * math.min(1, dt * 6)
		if math.abs(viewRadius - targetRadius) < 0.5 then
			viewRadius = targetRadius
		end
	end
	scale = (mapSize / 2) / viewRadius

	-- Turn: heading up while driving, north up on foot (eased so switching doesn't snap)
	local targetRotation = if driving then -heading else 0
	local delta = (targetRotation - shownRotation + 180) % 360 - 180
	if math.abs(delta) > 0.05 then
		shownRotation += delta * math.min(1, dt * 8)
	end

	-- The camera: straight down, high enough that the road plane's half-width is viewRadius
	if (pos - lastPos).Magnitude > 0.1 or math.abs(shownRotation - lastRotation) > 0.05 or viewRadius ~= lastRadius then
		lastPos, lastRotation, lastRadius = pos, shownRotation, viewRadius
		local height = REF_Y + viewRadius / math.tan(math.rad(FOV / 2))
		local a = math.rad(shownRotation)
		local up = Vector3.new(-math.sin(a), 0, -math.cos(a)) -- the world direction that points up the screen
		camera.CFrame = CFrame.lookAt(Vector3.new(pos.X, height, pos.Z), Vector3.new(pos.X, REF_Y, pos.Z), up)
	end
	selfArrow.Rotation = heading + shownRotation

	-- Project world points the way the camera sees them: offset from you, turned, scaled, from the map's center
	local half = mapSize / 2
	local a = math.rad(shownRotation)
	local ca, sa = math.cos(a), math.sin(a)
	local function project(wx: number, wz: number): (number, number)
		local dx, dz = (wx - pos.X) * scale, (wz - pos.Z) * scale
		return half + dx * ca - dz * sa, half + dx * sa + dz * ca
	end

	for _, poi in pois do
		local x, y = project(poi.x, poi.z)
		local margin = poiPx / 2
		local inside = x > margin and x < mapSize - margin and y > margin and y < mapSize - margin
		poi.frame.Visible = inside
		if inside then
			poi.frame.Position = UDim2.fromOffset(x, y)
		end
	end
	-- Labels in priority order (index 1 is the street you are on); one that would overlap a placed one is skipped
	local placed: { { x: number, y: number, w: number } } = {}
	for i, l in labelPool do
		local spot = labelSpot[i]
		if spot and not UI.isCompact() then
			local x, y = project(spot.x, spot.z)
			local w = math.max(l.TextBounds.X, #l.Text * 7) + 6
			local inside = x > w / 2 + 2 and x < mapSize - w / 2 - 2 and y > 10 and y < mapSize - 10
			if inside then
				for _, other in placed do
					if math.abs(other.x - x) < (other.w + w) / 2 and math.abs(other.y - y) < 14 then
						inside = false
						break
					end
				end
			end
			l.Visible = inside
			if inside then
				l.Position = UDim2.fromOffset(x, y)
				table.insert(placed, { x = x, y = y, w = w })
			end
		else
			l.Visible = false
		end
	end
	for i, d in dotPool do
		local w = dotWorld[i]
		if w then
			local x, y = project(w.X, w.Y)
			local inside = x > 5 and x < mapSize - 5 and y > 5 and y < mapSize - 5
			d.Visible = inside
			if inside then
				d.Position = UDim2.fromOffset(x, y)
			end
		else
			d.Visible = false
		end
	end

	-- The waypoint pin, clamped to the edge with an arrow when it is off the map
	local target = waypoint()
	if target then
		local sx, sy = project(target.X, target.Z)
		sx, sy = sx - half, sy - half
		local mag = math.max(math.abs(sx), math.abs(sy)) -- square map: clamp to the edge of the square
		local limit = half - EDGE_PIN
		if mag > limit then
			pin.Text = "▲"
			pin.Rotation = math.deg(math.atan2(sx, -sy))
			sx, sy = sx / mag * limit, sy / mag * limit
		else
			pin.Text = "!"
			pin.Rotation = 0
		end
		pin.Position = UDim2.fromOffset(half + sx, half + sy)
		pin.Visible = true
	else
		pin.Visible = false
	end
end)
