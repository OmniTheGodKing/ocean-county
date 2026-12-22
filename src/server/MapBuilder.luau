--!strict
-- Builds a blocky placeholder Ocean County when the place has no Workspace.Map.
-- Once a real map exists (folder named "Map"), none of this runs.
-- MapConfig.ACTIVE picks between this and the new downtown (DowntownMap).
--
-- Layout (north = -Z):
--   Greenville downtown grid in the middle, roads every 100 studs from -300 to 300
--   Cape River along Greenville's south edge (z 400 to 480), out to the ocean in the east
--   I-40 runs north-south at x = -650, US-74 east-west at z = 0, meeting west of Greenville
--   OCSO HQ and the county jail south of the river on Main St (x = 0)
--   Millbrook (NW), Hardenville (SW), Pelican Cove (NE coast), Sandy Point (E coast), Dunmore (S)
--
-- Gameplay hooks the other systems look for (CollectionService tags):
--   VehicleSpawn (attribute Teams = "GPD,OCSO"), Robbable, JobBoard, WorkSpot, DropPoint,
--   BusStop, Dealership, ModShop, FuelPump, RepairBay, RepairStation, RepairDesk, Realty, Property (a house model, attributes Tier and PropertyId), FireSpot,
--   Streetlight, BuildingLight (PowerService), RoadSegment (road parts, RoadService), EssentialFacility (keeps backup power), TrafficSignal / SignalStopLine (SignalService, TrafficService), PoliceCallSpot (attribute DisplayName; generated police calls happen here), PatrolCheckpoint (attribute CheckpointId; field training for agencies), Impound (tow drop zone). Plus Workspace.Jail (see JailService) and team SpawnLocations.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DowntownMap = require(script.Parent.DowntownMap)
local MapConfig = require(ReplicatedStorage.Shared.MapConfig)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)

local MapBuilder = {}

local rng = Random.new(1740) -- fixed seed: same city every time
-- Colour variation uses its own fixed seed so it never shifts where the rng above puts things.
local tintRng = Random.new(2931)
local tintParts = 0 -- parts added by the ground / verge variation (printed at the end)

local GRASS = Color3.fromRGB(86, 130, 70)
local ASPHALT = Color3.fromRGB(45, 45, 50)
local HIGHWAY = Color3.fromRGB(38, 38, 42)
local SIDEWALK = Color3.fromRGB(170, 170, 165)
local SAND = Color3.fromRGB(220, 200, 150)

local map: Folder
local jail: Folder

-- Muted colour shift: value and saturation nudged by up to +-amount (0.06 = 6%), hue by a hair.
local function shade(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	local nv = math.clamp(v * (1 + tintRng:NextNumber(-amount, amount)), 0, 1)
	local ns = math.clamp(s * (1 + tintRng:NextNumber(-amount, amount)), 0, 1)
	local nh = (h + tintRng:NextNumber(-0.008, 0.008)) % 1
	return Color3.fromHSV(nh, ns, nv)
end

-- Helpers -----------------------------------------------------------------

local function part(name: string, size: Vector3, cf: CFrame | Vector3, color: Color3, material: Enum.Material?, parent: Instance?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = if typeof(cf) == "Vector3" then CFrame.new(cf) else cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent or map
	return p
end

local function sign(target: BasePart, text: string, height: number?)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(220, 40)
	gui.StudsOffsetWorldSpace = Vector3.new(0, target.Size.Y / 2 + (height or 4), 0)
	gui.MaxDistance = 400
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = target
end

local function tag(instance: Instance, name: string, attributes: { [string]: any }?)
	CollectionService:AddTag(instance, name)
	if attributes then
		for key, value in attributes do
			instance:SetAttribute(key, value)
		end
	end
end

-- Axis-aligned road from (x1, z1) to (x2, z2)
local function road(x1: number, z1: number, x2: number, z2: number, width: number, color: Color3?)
	local horizontal = z1 == z2
	local length = if horizontal then math.abs(x2 - x1) + width else math.abs(z2 - z1) + width
	local size = if horizontal then Vector3.new(length, 0.2, width) else Vector3.new(width, 0.2, length)
	local piece = part("Road", size, Vector3.new((x1 + x2) / 2, 0.1, (z1 + z2) / 2), color or ASPHALT, Enum.Material.Asphalt)
	CollectionService:AddTag(piece, "RoadSegment") -- RoadService splits these into segments
end

local function building(position: Vector3, size: Vector3, color: Color3, label: string?): Part
	local b = part(label or "Building", size, position + Vector3.new(0, size.Y / 2, 0), color, Enum.Material.Concrete)
	-- Backup power (PowerService skips lights near these): stations, the hospital and the sheriff's office
	if label and (string.find(label, "Police") or string.find(label, "OCFD") or string.find(label, "Medical") or string.find(label, "Investigation") or string.find(label, "CSHP") or string.find(label, "Sheriff")) then
		CollectionService:AddTag(b, "EssentialFacility")
	end
	-- Window bands so they read as buildings from the street
	if size.Y > 14 then
		for y = 8, size.Y - 4, 10 do
			part("Windows", Vector3.new(size.X + 0.2, 3, size.Z + 0.2), position + Vector3.new(0, y, 0), Color3.fromRGB(60, 80, 100), Enum.Material.Glass, b).Transparency = 0.2
		end
	end
	if label then
		sign(b, label)
	end
	return b
end

local function house(position: Vector3, facing: number)
	local colors = { Color3.fromRGB(230, 225, 210), Color3.fromRGB(180, 200, 215), Color3.fromRGB(210, 190, 160), Color3.fromRGB(200, 210, 190) }
	local cf = CFrame.new(position) * CFrame.Angles(0, facing, 0)
	part("House", Vector3.new(20, 10, 16), cf * CFrame.new(0, 5, 0), shade(colors[rng:NextInteger(1, #colors)], 0.05), Enum.Material.WoodPlanks)
	part("Roof", Vector3.new(22, 2, 18), cf * CFrame.new(0, 11, 0), Color3.fromRGB(90, 60, 50), Enum.Material.Slate)
end

local function tree(position: Vector3)
	part("Trunk", Vector3.new(1.5, 10, 1.5), position + Vector3.new(0, 5, 0), shade(Color3.fromRGB(100, 70, 45), 0.08), Enum.Material.Wood)
	local leaves = part("Leaves", Vector3.new(9, 9, 9), position + Vector3.new(0, 12, 0), shade(Color3.fromRGB(50, 100, 45), 0.1), Enum.Material.Grass)
	leaves.Shape = Enum.PartType.Ball
	-- The canopy is high above head height and never blocks anything: WindController sways it on the client
	-- (the trunk keeps its collision and never moves). It is one ball part per tree, not a mesh.
	leaves.CanCollide = false
	CollectionService:AddTag(leaves, "WindSway")
end

-- Street lamp (PowerService switches the PointLight and the lamp material during an outage in its district)
local function streetlight(position: Vector3)
	part("LampPole", Vector3.new(0.8, 16, 0.8), position + Vector3.new(0, 8, 0), Color3.fromRGB(80, 80, 85), Enum.Material.Metal)
	local head = part("Lamp", Vector3.new(3, 0.6, 3), position + Vector3.new(0, 16.3, 0), Color3.fromRGB(255, 235, 170), Enum.Material.Neon)
	head.CanCollide = false
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 225, 160)
	glow.Range = 45
	glow.Brightness = 1.2
	glow.Parent = head
	tag(head, "Streetlight", {})
end

local function spawnPad(teamId: string, position: Vector3)
	local config = TeamConfig.byId[teamId]
	local pad = Instance.new("SpawnLocation")
	pad.Name = teamId .. "Spawn"
	pad.Anchored = true
	pad.Size = Vector3.new(10, 1, 10)
	pad.Position = position + Vector3.new(0, 0.5, 0)
	pad.BrickColor = config.color
	pad.TeamColor = config.color
	pad.Neutral = false
	pad.AllowTeamChangeOnTouch = false
	pad.Duration = 0
	pad.Material = Enum.Material.SmoothPlastic
	pad.Parent = map
end

local function vehiclePad(teams: string, position: Vector3, facing: number)
	local pad = part("VehicleSpawn", Vector3.new(14, 0.3, 24), CFrame.new(position + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, facing, 0), Color3.fromRGB(230, 200, 40), Enum.Material.SmoothPlastic)
	pad.Transparency = 0.5
	pad.CanCollide = false
	tag(pad, "VehicleSpawn", { Teams = teams })
	sign(pad, "Vehicles (V)", 2)
end

local function prompt(name: string, size: Vector3, position: Vector3, color: Color3, tagName: string, attributes: { [string]: any }): Part
	local p = part(name, size, position + Vector3.new(0, size.Y / 2, 0), color, Enum.Material.SmoothPlastic)
	tag(p, tagName, attributes)
	return p
end

-- Player housing (HousingService). One hollow shell per plot on a Greenville block: the door
-- part blocks the doorway, a prompt on it teleports allowed players inside. Front is +Z.
type PlotSpec = { w: number, d: number, h: number, wall: Color3, roof: Color3 }
local PLOT_SPECS: { [string]: PlotSpec } = {
	apartment = { w = 30, d = 24, h = 11, wall = Color3.fromRGB(190, 170, 150), roof = Color3.fromRGB(100, 100, 105) },
	small = { w = 26, d = 22, h = 10, wall = Color3.fromRGB(200, 210, 190), roof = Color3.fromRGB(110, 70, 60) },
	suburban = { w = 36, d = 28, h = 12, wall = Color3.fromRGB(180, 200, 215), roof = Color3.fromRGB(80, 60, 55) },
	luxury = { w = 48, d = 30, h = 14, wall = Color3.fromRGB(235, 232, 225), roof = Color3.fromRGB(50, 55, 65) },
}

local function propertyPlot(id: string, tierId: string, bx: number, bz: number, scale: number?)
	local spec = PLOT_SPECS[tierId]
	local w, d, h = spec.w, spec.d, spec.h
	local model = Instance.new("Model")
	model.Name = id
	local cf = CFrame.new(bx, 0, bz)
	local floorTop = 0.6
	local midY = floorTop + h / 2
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material?): Part
		return part(name, size, cf * CFrame.new(offset), color, material, model)
	end

	piece("Floor", Vector3.new(w, 0.4, d), Vector3.new(0, 0.4, -6 - d / 2), Color3.fromRGB(150, 120, 90), Enum.Material.WoodPlanks)
	piece("Wall", Vector3.new(w, h, 1), Vector3.new(0, midY, -6 - d + 0.5), spec.wall, Enum.Material.Concrete)
	for _, side in { -1, 1 } do
		piece("Wall", Vector3.new(1, h, d - 2), Vector3.new(side * (w / 2 - 0.5), midY, -6 - d / 2), spec.wall, Enum.Material.Concrete)
		local frontWidth = w / 2 - 3
		piece("Wall", Vector3.new(frontWidth, h, 1), Vector3.new(side * (3 + frontWidth / 2), midY, -6.5), spec.wall, Enum.Material.Concrete)
	end
	piece("Lintel", Vector3.new(6, h - 8, 1), Vector3.new(0, floorTop + 8 + (h - 8) / 2, -6.5), spec.wall, Enum.Material.Concrete)
	piece("Door", Vector3.new(6, 8, 1), Vector3.new(0, floorTop + 4, -6.5), Color3.fromRGB(110, 75, 45), Enum.Material.Wood)
	piece("Roof", Vector3.new(w + 2, 1, d + 2), Vector3.new(0, floorTop + h + 0.5, -6 - d / 2), spec.roof, Enum.Material.Slate)

	local lamp = piece("Lamp", Vector3.new(2, 0.4, 2), Vector3.new(0, floorTop + h - 0.2, -6 - d / 2), Color3.fromRGB(255, 240, 200), Enum.Material.Neon)
	lamp.CanCollide = false
	local glow = Instance.new("PointLight")
	-- Reaches the far corner of the room and no further, and the walls block it (Shadows), so a lit house does not light the
	-- lawn, the trim or the street around it. Only the nearest few house lights are ever inside the camera view distance.
	glow.Range = math.sqrt((w / 2) ^ 2 + (d / 2) ^ 2 + h ^ 2) + 2
	glow.Brightness = 1.6
	glow.Shadows = true
	glow.Parent = lamp
	tag(lamp, "BuildingLight", {}) -- PowerService: off in an outage

	-- Where you land inside, and the mat you leave from
	local inside = piece("Inside", Vector3.new(2, 0.2, 2), Vector3.new(0, floorTop + 0.1, -6 - 7), Color3.new(1, 1, 1))
	inside.Transparency = 1
	inside.CanCollide = false
	local exit = piece("Exit", Vector3.new(6, 0.2, 3), Vector3.new(0, floorTop + 0.1, -6 - 2.5), Color3.fromRGB(70, 70, 80))
	exit.CanCollide = false
	sign(exit, "Exit", 2)

	-- Outside: where the owner spawns, the parking pad and the for rent / for sale sign
	local homeSpawn = piece("HomeSpawn", Vector3.new(4, 0.2, 4), Vector3.new(0, 0.5, 4), Color3.fromRGB(80, 200, 120))
	homeSpawn.Transparency = 0.6
	homeSpawn.CanCollide = false
	local pad = piece("ParkingPad", Vector3.new(14, 0.3, 24), Vector3.new(w / 2 + 7, 0.55, 14), Color3.fromRGB(230, 200, 40))
	pad.Transparency = 0.5
	pad.CanCollide = false
	tag(pad, "VehicleSpawn", {}) -- no Teams: only the owner gets in (Owner attribute, set by HousingService)
	sign(pad, "Home parking", 2)
	local signPart = piece("Sign", Vector3.new(1, 1, 1), Vector3.new(0, floorTop + h + 3, -6.5), Color3.new(1, 1, 1))
	signPart.Transparency = 1
	signPart.CanCollide = false
	sign(signPart, if tierId == "apartment" then "For rent" else "For sale", 2)

	if scale then
		model.WorldPivot = cf -- grow around the plot hook on the ground
		model:ScaleTo(scale)
	end
	tag(model, "Property", { Tier = tierId, PropertyId = id })
	model.Parent = map
end

-- Terrain water. Top of the water sits at y = -1.
local function water(x1: number, z1: number, x2: number, z2: number)
	local center = Vector3.new((x1 + x2) / 2, -9, (z1 + z2) / 2)
	local size = Vector3.new(math.abs(x2 - x1), 16, math.abs(z2 - z1))
	workspace.Terrain:FillBlock(CFrame.new(center), size, Enum.Material.Water)
	part("Riverbed", Vector3.new(size.X, 2, size.Z), center - Vector3.new(0, 9, 0), SAND, Enum.Material.Sand)
end

local function bridge(x: number, width: number, z1: number, z2: number)
	part("Bridge", Vector3.new(width + 6, 1, z2 - z1 + 10), Vector3.new(x, -0.5, (z1 + z2) / 2), Color3.fromRGB(150, 150, 150), Enum.Material.Concrete)
	for _, side in { -1, 1 } do
		part("Railing", Vector3.new(1, 3, z2 - z1 + 10), Vector3.new(x + side * (width / 2 + 2.5), 1.5, (z1 + z2) / 2), Color3.fromRGB(120, 120, 120), Enum.Material.Metal)
	end
	road(x, z1 - 5, x, z2 + 5, width)
end

-- The county ----------------------------------------------------------------

local function buildGround()
	-- North of the river, south of the river, the beach. Ground top is y = 0.
	-- (Parts max out at 2048 studs, so big pieces come in halves)
	for _, x in { -675, 375 } do
		part("Ground", Vector3.new(1050, 20, 1600), Vector3.new(x, -10, -400), GRASS, Enum.Material.Grass)
		part("Ground", Vector3.new(1050, 20, 720), Vector3.new(x, -10, 840), GRASS, Enum.Material.Grass)
	end
	-- Beach has a gap where the river meets the ocean (z 400 to 480)
	part("Beach", Vector3.new(100, 20, 1600), Vector3.new(950, -10.5, -400), SAND, Enum.Material.Sand)
	part("Beach", Vector3.new(100, 20, 720), Vector3.new(950, -10.5, 840), SAND, Enum.Material.Sand)
	for _, z in { -600, 600 } do
		part("Seabed", Vector3.new(300, 2, 1200), Vector3.new(1150, -18, z), SAND, Enum.Material.Sand)
	end
	water(-1200, 400, -150, 480) -- Cape River, west half
	water(-150, 400, 900, 480) -- Cape River, east half
	water(900, 400, 1000, 480) -- river mouth through the beach
	water(1000, -1200, 1300, 0) -- Atlantic
	water(1000, 0, 1300, 1200)
end

-- Grass patches: thin, non-colliding, non-queryable overlays a few percent lighter or darker than GRASS, so the
-- big flat fields stop reading as one colour. Each patch gets its own thickness so no two tops share a height
-- (no z-fighting). Everything sits under 0.1 studs, below roads (0.2), sidewalks, pads and the plaza.
local PATCHES = 28
local function buildGroundTint()
	local placed = 0
	local tries = 0
	while placed < PATCHES and tries < 200 do
		tries += 1
		local w = tintRng:NextNumber(50, 140)
		local d = tintRng:NextNumber(50, 140)
		local x = tintRng:NextNumber(-1080, 780)
		local z = tintRng:NextNumber(-1080, 1080)
		local inTown = math.abs(x) < 340 + w / 2 and math.abs(z) < 340 + d / 2
		local onRiver = z + d / 2 > 370 and z - d / 2 < 510
		if inTown or onRiver then
			continue
		end
		placed += 1
		local thickness = 0.02 + placed * 0.002
		local p = part("GroundTint", Vector3.new(w, thickness, d), CFrame.new(x, thickness / 2, z) * CFrame.Angles(0, tintRng:NextNumber(0, math.pi), 0), shade(GRASS, 0.09), Enum.Material.Grass)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		tintParts += 1
	end
end

-- Darker verge strips along both sides of a country road (same shape as road()). Flat, 8 wide, top at 0.1.
local VERGE = Color3.fromRGB(64, 100, 54)
local function verge(x1: number, z1: number, x2: number, z2: number, width: number)
	local horizontal = z1 == z2
	local length = if horizontal then math.abs(x2 - x1) + width else math.abs(z2 - z1) + width
	for _, side in { -1, 1 } do
		local offset = side * (width / 2 + 4)
		local center = if horizontal then Vector3.new((x1 + x2) / 2, 0.05, z1 + offset) else Vector3.new(x1 + offset, 0.05, (z1 + z2) / 2)
		local size = if horizontal then Vector3.new(length, 0.1, 8) else Vector3.new(8, 0.1, length)
		local p = part("Verge", size, center, VERGE, Enum.Material.Grass)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		tintParts += 1
	end
end

-- Traffic signals at the main Greenville intersections (SignalService cycles them).
-- Per approach: a pole at the near-right corner with a head (tagged "TrafficSignal", attributes IntersectionId, Axis NS/EW,
-- Approach N/S/E/W = where the traffic comes from, Center) holding Red/Yellow/Green neon lamps, plus an invisible stop line
-- zone (tagged "SignalStopLine", same attributes) across the inbound lanes. The zone's LookVector is the travel direction.
type SignalSite = { id: string, x: number, z: number }
-- travel = direction the traffic moves; pole = pole offset (near-right corner); line = stop line offset (centre of the
-- inbound lanes); face = the way the lamps point (toward oncoming drivers)
type SignalApproach = { name: string, axis: string, travel: Vector3, pole: Vector3, line: Vector3, face: Vector3 }

local SIGNAL_SITES: { SignalSite } = {
	{ id = "GV1", x = 0, z = 0 }, -- Main St and Center
	{ id = "GV2", x = 0, z = -100 },
	{ id = "GV3", x = 0, z = 100 },
	{ id = "GV4", x = -100, z = 0 },
	{ id = "GV5", x = 100, z = 0 },
}
local SIGNAL_APPROACHES: { SignalApproach } = {
	{ name = "N", axis = "NS", travel = Vector3.new(0, 0, 1), pole = Vector3.new(-16, 0, -16), line = Vector3.new(-6, 0, -14), face = Vector3.new(0, 0, -1) },
	{ name = "S", axis = "NS", travel = Vector3.new(0, 0, -1), pole = Vector3.new(17, 0, 17), line = Vector3.new(6, 0, 14), face = Vector3.new(0, 0, 1) },
	{ name = "E", axis = "EW", travel = Vector3.new(-1, 0, 0), pole = Vector3.new(16, 0, -16), line = Vector3.new(14, 0, -6), face = Vector3.new(1, 0, 0) },
	{ name = "W", axis = "EW", travel = Vector3.new(1, 0, 0), pole = Vector3.new(-16, 0, 16), line = Vector3.new(-14, 0, 6), face = Vector3.new(-1, 0, 0) },
}
local LAMP_OFF = Color3.fromRGB(35, 35, 38)

local function buildSignals()
	for _, site in SIGNAL_SITES do
		local id, cx, cz = site.id, site.x, site.z
		local center = Vector3.new(cx, 0, cz)
		for _, a in SIGNAL_APPROACHES do
			local approach, axis = a.name, a.axis
			local dir, poleOffset, lineOffset, face = a.travel, a.pole, a.line, a.face
			local attributes = { IntersectionId = id, Axis = axis, Approach = approach, Center = center }

			local polePos = center + poleOffset
			part("SignalPole", Vector3.new(0.8, 15, 0.8), polePos + Vector3.new(0, 7.5, 0), Color3.fromRGB(70, 70, 75), Enum.Material.Metal)
			local headPos = polePos + Vector3.new(0, 14, 0)
			local head = part("SignalHead", Vector3.new(2, 6, 2), headPos, Color3.fromRGB(30, 30, 34), Enum.Material.Metal)
			tag(head, "TrafficSignal", attributes)
			local lampSize = if face.X ~= 0 then Vector3.new(0.4, 1.4, 1.4) else Vector3.new(1.4, 1.4, 0.4)
			for i, name in { "Red", "Yellow", "Green" } do
				part(name, lampSize, headPos + face * 1.05 + Vector3.new(0, 2 - (i - 1) * 2, 0), LAMP_OFF, Enum.Material.SmoothPlastic, head)
			end

			local linePos = center + lineOffset
			local zone = part("SignalStopLineZone", Vector3.new(12, 10, 2), CFrame.lookAt(linePos + Vector3.new(0, 5, 0), linePos + Vector3.new(0, 5, 0) + dir), Color3.new(1, 1, 1), nil)
			zone.Transparency = 1
			zone.CanCollide = false
			zone.CanTouch = false
			zone.CanQuery = false
			tag(zone, "SignalStopLine", attributes)
			part("StopLine", Vector3.new(12, 0.05, 0.8), CFrame.lookAt(linePos + Vector3.new(0, 0.27, 0), linePos + Vector3.new(0, 0.27, 0) + dir), Color3.new(1, 1, 1), nil).CanCollide = false
		end
	end
end

local function buildRoads()
	-- Greenville grid
	for i = -300, 300, 100 do
		road(i, -300, i, 300, 24)
		road(-300, i, 300, i, 24)
	end
	-- Street lamps on every other intersection corner
	for i = -300, 300, 100 do
		for j = -300, 300, 100 do
			if ((i + j) / 100) % 2 == 0 then
				streetlight(Vector3.new(i + 15, 0.4, j + 15))
			end
		end
	end
	-- Sidewalk pads under every block so it reads as a city
	for bx = -250, 250, 100 do
		for bz = -250, 250, 100 do
			part("Sidewalk", Vector3.new(76, 0.4, 76), Vector3.new(bx, 0.2, bz), SIDEWALK, Enum.Material.Concrete)
		end
	end

	-- US-74 (east-west, z = 0) and I-40 (north-south, x = -650)
	road(-1150, 0, -300, 0, 32, HIGHWAY)
	road(300, 0, 900, 0, 32, HIGHWAY)
	road(-650, -1150, -650, 395, 40, HIGHWAY)
	bridge(-650, 40, 400, 480)
	road(-650, 485, -650, 1150, 40, HIGHWAY)
	-- I-40 / US-74 interchange: a wide pad where they meet
	part("Interchange", Vector3.new(90, 0.2, 90), Vector3.new(-650, 0.11, 0), HIGHWAY, Enum.Material.Asphalt)

	-- Main St south over the river to OCSO and the county jail, on to Dunmore
	road(0, 300, 0, 395, 24)
	bridge(0, 24, 400, 480)
	road(0, 485, 0, 820, 24)
	road(0, 820, 600, 820, 24) -- to Dunmore

	-- Coastal road: Pelican Cove to Sandy Point
	road(850, -650, 850, 380, 24)
	-- Millbrook and Hardenville off I-40
	road(-1000, -700, -650, -700, 24)
	road(-1000, 700, -650, 700, 24)

	-- Darker verges on the country roads (not through town, not on the bridges)
	verge(-1150, 0, -300, 0, 32)
	verge(300, 0, 900, 0, 32)
	verge(-650, -1150, -650, 395, 40)
	verge(-650, 485, -650, 1150, 40)
	verge(0, 300, 0, 395, 24)
	verge(0, 485, 0, 820, 24)
	verge(0, 820, 600, 820, 24)
	verge(850, -650, 850, 380, 24)
	verge(-1000, -700, -650, -700, 24)
	verge(-1000, 700, -650, 700, 24)

	-- Traffic cameras (TrafficService reads the tag; Radius/Limit/Powered attributes are optional)
	local cameras = {
		Vector3.new(-450, 0, -22), -- US-74 west
		Vector3.new(500, 0, 22), -- US-74 east
		Vector3.new(-678, 0, -600), -- I-40 north
		Vector3.new(874, 0, -300), -- coastal road
	}
	for _, base in cameras do
		part("CameraPole", Vector3.new(1, 14, 1), base + Vector3.new(0, 7, 0), Color3.fromRGB(90, 90, 95), Enum.Material.Metal)
		local box = part("TrafficCamera", Vector3.new(3, 2, 4), base + Vector3.new(0, 14.5, 0), Color3.fromRGB(40, 40, 45), Enum.Material.Metal)
		tag(box, "TrafficCamera", { Radius = 40, Powered = true })
	end
	buildSignals()
end

local function buildDowntown(reserved: { [string]: boolean })
	local palette = {
		Color3.fromRGB(150, 120, 100), Color3.fromRGB(120, 110, 105), Color3.fromRGB(170, 160, 140),
		Color3.fromRGB(100, 105, 115), Color3.fromRGB(140, 90, 75), Color3.fromRGB(185, 180, 170),
	}
	for bx = -250, 250, 100 do
		for bz = -250, 250, 100 do
			if reserved[`{bx},{bz}`] then
				continue
			end
			local downtown = math.abs(bx) <= 150 and math.abs(bz) <= 150
			-- Two buildings per block, split along X
			for _, offset in { -18, 18 } do
				local height = if downtown then rng:NextInteger(30, 90) else rng:NextInteger(14, 34)
				building(
					Vector3.new(bx + offset, 0.4, bz),
					Vector3.new(32, height, rng:NextInteger(44, 64)),
					shade(palette[rng:NextInteger(1, #palette)], 0.07)
				)
			end
		end
	end
end

local function buildLocations()
	local reserved: { [string]: boolean } = {}
	local function reserve(bx: number, bz: number)
		reserved[`{bx},{bz}`] = true
	end

	jail = Instance.new("Folder")
	jail.Name = "Jail"

	-- GPD headquarters ---------------------------------------------------------
	reserve(-150, -50)
	building(Vector3.new(-150, 0.4, -68), Vector3.new(60, 24, 30), Color3.fromRGB(70, 80, 110), "Greenville Police Department")
	spawnPad("GPD", Vector3.new(-170, 0.4, -35))
	vehiclePad("GPD", Vector3.new(-130, 0.4, -35), math.pi)
	local gpdBooking = part("BookingZone", Vector3.new(20, 10, 14), Vector3.new(-150, 5.4, -20), Color3.fromRGB(60, 120, 255), Enum.Material.ForceField, jail)
	sign(gpdBooking, "Booking", 1)

	-- Civilian spawn: Greenville plaza ------------------------------------------
	reserve(50, -50)
	part("Plaza", Vector3.new(76, 0.6, 76), Vector3.new(50, 0.3, -50), Color3.fromRGB(190, 180, 160), Enum.Material.Brick)
	local fountain = part("Fountain", Vector3.new(14, 3, 14), Vector3.new(50, 1.5, -50), Color3.fromRGB(200, 200, 205), Enum.Material.Marble)
	fountain.Shape = Enum.PartType.Cylinder
	fountain.CFrame = CFrame.new(50, 1.5, -50) * CFrame.Angles(0, 0, math.pi / 2)
	CollectionService:AddTag(fountain, "Fountain") -- StreetlightController adds a light mist (client only)
	sign(fountain, "Greenville Plaza", 8)
	spawnPad("Civilian", Vector3.new(30, 0.6, -30))
	vehiclePad("Civilian", Vector3.new(75, 0.6, -30), math.pi)

	-- Job Center -------------------------------------------------------------
	reserve(-50, 50)
	building(Vector3.new(-50, 0.4, 35), Vector3.new(50, 16, 30), Color3.fromRGB(160, 140, 110), "Job Center")
	prompt("JobBoard", Vector3.new(8, 6, 1), Vector3.new(-50, 0.4, 55), Color3.fromRGB(90, 60, 30), "JobBoard", {})

	-- Public Works depot: the plow truck pad (Job PublicWorks). Work itself comes from PowerService / RoadService. -----
	reserve(-50, -50)
	building(Vector3.new(-50, 0.4, -70), Vector3.new(50, 14, 26), Color3.fromRGB(200, 150, 40), "Public Works Depot")
	vehiclePad("Civilian", Vector3.new(-50, 0.4, -30), math.pi)

	-- Dealership -------------------------------------------------------------
	reserve(250, -50)
	building(Vector3.new(250, 0.4, -75), Vector3.new(60, 14, 24), Color3.fromRGB(230, 230, 235), "Greenville Motors")
	prompt("Dealership", Vector3.new(6, 5, 2), Vector3.new(250, 0.4, -58), Color3.fromRGB(40, 90, 200), "Dealership", {})
	vehiclePad("Civilian", Vector3.new(250, 0.4, -25), math.pi)

	-- Realty office (next to Greenville Motors) and the housing plots -------------------
	reserve(150, -50)
	building(Vector3.new(150, 0.4, -68), Vector3.new(44, 14, 24), Color3.fromRGB(235, 220, 190), "Ocean County Realty")
	prompt("Realty", Vector3.new(6, 5, 2), Vector3.new(150, 0.4, -54), Color3.fromRGB(200, 120, 40), "Realty", {})
	local plotBlocks: { { string | number } } = {
		{ "apartment", -50, -150 }, { "apartment", 50, -250 }, { "apartment", -150, 50 }, { "apartment", 50, 50 },
		{ "small", -250, -250 }, { "small", -250, -50 }, { "small", -250, 150 },
		{ "suburban", 250, -250 }, { "suburban", 250, -150 }, { "suburban", 250, 150 },
		{ "luxury", -150, -250 }, { "luxury", 150, 150 },
	}
	local plotCount: { [string]: number } = {}
	for _, spec in plotBlocks do
		local tierId, bx, bz = spec[1] :: string, spec[2] :: number, spec[3] :: number
		plotCount[tierId] = (plotCount[tierId] or 0) + 1
		reserve(bx, bz)
		propertyPlot(`{tierId}_{plotCount[tierId]}`, tierId, bx, bz)
	end

	-- Robbable businesses -------------------------------------------------------
	local function store(bx: number, bz: number, label: string, tier: string, color: Color3)
		reserve(bx, bz)
		building(Vector3.new(bx, 0.4, bz - 12), Vector3.new(50, 16, 40), color, label)
		prompt("Register", Vector3.new(4, 4, 2), Vector3.new(bx, 0.4, bz + 12), Color3.fromRGB(60, 60, 60), "Robbable", {
			DisplayName = label,
			Tier = tier,
		})
	end
	store(50, 150, "Quik Mart", "store", Color3.fromRGB(200, 60, 50))
	store(-250, 250, "Coastal Fuel", "store", Color3.fromRGB(230, 180, 40))
	-- Fuel pumps in front of Coastal Fuel, plus one at Sandy Point (VehicleCareService)
	local function fuelPump(position: Vector3)
		local pump = prompt("FuelPump", Vector3.new(3, 6, 4), position, Color3.fromRGB(200, 40, 40), "FuelPump", {})
		sign(pump, "Fuel", 2)
	end
	for _, x in { -270, -255, -240 } do
		fuelPump(Vector3.new(x, 0.4, 274))
	end
	fuelPump(Vector3.new(866, 0.4, 250))
	store(150, -150, "Greenville Savings Bank", "bank", Color3.fromRGB(190, 185, 170))
	store(-50, -250, "Carolina Jewelers", "commercial", Color3.fromRGB(120, 60, 120))

	-- Gun store
	reserve(-150, 250)
	building(Vector3.new(-150, 0.4, 238), Vector3.new(50, 14, 36), Color3.fromRGB(80, 75, 60), "Carolina Arms")
	prompt("GunCounter", Vector3.new(4, 4, 2), Vector3.new(-150, 0.4, 262), Color3.fromRGB(50, 50, 50), "GunStore", {})

	-- Fire, EMS, SBI ------------------------------------------------------------
	reserve(-250, -150)
	building(Vector3.new(-250, 0.4, -170), Vector3.new(56, 18, 30), Color3.fromRGB(170, 40, 35), "OCFD Station 1 (Greenville)")
	spawnPad("OCFD", Vector3.new(-270, 0.4, -135))
	vehiclePad("OCFD", Vector3.new(-230, 0.4, -135), math.pi)

	reserve(250, 50)
	building(Vector3.new(250, 0.4, 30), Vector3.new(60, 40, 34), Color3.fromRGB(235, 235, 240), "Ocean County Medical Center")
	spawnPad("OCEMS", Vector3.new(230, 0.4, 70))
	vehiclePad("OCEMS", Vector3.new(270, 0.4, 70), math.pi)
	-- Ambulance bay: drive a loaded ambulance here to hand off a patient
	local bay = part("Hospital", Vector3.new(30, 0.3, 20), Vector3.new(250, 0.55, 95), Color3.fromRGB(200, 40, 40), Enum.Material.SmoothPlastic)
	bay.Transparency = 0.6
	bay.CanCollide = false
	tag(bay, "Hospital", {})
	sign(bay, "Ambulance Bay", 2)

	reserve(150, -250)
	building(Vector3.new(150, 0.4, -268), Vector3.new(56, 30, 30), Color3.fromRGB(40, 45, 55), "State Bureau of Investigation")
	spawnPad("SBI", Vector3.new(130, 0.4, -235))
	vehiclePad("SBI", Vector3.new(170, 0.4, -235), math.pi)

	-- Mechanic + construction site (jobs) -----------------------------------
	reserve(-150, 150)
	building(Vector3.new(-150, 0.4, 135), Vector3.new(56, 14, 30), Color3.fromRGB(110, 110, 120), "Greenville Auto Repair")
	-- Mod Shop (paint, wheels, plates) at the side of the repair garage
	local modShop = prompt("ModShop", Vector3.new(6, 5, 2), Vector3.new(-112, 0.4, 152), Color3.fromRGB(180, 40, 120), "ModShop", {})
	sign(modShop, "Mod Shop", 3)
	-- Repair bay beside the garage: park your car here and press the prompt (VehicleCareService)
	local repairBay = part("RepairBay", Vector3.new(20, 0.3, 28), Vector3.new(-90, 0.55, 140), Color3.fromRGB(60, 160, 200), Enum.Material.SmoothPlastic)
	repairBay.Transparency = 0.5
	repairBay.CanCollide = false
	tag(repairBay, "RepairBay", {})
	sign(repairBay, "Repair Bay", 3)
	-- Mechanic workstation (MechanicService: Diagnose / Repair prompts for towed-in cars) and the owner's
	-- "Request repair" desk. Both sit in front of the garage.
	local station = prompt("RepairStation", Vector3.new(4, 3, 4), Vector3.new(-163, 0.4, 165), Color3.fromRGB(80, 80, 85), "RepairStation", {})
	sign(station, "Mechanic Workstation", 3)
	local desk = prompt("RepairDesk", Vector3.new(4, 3, 4), Vector3.new(-139, 0.4, 165), Color3.fromRGB(60, 160, 200), "RepairDesk", {})
	sign(desk, "Repair Desk", 3)

	-- Impound lot (tow job): drop towed vehicles here -----------------------------------
	reserve(-250, 50)
	part("ImpoundYard", Vector3.new(60, 0.3, 40), Vector3.new(-250, 0.55, 58), Color3.fromRGB(70, 70, 75), Enum.Material.Asphalt)
	local impound = part("Impound", Vector3.new(44, 0.3, 28), Vector3.new(-250, 0.75, 58), Color3.fromRGB(240, 140, 20), Enum.Material.SmoothPlastic)
	impound.Transparency = 0.6
	impound.CanCollide = false
	tag(impound, "Impound", {})
	sign(impound, "Impound Lot", 6)
	vehiclePad("Civilian", Vector3.new(-250, 0.4, 24), math.pi)

	reserve(250, 250)
	part("Dirt", Vector3.new(76, 0.6, 76), Vector3.new(250, 0.3, 250), Color3.fromRGB(140, 110, 80), Enum.Material.Ground)
	local frame = part("Frame", Vector3.new(40, 30, 30), Vector3.new(250, 15, 250), Color3.fromRGB(200, 130, 40), Enum.Material.Metal)
	frame.Transparency = 0.7
	sign(frame, "Construction Site")
	for i = 1, 4 do
		prompt("WorkSpot", Vector3.new(4, 2, 4), Vector3.new(220 + i * 12, 0.6, 280), Color3.fromRGB(200, 160, 60), "WorkSpot", { Job = "Construction" })
	end

	-- Store stocking shelves at Quik Mart
	for i = 1, 3 do
		prompt("WorkSpot", Vector3.new(3, 5, 1), Vector3.new(30 + i * 10, 0.4, 172), Color3.fromRGB(220, 220, 220), "WorkSpot", { Job = "Stocker" })
	end

	-- Trucking depot west of town, by I-40 --------------------------------------
	part("Lot", Vector3.new(90, 0.4, 70), Vector3.new(-480, 0.2, 180), ASPHALT, Enum.Material.Asphalt)
	building(Vector3.new(-500, 0.4, 155), Vector3.new(50, 18, 24), Color3.fromRGB(140, 120, 90), "Ocean County Freight")
	vehiclePad("Civilian", Vector3.new(-450, 0.4, 195), math.pi / 2)
	road(-480, 180, -300, 180, 20)

	-- Bus stops around Greenville
	for _, pos in { Vector3.new(-14, 0.4, -112), Vector3.new(112, 0.4, 14), Vector3.new(-112, 0.4, 186), Vector3.new(186, 0.4, -112), Vector3.new(-212, 0.4, -14) } do
		local stop = prompt("BusStop", Vector3.new(6, 0.4, 3), pos, Color3.fromRGB(40, 120, 200), "BusStop", {})
		stop.CanCollide = false
		sign(stop, "Bus Stop", 3)
	end

	-- Highway Patrol post by the interchange -------------------------------------
	building(Vector3.new(-720, 0.4, -110), Vector3.new(50, 16, 26), Color3.fromRGB(110, 110, 115), "CSHP Troop B Post")
	part("Lot", Vector3.new(60, 0.4, 40), Vector3.new(-720, 0.2, -70), ASPHALT, Enum.Material.Asphalt)
	spawnPad("CSHP", Vector3.new(-735, 0.4, -70))
	vehiclePad("CSHP", Vector3.new(-705, 0.4, -70), math.pi)
	road(-720, -50, -650, -50, 20)

	-- OCSO HQ and the county jail, south of the river ------------------------------
	building(Vector3.new(-60, 0.4, 600), Vector3.new(60, 22, 34), Color3.fromRGB(120, 95, 70), "Ocean County Sheriff's Office")
	spawnPad("OCSO", Vector3.new(-45, 0.4, 640))
	vehiclePad("OCSO", Vector3.new(-75, 0.4, 640), math.pi)
	local ocsoBooking = part("BookingZone", Vector3.new(20, 10, 14), Vector3.new(40, 5.4, 610), Color3.fromRGB(60, 120, 255), Enum.Material.ForceField, jail)
	sign(ocsoBooking, "Booking", 1)

	-- Jail compound: walled yard with a transparent roof, cells inside
	local jx, jz = 80, 680
	local grey = Color3.fromRGB(125, 125, 130)
	tag(part("JailFloor", Vector3.new(70, 1, 60), Vector3.new(jx, 0.5, jz), grey, Enum.Material.Concrete, jail), "EssentialFacility", {})
	part("JailRoof", Vector3.new(70, 1, 60), Vector3.new(jx, 17, jz), grey, Enum.Material.Glass, jail).Transparency = 0.7
	part("JailWall", Vector3.new(70, 16, 2), Vector3.new(jx, 9, jz - 30), grey, Enum.Material.Concrete, jail)
	part("JailWall", Vector3.new(70, 16, 2), Vector3.new(jx, 9, jz + 30), grey, Enum.Material.Concrete, jail)
	part("JailWall", Vector3.new(2, 16, 60), Vector3.new(jx - 35, 9, jz), grey, Enum.Material.Concrete, jail)
	part("JailWall", Vector3.new(2, 16, 60), Vector3.new(jx + 35, 9, jz), grey, Enum.Material.Concrete, jail)
	sign(part("JailSign", Vector3.new(1, 1, 1), Vector3.new(jx, 18, jz), grey, nil, jail), "Ocean County Detention Center", 2)
	for i = -1, 1 do
		local cell = part("CellSpawn", Vector3.new(6, 0.2, 6), Vector3.new(jx + i * 20, 1.1, jz), Color3.fromRGB(255, 170, 0), nil, jail)
		cell.CanCollide = false
	end
	part("ReleasePoint", Vector3.new(8, 0.4, 8), Vector3.new(jx, 0.2, jz - 45), Color3.fromRGB(80, 200, 120), nil, jail)

	jail.Parent = workspace

	-- Communities --------------------------------------------------------------
	local function community(name: string, center: Vector3, roadAxis: string)
		local marker = part(name, Vector3.new(1, 1, 1), center + Vector3.new(0, 30, 0), GRASS, nil)
		marker.Transparency = 1
		marker.CanCollide = false
		sign(marker, name, 0)
		for i = -2, 1 do
			for _, side in { -1, 1 } do
				local offset = if roadAxis == "x" then Vector3.new(i * 40 + 20, 0, side * 32) else Vector3.new(side * 32, 0, i * 40 + 20)
				house(center + offset, if roadAxis == "x" then (if side > 0 then 0 else math.pi) else side * math.pi / 2)
			end
		end
		for _, spot in { { -60, 16 }, { 60, 16 }, { -20, -16 }, { 20, -16 } } do
			streetlight(center + (if roadAxis == "x" then Vector3.new(spot[1], 0.2, spot[2]) else Vector3.new(spot[2], 0.2, spot[1])))
		end
		prompt("DropPoint", Vector3.new(6, 0.4, 6), center + Vector3.new(0, 0, 0), Color3.fromRGB(255, 140, 0), "DropPoint", { DisplayName = name }).CanCollide = false
	end
	community("Millbrook", Vector3.new(-860, 0, -700), "x")
	community("Hardenville", Vector3.new(-860, 0, 700), "x")
	community("Pelican Cove", Vector3.new(850, 0, -450), "z")
	community("Sandy Point", Vector3.new(850, 0, 250), "z")
	community("Dunmore", Vector3.new(450, 0, 820), "x")

	-- Pelican Cove bait shop (robbable)
	building(Vector3.new(800, 0.4, -300), Vector3.new(30, 12, 24), Color3.fromRGB(70, 140, 160), "Pelican Cove Bait & Tackle")
	prompt("Register", Vector3.new(4, 4, 2), Vector3.new(818, 0.4, -300), Color3.fromRGB(60, 60, 60), "Robbable", {
		DisplayName = "Pelican Cove Bait & Tackle",
		Tier = "store",
	})

	-- Extra delivery stops in town
	for _, spot in { { "Quik Mart", Vector3.new(80, 0.4, 172) }, { "Coastal Fuel", Vector3.new(-225, 0.4, 272) }, { "Greenville Auto Repair", Vector3.new(-125, 0.4, 172) } } do
		prompt("DropPoint", Vector3.new(6, 0.4, 6), spot[2], Color3.fromRGB(255, 140, 0), "DropPoint", { DisplayName = spot[1] }).CanCollide = false
	end

	-- Farm (Hardenville) and logging (Millbrook)
	for i = 0, 5 do
		local row = part("Crops", Vector3.new(60, 1, 4), Vector3.new(-930, 0.5, 760 + i * 10), Color3.fromRGB(110, 150, 50), Enum.Material.Grass)
		if i % 2 == 0 then
			tag(row, "WorkSpot", { Job = "Farmer" })
		end
	end
	for i = 0, 9 do
		local spot = Vector3.new(-960 + (i % 5) * 18, 0, -780 - math.floor(i / 5) * 20)
		tree(spot)
		if i % 2 == 0 then
			prompt("WorkSpot", Vector3.new(2, 2, 2), spot + Vector3.new(2, 0, 0), Color3.fromRGB(100, 70, 45), "WorkSpot", { Job = "Logger" })
		end
	end

	-- Fire spots: places a fire can break out
	for _, pos in { Vector3.new(-50, 0.4, 150), Vector3.new(150, 0.4, 50), Vector3.new(-250, 0.4, 50), Vector3.new(50, 0.4, 250), Vector3.new(-860, 0, -668), Vector3.new(850, 0, 250) } do
		local spot = part("FireSpot", Vector3.new(1, 1, 1), pos + Vector3.new(0, 0.5, 0), GRASS, nil)
		spot.Transparency = 1
		spot.CanCollide = false
		tag(spot, "FireSpot", {})
	end

	-- Police call spots: roadside places the generated routine police calls happen (PoliceCallService)
	local policeSpots = {
		{ "the Greenville Plaza", Vector3.new(50, 0.4, -92) },
		{ "Main St and 1st Ave", Vector3.new(16, 0.4, -100) },
		{ "the north end of Elm St", Vector3.new(-184, 0.4, -250) },
		{ "the east side shops", Vector3.new(216, 0.4, 0) },
		{ "Riverside Dr", Vector3.new(-100, 0.4, 284) },
		{ "the west side blocks", Vector3.new(-284, 0.4, -100) },
		{ "the Cape River bridge approach", Vector3.new(12, 0.4, 390) },
		{ "Pelican Cove coastal road", Vector3.new(838, 0.4, -300) },
		{ "US-74 near Greenville", Vector3.new(-340, 0.4, 20) },
	}
	for _, entry in policeSpots do
		local spot = part("PoliceCallSpot", Vector3.new(1, 1, 1), entry[2] + Vector3.new(0, 0.5, 0), GRASS, nil)
		spot.Transparency = 1
		spot.CanCollide = false
		tag(spot, "PoliceCallSpot", { DisplayName = entry[1] })
	end

	-- Patrol checkpoints for field training: road intersections spread around Greenville.
	-- Units on duty pass within 20 studs (ProgressionService reads the tag).
	local checkpoints = {
		Vector3.new(-200, 0.5, -200),
		Vector3.new(200, 0.5, -200),
		Vector3.new(-200, 0.5, 100),
		Vector3.new(200, 0.5, 100),
		Vector3.new(-100, 0.5, 300),
		Vector3.new(100, 0.5, 200),
	}
	for i, pos in checkpoints do
		local marker = part("PatrolCheckpoint", Vector3.new(6, 0.3, 6), pos, Color3.fromRGB(80, 170, 255), Enum.Material.Neon)
		marker.Transparency = 0.5
		marker.CanCollide = false
		tag(marker, "PatrolCheckpoint", { CheckpointId = `cp{i}` })
	end

	return reserved
end

local function buildTrees()
	for _ = 1, 140 do
		local x = rng:NextNumber(-1150, 880)
		local z = rng:NextNumber(-1150, 1150)
		-- Keep clear of town, the river, the highways and main roads
		local inTown = math.abs(x) < 340 and math.abs(z) < 340
		local nearRoad = math.abs(x + 650) < 40 or math.abs(z) < 30 or math.abs(x) < 25 or math.abs(x - 850) < 30
		local inRiver = z > 380 and z < 500
		if not inTown and not nearRoad and not inRiver then
			tree(Vector3.new(x, 0, z))
		end
	end
end

function MapBuilder.start()
	-- (Day/night and weather moved to WeatherService)
	if workspace:FindFirstChild("Map") then
		DowntownMap.discard()
		return
	end
	-- The Rojo test baseplate gets in the way of the river
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

	if MapConfig.ACTIVE == "downtown" then
		local built = DowntownMap.build({
			setMap = function(folder: Folder)
				map = folder
			end,
			spawnPad = spawnPad,
			propertyPlot = propertyPlot,
		})
		if built then
			print("[MapBuilder] Built downtown Greenville")
			return
		end
	end
	DowntownMap.discard()

	map = Instance.new("Folder")
	map.Name = "Map"
	buildGround()
	buildGroundTint()
	buildRoads()
	local reserved = buildLocations()
	buildDowntown(reserved)
	buildTrees()
	map.Parent = workspace
	print(`[MapBuilder] Built placeholder Ocean County ({tintParts} ground-variation parts)`)
end

return MapBuilder
