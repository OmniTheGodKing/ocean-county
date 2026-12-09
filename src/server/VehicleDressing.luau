--!strict
-- Puts a Blender vehicle mesh (ServerStorage.VehicleModels.<id>) on a physics car built by VehicleService.
-- Pure helpers: VehicleService.build() makes the chassis, wheels, seats and plate, and calls these
-- when lookup() finds both the mesh and its metadata. No mesh = lookup returns nil = old code-built car.
-- Chassis space: front is -Z, right is +X, chassis center is y 0, wheel centers sit at y -0.3.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local VehicleModels = require(ReplicatedStorage.Shared.VehicleModels)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

type ModelMeta = VehicleModels.ModelMeta

export type WheelSpec = { part: BasePart, position: Vector3, side: number, rear: boolean }
export type Dressed = {
	groundY: number, -- ground plane in chassis space
	tire: MeshPart?, -- template tire / rim (out of the model, cloned per wheel by addWheelVisuals)
	rim: MeshPart?,
	tireRot: CFrame, -- their rotation relative to the aligned vehicle frame
	rimRot: CFrame,
}

local Dressing = {}

local WHEEL_Y = -0.3 -- wheel centers in chassis space (same as the code-built cars)
local NEON = Enum.Material.Neon
local PLASTIC = Enum.Material.SmoothPlastic

local FACE_BY_PANEL: { [string]: Enum.NormalId } = {
	DecalDoorR = Enum.NormalId.Right,
	DecalDoorL = Enum.NormalId.Left,
	DecalRear = Enum.NormalId.Back,
	DecalHood = Enum.NormalId.Top,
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

-- Color and material for a mesh. SurfaceAppearance children (FBX imports can add them) would override Color.
local function setLook(part: MeshPart, color: Color3, material: Enum.Material)
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	part.Color = color
	part.Material = material
end

-- Mesh + metadata for this config, or nil (use the code-built car). The template must be a Model
-- with MarkFront and MarkRear meshes, otherwise it is ignored with a one-time warning.
function Dressing.lookup(config: Vehicles.VehicleConfig): (ModelMeta?, Model?)
	local id = config.model
	if not id then
		return nil, nil
	end
	local meta = VehicleModels[id]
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

function Dressing.chassisSize(meta: ModelMeta): Vector3
	return Vector3.new(meta.trackHalf * 2 - meta.wheelWidth - 0.4, 1, meta.length * 0.85)
end

-- Where the physics wheels go: x = +-trackHalf, front axle first
function Dressing.wheelAxles(meta: ModelMeta): { number }
	return { meta.frontAxleZ, meta.rearAxleZ }
end


-- A thin invisible part carrying the livery text, over a decal panel mesh
local function makeDecal(model: Model, chassis: BasePart, panel: MeshPart, at: CFrame, face: Enum.NormalId, text: string, color: Color3)
	local rel = at:ToObjectSpace(panel.CFrame)
	local r, u, l = rel.RightVector, rel.UpVector, rel.LookVector
	local s = panel.Size
	-- Axis-aligned bounding size of the panel in chassis space
	local size = Vector3.new(
		math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z,
		math.abs(r.Y) * s.X + math.abs(u.Y) * s.Y + math.abs(l.Y) * s.Z,
		math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z
	)
	local thin = 0.2
	if face == Enum.NormalId.Right or face == Enum.NormalId.Left then
		size = Vector3.new(math.clamp(size.X, 0.05, thin), size.Y, size.Z)
	elseif face == Enum.NormalId.Back then
		size = Vector3.new(size.X, size.Y, math.clamp(size.Z, 0.05, thin))
	else
		size = Vector3.new(size.X, math.clamp(size.Y, 0.05, thin), size.Z)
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
	local label = Instance.new("TextLabel")
	label.Name = "DecalText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color
	label.Parent = gui
end

-- Aligns, restyles and welds the mesh onto the chassis. Also adds the invisible Body collision proxy
-- and the Headlight parts. Call after the chassis exists and before wheels are visualised.
function Dressing.dress(model: Model, chassis: BasePart, config: Vehicles.VehicleConfig, meta: ModelMeta, template: Model, at: CFrame): Dressed
	local groundY = WHEEL_Y - meta.wheelRadius
	local clone = template:Clone()
	for _, d in clone:GetDescendants() do
		if d:IsA("MeshPart") then
			d.Name = baseName(d.Name)
		end
	end

	-- Align: scale if the import units are off, then rotate/move so the markers land on frontZ / rearZ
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
	local tireRot = CFrame.identity
	local rimRot = CFrame.identity
	if tire then
		tireRot = target:ToObjectSpace(tire.CFrame).Rotation
		setLook(tire, Color3.fromRGB(25, 25, 27), PLASTIC)
		tire.Parent = nil
	end
	if rim then
		rimRot = target:ToObjectSpace(rim.CFrame).Rotation
		setLook(rim, Color3.fromRGB(170, 170, 175), Enum.Material.Metal)
		rim.Parent = nil
	end

	local decalPanels: { MeshPart } = {}
	local meshes: { MeshPart } = {}
	for _, d in clone:GetDescendants() do
		if d:IsA("MeshPart") then
			table.insert(meshes, d)
		end
	end

	local accent = config.accent or Color3.fromRGB(25, 25, 28)
	for _, part in meshes do
		local name = part.Name
		if FACE_BY_PANEL[name] then
			table.insert(decalPanels, part)
			continue
		end
		if name == "Wheel" or name == "WheelRim" then
			part:Destroy() -- spare copies
			continue
		end
		if string.sub(name, 1, 7) == "Livery_" then
			if string.sub(name, 8) ~= config.livery then
				part:Destroy()
				continue
			end
			part.Name = "Accent"
			setLook(part, accent, PLASTIC)
		elseif name == "Paint" then
			setLook(part, config.color, PLASTIC)
		elseif name == "Glass" then
			setLook(part, Color3.fromRGB(40, 55, 70), Enum.Material.Glass)
			part.Transparency = 0.35
		elseif name == "Trim" then
			setLook(part, Color3.fromRGB(22, 22, 24), PLASTIC)
		elseif name == "Chrome" then
			setLook(part, Color3.fromRGB(190, 190, 195), Enum.Material.Metal)
		elseif name == "Interior" then
			setLook(part, Color3.fromRGB(30, 30, 34), PLASTIC)
		elseif name == "HeadLight" then
			setLook(part, Color3.fromRGB(255, 250, 230), NEON)
		elseif name == "TailLight" then
			setLook(part, Color3.fromRGB(200, 20, 20), NEON)
		elseif name == "LightWhite" then
			setLook(part, Color3.fromRGB(255, 255, 255), NEON)
		elseif name == "LightAmber" then
			setLook(part, Color3.fromRGB(255, 170, 30), NEON)
		elseif name == "LightRed" or name == "LightBlue" then
			if not config.lightbar then
				part:Destroy()
				continue
			end
			local color = if name == "LightRed" then Color3.fromRGB(255, 30, 30) else (config.altLight or Color3.fromRGB(30, 80, 255))
			setLook(part, color, NEON)
			part.Transparency = 0.6 -- VehicleController makes them flash
			local glow = Instance.new("PointLight")
			glow.Color = color
			glow.Range = 24
			glow.Brightness = 4
			glow.Enabled = false
			glow.Parent = part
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
		if decal and face then
			makeDecal(model, chassis, panel, at, face, decal.text, decal.color or config.accent or Color3.new(1, 1, 1))
		end
		panel:Destroy()
	end
	clone:Destroy()

	-- Invisible collision proxy in the lower body (the old "Body" part, so ramming and tow code still work)
	local bodyHeight = meta.height * 0.45
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(meta.width - 0.3, bodyHeight, meta.length - 0.3)
	body.CFrame = at * CFrame.new(0, groundY + meta.wheelRadius * 0.9 + bodyHeight / 2, (meta.frontZ + meta.rearZ) / 2)
	body.Color = config.color
	body.Transparency = 1
	body.CanCollide = true
	body.Massless = true
	body.Parent = model
	weld(chassis, body)

	-- Headlight beams from invisible parts at the front
	for _, side in { -1, 1 } do
		local head = Instance.new("Part")
		head.Name = "Headlight"
		head.Size = Vector3.new(1.4, 0.6, 0.2)
		head.CFrame = at * CFrame.new(side * meta.width * 0.33, groundY + meta.height * 0.4, meta.frontZ - 0.1)
		head.Transparency = 1
		head.CanCollide = false
		head.Massless = true
		head.Parent = model
		weld(chassis, head)
		local beam = Instance.new("SpotLight")
		beam.Face = Enum.NormalId.Front
		beam.Range = 60
		beam.Angle = 70
		beam.Brightness = 3
		beam.Parent = head
	end

	return { groundY = groundY, tire = tire, rim = rim, tireRot = tireRot, rimRot = rimRot }
end

-- Visual tires and rims on the physics wheels (they spin with them); the physics wheels turn invisible.
-- Call once all four wheels exist. Dual rear wheels get an extra visual pair inboard.
function Dressing.addWheelVisuals(model: Model, dressed: Dressed, meta: ModelMeta, at: CFrame, wheels: { WheelSpec })
	local tire, rim = dressed.tire, dressed.rim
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
		local positions = { w.position }
		if meta.dualRear and w.rear then
			table.insert(positions, w.position - Vector3.new(w.side * (meta.wheelWidth + 0.05), 0, 0))
		end
		for _, p in positions do
			visual(tire, "WheelVisual", dressed.tireRot, p, w.side, w.part)
			visual(rim, "RimVisual", dressed.rimRot, p, w.side, w.part)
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
end

return Dressing
