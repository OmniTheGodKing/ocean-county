--!strict
-- Puts a Blender vehicle mesh (ServerStorage.VehicleModels.<id>) on a physics car built by VehicleService.
-- Pure helpers: VehicleService.build() makes the chassis, wheels, seats and plate, and calls these
-- when lookup() finds both the mesh and its metadata. No mesh = lookup returns nil = old code-built car.
-- Chassis space: front is -Z, right is +X, chassis center is y 0, wheel centers sit at y -0.3 * Vehicles.SCALE.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local VehicleLighting = require(ReplicatedStorage.Shared.VehicleLighting)
local VehiclePackages = require(ReplicatedStorage.Shared.VehiclePackages)
local VehicleModels = require(ReplicatedStorage.Shared.VehicleModels)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

type ModelMeta = VehicleModels.ModelMeta

export type WheelSpec = { part: BasePart, position: Vector3, side: number, rear: boolean }
export type Dressed = {
	groundY: number, -- ground plane in chassis space
	tire: MeshPart?, -- template tire / rim (out of the model, cloned per wheel by addWheelVisuals)
	rim: MeshPart?,
	hub: MeshPart?, -- chrome WheelHub, cloned onto the wheel with the rim (the Mod Shop never recolors it)
	tireRot: CFrame, -- their rotation relative to the aligned vehicle frame
	rimRot: CFrame,
	hubRot: CFrame,
	rear: { { part: MeshPart, name: string, rot: CFrame } }, -- WheelRear, WheelRimRear, WheelHubRear: one finished dual assembly per side (trucks)
	rearTrack: number?,
}
-- Where the lights go, in chassis space (relative to the `at` CFrame the car was built at)
export type Rig = {
	headX: number, -- headlight x (the left one is -headX)
	headY: number,
	headZ: number,
	roofY: number, -- emergency lights: roof height and z of the light bar
	roofZ: number,
	frontZ: number,
}

local Dressing = {}

local K = Vehicles.SCALE
local WHEEL_Y = -0.3 * K -- wheel centers in chassis space (same as the code-built cars)
Dressing.WHEEL_Y = WHEEL_Y
local NEON = Enum.Material.Neon
local PLASTIC = Enum.Material.SmoothPlastic
local METAL = Enum.Material.Metal
local CHROME = Color3.fromRGB(200, 205, 212)
local LC = VehicleLighting.COLORS

local FACE_BY_PANEL: { [string]: Enum.NormalId } = {
	DecalDoorR = Enum.NormalId.Right,
	DecalDoorL = Enum.NormalId.Left,
	DecalRear = Enum.NormalId.Back,
	DecalHood = Enum.NormalId.Top,
}

-- at = center (height above the ground), size = width and height on the body
-- kind: "lines" = crest with lines beside it, "crest" = crest alone, "title" = lines[1] over a big lines[2] with heartbeat,
-- "white" = one line of white text
export type CountyMark = { face: Enum.NormalId, at: Vector3, size: Vector2, lines: { string }, kind: string?, color: Color3? }

-- Per-model looks and fit that don't belong in the generated VehicleModels.luau. Heights are above the ground.
export type Style = {
	glassColor: Color3?, -- near-black glass for models with a simple interior
	glassTransparency: number?,
	county: { CountyMark }?, -- county branding panels
	crestSpots: { CountyMark }?, -- crest places, used only by vehicles with crest = true (the model is shared with GPD)
	dash: Vector2?, -- trucks: height above the ground and z of the dash lights (cars get a computed spot)
	textured: boolean?, -- the mesh carries baked maps (SurfaceAppearance), liveries included: keep them
	lampClear: boolean?, -- clear lamp covers (trucks); cars keep the smoked ones
	glassMaterial: Enum.Material?, -- plastic shows the cabin; Glass mirrors the sky and can flash white
	rimColor: Color3?, -- default rims are light grey
	rimMaterial: Enum.Material?,
	grillePlain: boolean?, -- no texture uploaded yet: plain near-black Grille
	plateY: number?, -- plate center height and size, to sit in the model's plate recess
	plateSize: Vector2?,
	plateZ: number?, -- chassis-space z of the recess (the bumper sticks out past it)
	rearTrack: number?, -- x of the middle of a dual rear pair, when it differs from the front wheels
	lampOff: Color3?, -- unlit headlamps, spotlight and scene lamps, when near-white looks switched on
	brakeOff: Color3?, -- unlit tail lamps, when the default maroon is too dark for the model
	seatY: number?, -- seat height above the ground, for cars too low for the default
	sideGlass: VehiclePackages.SideGlass?, -- where the side glass is, so the window lights lie on it
	fixed: { [string]: Color3 }?, -- colors for this model's Fixed_<Name> meshes
}
local STYLES: { [string]: Style } = {
	forge_vanguard = {
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.1,
		rimColor = Color3.fromRGB(24, 24, 26),
		rimMaterial = METAL,
		grillePlain = true,
		plateY = 2.85 * K, -- unscaled model numbers, times the vehicle scale
		plateSize = Vector2.new(0.84, 0.4) * K,
		plateZ = 7.65 * K,
	},
	danton_striker = {
		textured = true,
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.3,
		glassMaterial = PLASTIC,
		rimColor = Color3.fromRGB(24, 24, 26),
		rimMaterial = METAL,
		grillePlain = true,
		plateY = 1.78 * K,
		plateSize = Vector2.new(0.9, 0.45) * K,
		plateZ = 7.65 * K,
		sideGlass = { x = 2.19 * K, y = 3.35 * K, slope = 0.45 }, -- heights above the ground
		seatY = 1.08 * K, -- keeps hair and hats under the roof
		fixed = { Amber = Color3.fromRGB(226, 120, 24), PushBar = Color3.fromRGB(20, 20, 22) },
		-- Sheriff door lettering across both white doors, star toward the front (only for crest = true vehicles)
		crestSpots = {
			{ face = Enum.NormalId.Right, at = Vector3.new(2.84, 2.05, 0.6) * K, size = Vector2.new(5.6, 1.3) * K, lines = {}, kind = "sheriff" },
			{ face = Enum.NormalId.Left, at = Vector3.new(-2.84, 2.05, 0.6) * K, size = Vector2.new(5.6, 1.3) * K, lines = {}, kind = "sheriffL" },
			{ face = Enum.NormalId.Top, at = Vector3.new(0, 4.4, 2.3) * K, size = Vector2.new(2.6, 1.1) * K, lines = {}, kind = "unit" },
			{ face = Enum.NormalId.Back, at = Vector3.new(0, 2.3, 7.75) * K, size = Vector2.new(2.0, 0.36) * K, lines = { "SHERIFF" }, kind = "gold" },
		},
	},
	danton_mesa = {
		textured = true,
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.15,
		glassMaterial = PLASTIC,
		rimColor = Color3.fromRGB(24, 24, 26),
		rimMaterial = METAL,
		grillePlain = true,
		plateY = 3.06 * K,
		plateSize = Vector2.new(0.88, 0.43) * K,
		plateZ = 7.55 * K,
		seatY = 1.9 * K,
		dash = Vector2.new(3.6, -2.6) * K, -- also keeps the computed side window lights off: the model has its own
		lampOff = Color3.fromRGB(150, 152, 156),
		brakeOff = Color3.fromRGB(150, 20, 22),
		fixed = {
			Amber = Color3.fromRGB(226, 120, 24),
			Dark = Color3.fromRGB(5, 5, 6),
			PushBar = Color3.fromRGB(20, 20, 22),
			Seats = Color3.fromRGB(30, 30, 33),
			Screen = Color3.fromRGB(24, 38, 52),
		},
	},
	forge_regent = {
		textured = true,
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.15,
		glassMaterial = PLASTIC,
		rimColor = Color3.fromRGB(24, 24, 26),
		rimMaterial = METAL,
		grillePlain = true,
		plateY = 1.43 * K,
		plateSize = Vector2.new(0.88, 0.43) * K,
		plateZ = 7.9 * K,
		seatY = 1.3 * K, -- a little into the cushion, so heads stay under the roof
		dash = Vector2.new(3.02, -2.33) * K, -- also keeps the computed side window lights off
		lampOff = Color3.fromRGB(150, 152, 156),
		brakeOff = Color3.fromRGB(150, 20, 22),
		fixed = {
			Amber = Color3.fromRGB(226, 120, 24),
			Dark = Color3.fromRGB(5, 5, 6),
			PushBar = Color3.fromRGB(20, 20, 22),
			Seats = Color3.fromRGB(30, 30, 33),
			Screen = Color3.fromRGB(24, 38, 52),
		},
	},
	forge_medix = {
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.3,
		glassMaterial = PLASTIC,
		grillePlain = true,
		lampClear = true,
		rearTrack = 2.721 * K,
		-- Black and blue livery with a ghosted star (Kendrick, 2026-12-15). Spots come from the modeler's clear areas.
		county = {
			{ face = Enum.NormalId.Right, at = Vector3.new(3.6, 6.08, 6.43) * K, size = Vector2.new(4.9, 1.7) * K, lines = { "OCEAN COUNTY", "EMS" }, kind = "title" },
			{ face = Enum.NormalId.Left, at = Vector3.new(-3.6, 6.08, 6.43) * K, size = Vector2.new(4.9, 1.7) * K, lines = { "OCEAN COUNTY", "EMS" }, kind = "title" },
			{ face = Enum.NormalId.Right, at = Vector3.new(3.6, 3.7, 6.75) * K, size = Vector2.new(2.1, 0.42) * K, lines = { "PARAMEDIC" }, kind = "white" },
			{ face = Enum.NormalId.Left, at = Vector3.new(-3.6, 3.7, 6.75) * K, size = Vector2.new(2.1, 0.42) * K, lines = { "PARAMEDIC" }, kind = "white" },
			{ face = Enum.NormalId.Right, at = Vector3.new(3.0, 3.32, -3.55) * K, size = Vector2.new(1.25, 1.25) * K, lines = {}, kind = "crest" },
			{ face = Enum.NormalId.Left, at = Vector3.new(-3.0, 3.32, -3.55) * K, size = Vector2.new(1.25, 1.25) * K, lines = {}, kind = "crest" },
			{ face = Enum.NormalId.Back, at = Vector3.new(0, 2.95, 11.24) * K, size = Vector2.new(2.9, 0.62) * K, lines = { "OCEAN COUNTY", "EMERGENCY MEDICAL SERVICES" }, kind = "lines" },
		},
		dash = Vector2.new(4.15, -5) * K,
		seatY = 2.5 * K,
		plateY = 1.61 * K,
		plateSize = Vector2.new(0.9, 0.45) * K,
		plateZ = 11.2 * K,
		fixed = {
			Pinstripe = Color3.fromRGB(16, 17, 19),
			ChevronGrey = Color3.fromRGB(138, 141, 146),
			Ghost = Color3.fromRGB(44, 46, 51),
			Frost = Color3.fromRGB(188, 194, 197),
			AmberLens = Color3.fromRGB(225, 129, 25),
		},
	},
	keystone_guardian = {
		glassColor = Color3.fromRGB(12, 14, 16),
		glassTransparency = 0.3,
		glassMaterial = PLASTIC,
		grillePlain = true,
		lampClear = true,
		rearTrack = 2.603 * K,
		dash = Vector2.new(5.75, -10.7) * K,
		seatY = 4 * K,
		plateY = 1.42 * K,
		plateSize = Vector2.new(0.971, 0.485) * K,
		plateZ = 13.97 * K,
		fixed = {
			Gold = Color3.fromRGB(206, 162, 69),
			Chevron = Color3.fromRGB(206, 237, 48),
			Hose = Color3.fromRGB(231, 191, 48),
			HoseRed = Color3.fromRGB(188, 48, 48),
			HoseGrey = Color3.fromRGB(184, 182, 175),
			Panel = Color3.fromRGB(36, 36, 39),
			PanelGrey = Color3.fromRGB(105, 106, 111),
			Gauge = Color3.fromRGB(234, 235, 231),
			TagRed = Color3.fromRGB(196, 39, 39),
			TagBlue = Color3.fromRGB(48, 97, 188),
			TagGreen = Color3.fromRGB(39, 144, 89),
			TagYellow = Color3.fromRGB(231, 196, 39),
			Amber = Color3.fromRGB(225, 129, 25),
			Canvas = Color3.fromRGB(206, 188, 124),
			Screen = Color3.fromRGB(39, 89, 111),
		},
	},
}

local warned: { [string]: boolean } = {}

-- Blender makes names unique in the combined FBX ("Paint.003"), so match on the name without that suffix
local function baseName(name: string): string
	return (string.gsub(name, "%.%d+$", ""))
end

local function findMesh(root: Instance, name: string): MeshPart?
	for _, d in root:GetDescendants() do
		if d:IsA("MeshPart") and baseName(d.Name) == name then
			return d
		end
	end
	return nil
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

-- Color and material for a mesh. SurfaceAppearance children (FBX imports can add them) would override Color, so they go,
-- unless dress() marked the part Textured (style.textured): then the maps stay. Paint and rim maps are near-white and take the
-- paint color as a tint; everything else has its own colors baked in.
local function setLook(part: MeshPart, color: Color3, material: Enum.Material)
	local maps = part:FindFirstChildOfClass("SurfaceAppearance")
	if maps and part:GetAttribute("Textured") then
		maps.Color = if part.Name == "Paint" or part.Name == "WheelRim" then color else Color3.new(1, 1, 1)
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		return
	end
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	part.Color = color
	part.Material = material
end

-- VehicleModels holds true-size numbers. Everything else reads them through here, scaled once by Vehicles.SCALE
-- (every length; not dualRear, name or liveries). Cached and frozen so nothing scales twice.
local scaledCache: { [string]: ModelMeta } = {}
local function scaledMeta(id: string): ModelMeta?
	local cached = scaledCache[id]
	if cached then
		return cached
	end
	local m = VehicleModels[id]
	if not m then
		return nil
	end
	local rows = {}
	for i, z in m.seatRowsZ do
		rows[i] = z * K
	end
	local out: ModelMeta = {
		name = m.name,
		length = m.length * K,
		width = m.width * K,
		height = m.height * K,
		frontAxleZ = m.frontAxleZ * K,
		rearAxleZ = m.rearAxleZ * K,
		trackHalf = m.trackHalf * K,
		wheelRadius = m.wheelRadius * K,
		wheelWidth = m.wheelWidth * K,
		frontZ = m.frontZ * K,
		rearZ = m.rearZ * K,
		seatRowsZ = table.freeze(rows),
		roofY = if m.roofY then m.roofY * K else nil,
		lightbarZ = if m.lightbarZ then m.lightbarZ * K else nil,
		dualRear = m.dualRear,
		liveries = m.liveries,
	}
	table.freeze(out)
	scaledCache[id] = out
	return out
end

-- Mesh + metadata (scaled) for this config, or nil (use the code-built car). The template must be a Model
-- with MarkFront and MarkRear meshes, otherwise it is ignored with a one-time warning.
function Dressing.lookup(config: Vehicles.VehicleConfig): (ModelMeta?, Model?)
	local id = config.model
	if not id then
		return nil, nil
	end
	local meta = scaledMeta(id)
	local folder = ServerStorage:FindFirstChild("VehicleModels")
	local template = folder and folder:FindFirstChild(id)
	if not meta or not template then
		return nil, nil
	end
	if not template:IsA("Model") or not findMesh(template, "MarkFront") or not findMesh(template, "MarkRear") then
		if not warned[id] then
			warned[id] = true
			warn(`[VehicleDressing] {id} needs to be a Model with MarkFront and MarkRear meshes; using the code-built car`)
		end
		return nil, nil
	end
	return meta, template
end

-- Plate size, height and z (in chassis space) for a mesh car, or nil to use the default plate
function Dressing.plateFit(config: Vehicles.VehicleConfig, groundY: number): (Vector3?, number?, number?)
	local style = STYLES[config.model or ""]
	if style and style.plateSize and style.plateY then
		return Vector3.new(style.plateSize.X, style.plateSize.Y, 0.1 * K), groundY + style.plateY, style.plateZ
	end
	return nil, nil, nil
end

-- Seat height above the ground (scaled)
function Dressing.seatHeight(config: Vehicles.VehicleConfig): number
	local style = STYLES[config.model or ""]
	return if style and style.seatY then style.seatY else 1.7 * K
end

function Dressing.chassisSize(meta: ModelMeta): Vector3
	return Vector3.new(meta.trackHalf * 2 - meta.wheelWidth - 0.4 * K, K, meta.length * 0.85) -- thickness K keeps volume x K^3
end

-- Where the physics wheels go: x = +-trackHalf, front axle first
function Dressing.wheelAxles(meta: ModelMeta): { number }
	return { meta.frontAxleZ, meta.rearAxleZ }
end


-- A small invisible part (holds a Light), welded to the chassis
local function lightPart(model: Model, chassis: BasePart, at: CFrame, name: string, offset: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.new(0.6, 0.4, 0.4) * K
	part.CFrame = at * CFrame.new(offset)
	part.Transparency = 1
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.Parent = model
	weld(chassis, part)
	return part
end

local function spot(parent: Part, range: number, brightness: number, angle: number, color: Color3?): SpotLight
	local light = Instance.new("SpotLight")
	light.Name = "Beam"
	light.Face = Enum.NormalId.Front
	light.Range = range
	light.Brightness = brightness
	light.Angle = angle
	light.Color = color or Color3.new(1, 1, 1)
	light.Enabled = false -- VehicleLights turns them on
	light.Parent = parent
	return light
end

-- The few real Light objects a car has: two headlight SpotLights, and for emergency vehicles two scene
-- floods, one spotlight and one red and one blue glow. All start off; the client lights them.
-- Used by both mesh cars and code-built cars. The lamps themselves are the HeadLight / SignalFL ... parts.
function Dressing.addLightRig(model: Model, chassis: BasePart, at: CFrame, rig: Rig, config: Vehicles.VehicleConfig)
	local names = VehicleLighting.PART
	local low = VehicleLighting.BEAM[1]
	for _, side in { -1, 1 } do
		local head = lightPart(model, chassis, at, names.headBeam, Vector3.new(side * rig.headX, rig.headY, rig.headZ))
		spot(head, low.range, low.brightness, low.angle)
	end
	if not config.lightbar then
		return
	end
	for _, side in { -1, 1 } do
		local flood = lightPart(model, chassis, at, names.sceneBeam, Vector3.new(side * rig.headX * 0.8, rig.roofY, rig.frontZ + 1.5 * K))
		spot(flood, 95, 2, 88, LC.sceneOn)
	end
	local lamp = lightPart(model, chassis, at, names.spotBeam, Vector3.new(-rig.headX * 0.75, rig.roofY, rig.frontZ + K))
	spot(lamp, 160, 5, 22, LC.sceneOn)
	for _, red in { true, false } do
		local color = if red then LC.redOn else (config.altLight or LC.blueOn)
		local glowPart = lightPart(model, chassis, at, if red then names.glowRed else names.glowBlue, Vector3.new((if red then -1 else 1) * (rig.headX * 0.4 + 1.5 * K), rig.roofY + 2.2 * K, rig.roofZ))
		local glow = Instance.new("PointLight")
		glow.Name = "Glow"
		glow.Color = color
		glow.Range = 30 -- up and out from the bar and weak, so it washes the street instead of painting the car
		glow.Brightness = 0.2
		glow.Enabled = false
		glow.Parent = glowPart
	end
end

-- A weak white light for the reverse lamp (one per car; the client switches it)
function Dressing.addReverseGlow(lamp: BasePart)
	if lamp:FindFirstChild("ReverseGlow") then
		return
	end
	local glow = Instance.new("PointLight")
	glow.Name = "ReverseGlow"
	glow.Color = Color3.fromRGB(235, 240, 255)
	glow.Range = 9
	glow.Brightness = 0.9
	glow.Enabled = false
	glow.Parent = lamp
end

-- A thin invisible part carrying the livery text, over a decal panel mesh
local function makeDecal(model: Model, chassis: BasePart, panel: MeshPart, at: CFrame, face: Enum.NormalId, text: string, color: Color3, emblem: string?, accent: Color3?)
	local rel = at:ToObjectSpace(panel.CFrame)
	local r, u, l = rel.RightVector, rel.UpVector, rel.LookVector
	local s = panel.Size
	-- Axis-aligned bounding size of the panel in chassis space
	local size = Vector3.new(
		math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z,
		math.abs(r.Y) * s.X + math.abs(u.Y) * s.Y + math.abs(l.Y) * s.Z,
		math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z
	)
	local thin = 0.2 * K
	if face == Enum.NormalId.Right or face == Enum.NormalId.Left then
		size = Vector3.new(math.clamp(size.X, 0.05 * K, thin), size.Y, size.Z)
	elseif face == Enum.NormalId.Back then
		size = Vector3.new(size.X, size.Y, math.clamp(size.Z, 0.05 * K, thin))
	else
		size = Vector3.new(size.X, math.clamp(size.Y, 0.05 * K, thin), size.Z)
	end

	local part = Instance.new("Part")
	part.Name = "Decal_" .. panel.Name
	part.Size = size
	part.CFrame = at * CFrame.new(rel.Position)
	part.Transparency = 1
	part.CanCollide = false
	part.CanTouch = false
	part.Massless = true
	part.Parent = model
	weld(chassis, part)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "DecalGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Parent = part
	VehiclePackages.fillDecal(gui, text, color, emblem, accent) -- text, plus the GPD shield when the package has one
end

-- Aligns, restyles and welds the mesh onto the chassis. Also adds the invisible Body collision proxy
-- and the light rig. Call after the chassis exists and before wheels are visualised.
-- config is the package-adjusted config (VehiclePackages.effective); look / opts say which light groups exist.
function Dressing.dress(model: Model, chassis: BasePart, config: Vehicles.VehicleConfig, meta: ModelMeta, template: Model, at: CFrame, look: VehiclePackages.Look?, opts: VehiclePackages.Options?): Dressed
	local groundY = WHEEL_Y - meta.wheelRadius
	local style: Style = STYLES[config.model or ""] or {}
	local headLamps: { Vector3 } = {} -- HeadLight centers in chassis space, for the beams
	local clone = template:Clone()
	for _, d in clone:GetDescendants() do
		if d:IsA("MeshPart") then
			d.Name = baseName(d.Name)
			if style.textured and d:FindFirstChildOfClass("SurfaceAppearance") then
				d:SetAttribute("Textured", true)
			end
		end
	end

	-- Align: scale to the (already Vehicles.SCALE-d) meta length, which is also how the mesh gets 4/3 bigger, then rotate/move so the markers land on frontZ / rearZ
	local markFront = findMesh(clone, "MarkFront")
	local markRear = findMesh(clone, "MarkRear")
	assert(markFront and markRear, "VehicleDressing: markers missing")
	local dist = (markFront.Position - markRear.Position).Magnitude
	if dist > 0 and math.abs(dist - meta.length) / meta.length > 0.02 then
		clone:ScaleTo(clone:GetScale() * meta.length / dist)
	end
	local front, rear = markFront.Position, markRear.Position
	local mid = (front + rear) / 2
	local current = CFrame.lookAt(mid, mid + (front - rear).Unit)
	local target = at * CFrame.new(0, groundY, (meta.frontZ + meta.rearZ) / 2)
	clone:PivotTo(target * current:Inverse() * clone:GetPivot())
	markFront:Destroy()
	markRear:Destroy()

	-- Wheel templates: remember their rotation in the aligned frame, then take them out of the clone
	local tire = findMesh(clone, "Wheel")
	local rim = findMesh(clone, "WheelRim")
	local hub = findMesh(clone, "WheelHub")
	local rearWheels: { { part: MeshPart, name: string, rot: CFrame } } = {}
	local rearNames: { [string]: string } = { WheelRear = "WheelVisual", WheelRimRear = "RimVisual", WheelHubRear = "HubVisual" }
	for source, visualName in rearNames do
		local part = findMesh(clone, source)
		if part then
			local isTire = source == "WheelRear"
			local color = if isTire then Color3.fromRGB(25, 25, 27) elseif source == "WheelHubRear" then CHROME else style.rimColor or Color3.fromRGB(170, 170, 175)
			setLook(part, color, if isTire then PLASTIC elseif source == "WheelHubRear" then METAL else style.rimMaterial or METAL)
			table.insert(rearWheels, { part = part, name = visualName, rot = target:ToObjectSpace(part.CFrame).Rotation })
			part.Parent = nil
		end
	end
	local tireRot = CFrame.identity
	local rimRot = CFrame.identity
	local hubRot = CFrame.identity
	if tire then
		tireRot = target:ToObjectSpace(tire.CFrame).Rotation
		setLook(tire, Color3.fromRGB(25, 25, 27), PLASTIC)
		tire.Parent = nil
	end
	if rim then
		rimRot = target:ToObjectSpace(rim.CFrame).Rotation
		setLook(rim, style.rimColor or Color3.fromRGB(170, 170, 175), style.rimMaterial or METAL)
		rim.Parent = nil
	end
	if hub then
		hubRot = target:ToObjectSpace(hub.CFrame).Rotation
		setLook(hub, CHROME, METAL)
		hub.Parent = nil
	end

	local decalPanels: { MeshPart } = {}
	local meshes: { MeshPart } = {}
	for _, d in clone:GetDescendants() do
		if d:IsA("MeshPart") then
			table.insert(meshes, d)
		end
	end

	local accent = config.accent or Color3.fromRGB(25, 25, 28)
	local printed = false -- the livery is printed on the mesh, so no lettering panels over it
	local barOn = opts == nil or opts.bar ~= false
	for _, part in meshes do
		local name = part.Name
		-- Bar_<Name> is the roof bar's shell: gone on Unmarked and Slicktop, otherwise an ordinary <Name>
		if string.sub(name, 1, 4) == "Bar_" then
			if not barOn then
				part:Destroy()
				continue
			end
			name = string.sub(name, 5)
			part.Name = name
		end
		if FACE_BY_PANEL[name] then
			table.insert(decalPanels, part)
			continue
		end
		if name == "Wheel" or name == "WheelRim" or name == "WheelHub" then
			part:Destroy() -- spare copies
			continue
		end
		if string.sub(name, 1, 11) == "LiveryTrim_" then
			if string.sub(name, 12) ~= config.livery then
				part:Destroy()
				continue
			end
			part.Name = "Trim"
			setLook(part, config.trim or Color3.fromRGB(212, 175, 55), PLASTIC)
		elseif string.sub(name, 1, 7) == "Livery_" then
			if string.match(name, "^Livery_(%w+)") ~= config.livery then -- Livery_sheriff, Livery_sheriff_Rear
				part:Destroy()
				continue
			end
			part.Name = "Accent"
			printed = printed or part:GetAttribute("Textured") == true
			setLook(part, accent, PLASTIC)
		elseif name == "Paint" then
			setLook(part, config.color, PLASTIC)
		elseif name == "Glass" then
			setLook(part, style.glassColor or Color3.fromRGB(40, 55, 70), style.glassMaterial or Enum.Material.Glass)
			part.Transparency = style.glassTransparency or 0.35
		elseif string.sub(name, 1, 6) == "Fixed_" then
			local fixed = style.fixed and style.fixed[string.sub(name, 7)]
			setLook(part, fixed or Color3.fromRGB(60, 60, 62), PLASTIC)
		elseif name == "LampGlass" or name == "BarGlass" then -- clear covers. Glass hides see-through lamps behind it, so flashing lamps get plastic covers
			setLook(part, if name == "LampGlass" then Color3.fromRGB(70, 75, 80) else Color3.fromRGB(210, 215, 220), if name == "LampGlass" then Enum.Material.Glass else PLASTIC)
			part.Transparency = if name == "LampGlass" then 0.7 else 0.88
			if name == "LampGlass" and style.lampClear then
				setLook(part, Color3.fromRGB(235, 240, 245), PLASTIC)
				part.Transparency = 0.88
			end
			part.CastShadow = false
		elseif name == "Trim" then
			setLook(part, Color3.fromRGB(22, 22, 24), PLASTIC)
		elseif name == "Plate" then -- diamond plate
			setLook(part, Color3.fromRGB(168, 171, 176), Enum.Material.DiamondPlate)
			part.Name = "TreadPlate" -- "Plate" is the license plate
		elseif name == "Chrome" or name == "Silver" then
			setLook(part, if name == "Chrome" then Color3.fromRGB(190, 190, 195) else Color3.fromRGB(176, 179, 186), METAL)
		elseif name == "SilverDark" then
			setLook(part, Color3.fromRGB(115, 115, 118), METAL)
		elseif name == "MirrorGlass" then
			setLook(part, CHROME, METAL)
		elseif name == "Gloss" then
			setLook(part, Color3.fromRGB(14, 14, 17), PLASTIC)
		elseif name == "Interior" then
			setLook(part, Color3.fromRGB(30, 30, 34), PLASTIC)
		elseif name == "LampHousing" then
			setLook(part, Color3.fromRGB(24, 24, 28), PLASTIC)
		elseif name == "Reflector" then
			setLook(part, Color3.fromRGB(190, 28, 32), PLASTIC)
			part.Reflectance = 0.15
		elseif name == "TailLens" then
			setLook(part, Color3.fromRGB(150, 18, 24), Enum.Material.Glass)
			part.Transparency = 0.35
		elseif name == "Grille" then
			-- The one mesh that keeps its SurfaceAppearance. Without one it gets a plain dark look.
			if style.grillePlain then
				setLook(part, Color3.fromRGB(14, 14, 15), PLASTIC)
			elseif not part:FindFirstChildOfClass("SurfaceAppearance") then
				part.Color = Color3.fromRGB(18, 18, 20)
				part.Material = PLASTIC
			end
		elseif name == "HeadLight" then
			table.insert(headLamps, at:ToObjectSpace(part.CFrame).Position)
			setLook(part, style.lampOff or LC.headOff, PLASTIC)
			part:SetAttribute("OffColor", style.lampOff) -- off lamps are plain plastic; VehicleLights makes them Neon when lit
		elseif name == "BrakeL" or name == "BrakeR" or name == "TailLight" then
			setLook(part, style.brakeOff or LC.brakeOff, PLASTIC)
			if style.brakeOff then
				part:SetAttribute("OffColor", style.brakeOff) -- VehicleLights goes back to this color
			end
		elseif name == "SignalFL" or name == "SignalFR" then
			setLook(part, if style.lampClear then LC.signalAmber else LC.signalOff, PLASTIC)
			if style.lampClear then
				part:SetAttribute("Amber", true)
			end
		elseif name == "ReverseLight" then
			setLook(part, LC.reverseOff, PLASTIC)
			Dressing.addReverseGlow(part)
		elseif name == "LightWhite" or name == "SpotLens" then
			setLook(part, style.lampOff or LC.sceneOff, PLASTIC)
			part:SetAttribute("OffColor", style.lampOff)
		elseif name == "LightAmber" then
			setLook(part, Color3.fromRGB(255, 170, 30), NEON)
		else
			local info = VehicleLighting.partInfo(name)
			if info and (info.role == "zone" or info.role == "legacy") then
				-- A group that is switched off (grille option, or the roof bar on Unmarked / Slicktop) has no parts at all
				local group = VehicleLighting.optionOf(info)
				local groupOn = opts == nil or group == nil or group == "rear" or (opts :: any)[group] ~= false
				if not config.lightbar or not groupOn then
					part:Destroy()
					continue
				end
				local color = if info.color == "red" then LC.redOn else (config.altLight or LC.blueOn)
				setLook(part, color, PLASTIC)
				part:SetAttribute("OnColor", color) -- VehicleLights lights and dims the part from this color
				part.Transparency = VehicleLighting.ZONE_OFF_TRANSPARENCY
			end
		end
		-- Flatten under the vehicle model and weld to the chassis
		part.Anchored = false
		part.CanCollide = false
		part.CanTouch = false
		part.Massless = true
		part.Parent = model
		weld(chassis, part)
	end

	-- Livery text
	for _, panel in decalPanels do
		local decal = config.decal
		local face = FACE_BY_PANEL[panel.Name]
		if decal and face and not printed then
			makeDecal(model, chassis, panel, at, face, decal.text, decal.color or config.accent or Color3.new(1, 1, 1), if look then look.emblem else nil, config.accent)
		end
		panel:Destroy()
	end
	clone:Destroy()

	-- County branding, in the livery color
	local marks: { CountyMark } = {}
	for _, mark in style.county or {} :: { CountyMark } do
		table.insert(marks, mark)
	end
	if config.crest then
		for _, spot in style.crestSpots or {} :: { CountyMark } do
			if not printed or spot.kind == "unit" then
				table.insert(marks, spot)
			end
		end
	end
	for _, mark in marks do
		local part = Instance.new("Part")
		part.Name = "CountyMark"
		part.Size = if mark.face == Enum.NormalId.Back
			then Vector3.new(mark.size.X, mark.size.Y, 0.05)
			elseif mark.face == Enum.NormalId.Top then Vector3.new(mark.size.Y, 0.05, mark.size.X)
			else Vector3.new(0.05, mark.size.Y, mark.size.X)
		part.CFrame = at * CFrame.new(mark.at + Vector3.new(0, groundY, 0))
		if mark.face == Enum.NormalId.Top then
			part.CFrame *= CFrame.Angles(0, math.rad(-90), 0) -- roof text reads from behind the car
		end
		part.Transparency = 1
		part.CanCollide = false
		part.CanTouch = false
		part.Massless = true
		part.Parent = model
		weld(chassis, part)
		local gui = Instance.new("SurfaceGui")
		gui.Name = "DecalGui"
		gui.Face = mark.face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		-- Crest ring text needs 150 to stay sharp; big titles need fewer, since scaled text stops at 100 px
		gui.PixelsPerStud = if mark.kind == "title" or mark.kind == "white" then 60 elseif mark.kind == "sheriff" or mark.kind == "sheriffL" or mark.kind == "unit" or mark.kind == "gold" then 40 else 150
		gui.Parent = part
		local w, h = mark.size.X * gui.PixelsPerStud, mark.size.Y * gui.PixelsPerStud
		if mark.kind == "crest" then
			VehiclePackages.countySeal(gui, mark.color or accent, math.min(w, h))
		elseif mark.kind == "sheriff" or mark.kind == "sheriffL" then
			VehiclePackages.fillSheriff(gui, w, h, Color3.fromRGB(0, 40, 85), Color3.fromRGB(212, 175, 55), Color3.fromRGB(0, 98, 155), mark.kind == "sheriffL")
		elseif mark.kind == "unit" or mark.kind == "gold" then
			-- Roof unit number (made up per car, not tied to the owner) or plain gold trunk text
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Text = if mark.kind == "unit" then tostring(math.random(101, 499)) else mark.lines[1]
			label.TextScaled = true
			label.Font = Enum.Font.GothamBlack
			label.TextColor3 = if mark.kind == "unit" then Color3.new(1, 1, 1) else Color3.fromRGB(212, 175, 55)
			label.Parent = gui
			if mark.kind == "gold" then
				local s = Instance.new("UIStroke")
				s.Color = Color3.fromRGB(120, 92, 22)
				s.Thickness = 1
				s.Parent = label
			end
		elseif mark.kind == "title" then
			VehiclePackages.fillTitle(gui, mark.lines[1], mark.lines[2], accent, w, h)
		elseif mark.kind == "white" then
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Text = mark.lines[1]
			label.TextScaled = true
			label.Font = Enum.Font.GothamBlack
			label.TextColor3 = Color3.new(1, 1, 1)
			label.Parent = gui
		else
			VehiclePackages.fillCountyMark(gui, mark.lines, accent, mark.size.Y / mark.size.X, h)
		end
	end

	-- Invisible collision proxy in the lower body (the old "Body" part, so ramming and tow code still work)
	local bodyHeight = meta.height * 0.45
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(meta.width - 0.3 * K, bodyHeight, meta.length - 0.3 * K)
	body.CFrame = at * CFrame.new(0, groundY + meta.wheelRadius * 0.9 + bodyHeight / 2, (meta.frontZ + meta.rearZ) / 2)
	body.Color = config.color
	body.Transparency = 1
	body.CanCollide = true
	body.Massless = true
	body.Parent = model
	weld(chassis, body)

	-- Side window and dash lights have no mesh: they are small parts placed from the model's numbers
	if opts and config.lightbar then
		local belt = groundY + meta.height * 0.55
		local rowA = meta.seatRowsZ[1] or 0
		local rowB = meta.seatRowsZ[2] or rowA + 3 * K
		local glass: VehiclePackages.SideGlass? = nil
		if style.sideGlass then
			glass = { x = style.sideGlass.x, y = groundY + style.sideGlass.y, slope = style.sideGlass.slope }
		end
		local spots = table.clone(opts)
		if style.dash then
			spots.side = false -- truck models bring their own side lamps
		end
		VehiclePackages.addInteriorLights(model, function(p: Part, _collide: boolean)
			p.Massless = true
			p.CanCollide = false
			p.CanTouch = false
			weld(chassis, p)
		end, at, {
			width = meta.width,
			belt = belt,
			roof = groundY + (meta.roofY or meta.height),
			zf = rowA - 1.5 * K,
			zr = rowB + 1.5 * K,
			dashZ = if style.dash then style.dash.Y else rowA - 1.8 * K,
			dashY = if style.dash then groundY + style.dash.X else belt + 0.1 * K,
			sideGlass = glass,
		}, config, spots)
	end

	-- Real lights: headlight beams, and for emergency vehicles scene floods, a spotlight and the red / blue glow
	-- Beams start at the real HeadLight lamps when the mesh has them
	local headX, headY, headZ = meta.width * 0.33, groundY + meta.height * 0.4, meta.frontZ - 0.1 * K
	if #headLamps > 0 then
		local sumX, sumY, minZ = 0, 0, math.huge
		for _, p in headLamps do
			sumX += math.abs(p.X)
			sumY += p.Y
			minZ = math.min(minZ, p.Z)
		end
		if sumX / #headLamps > 0.5 * K then
			headX = sumX / #headLamps -- one mesh per lamp; a single mesh holding both keeps the default spacing
		end
		headY = sumY / #headLamps
		headZ = minZ - 0.1 * K
	end
	Dressing.addLightRig(model, chassis, at, {
		headX = headX,
		headY = headY,
		headZ = headZ,
		roofY = groundY + (meta.roofY or meta.height),
		roofZ = meta.lightbarZ or 0,
		frontZ = meta.frontZ,
	}, config)

	return { groundY = groundY, tire = tire, rim = rim, hub = hub, tireRot = tireRot, rimRot = rimRot, hubRot = hubRot, rear = rearWheels, rearTrack = style.rearTrack }
end

-- Visual tires and rims on the physics wheels (they spin with them); the physics wheels turn invisible.
-- Call once all four wheels exist. Dual rear wheels get an extra visual pair inboard.
function Dressing.addWheelVisuals(model: Model, dressed: Dressed, meta: ModelMeta, at: CFrame, wheels: { WheelSpec })
	local tire, rim, hub = dressed.tire, dressed.rim, dressed.hub
	local function visual(source: MeshPart?, name: string, rot: CFrame, position: Vector3, side: number, holder: BasePart)
		if not source then
			return
		end
		local flip = if side < 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity
		local v = source:Clone()
		v.Name = name
		v.CFrame = at * CFrame.new(position) * flip * rot
		v.Anchored = false
		v.CanCollide = false
		v.CanTouch = false
		v.Massless = true
		v.Parent = model
		weld(holder, v)
	end

	for _, w in wheels do
		if w.rear and #dressed.rear > 0 then
			local x = if dressed.rearTrack then w.side * dressed.rearTrack else w.position.X
			for _, piece in dressed.rear do
				visual(piece.part, piece.name, piece.rot, Vector3.new(x, w.position.Y, w.position.Z), w.side, w.part)
			end
			w.part.Transparency = 1
			continue
		end
		local positions = { w.position }
		if meta.dualRear and w.rear then
			table.insert(positions, w.position - Vector3.new(w.side * (meta.wheelWidth + 0.05 * K), 0, 0))
		end
		for _, p in positions do
			visual(tire, "WheelVisual", dressed.tireRot, p, w.side, w.part)
			visual(rim, "RimVisual", dressed.rimRot, p, w.side, w.part)
			visual(hub, "HubVisual", dressed.hubRot, p, w.side, w.part)
		end
		if tire then
			w.part.Transparency = 1
		end
	end
	if tire then
		tire:Destroy()
	end
	if rim then
		rim:Destroy()
	end
	if hub then
		hub:Destroy()
	end
	for _, piece in dressed.rear do
		piece.part:Destroy()
	end
end

return Dressing
