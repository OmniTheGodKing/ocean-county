--!strict
-- Spawns, builds and manages vehicles. Cars are built from parts in code (no models needed):
-- a chassis, four motor-driven wheels, servo steering on the front, seats with F prompts.
-- The driver's client does the actual driving (VehicleController); the server owns everything else.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local RateLimit = require(script.Parent.RateLimit)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)
local SirenConfig = require(ReplicatedStorage.Shared.Siren)
local Customization = require(ReplicatedStorage.Shared.Customization)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Registration = require(ReplicatedStorage.Shared.Registration)
local Util = require(ReplicatedStorage.Shared.Util)
local VehicleLighting = require(ReplicatedStorage.Shared.VehicleLighting)
local VehicleDressing = require(script.Parent.VehicleDressing)

local remotes = ReplicatedStorage.Remotes
local vehicleAction = remotes.VehicleAction :: RemoteEvent
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

type Shape = {
	L: number, -- length
	W: number, -- width
	bodyH: number,
	cabH: number,
	cabL: number,
	cabZ: number, -- cabin center, negative = toward the front
	wheelR: number,
	box: number?, -- height of a cargo box behind the cab
}

-- True-size numbers; SHAPES below is the same table times Vehicles.SCALE (the only thing the rest of the file reads)
local BASE_SHAPES: { [string]: Shape } = {
	sedan = { L = 13, W = 6.4, bodyH = 2.2, cabH = 1.8, cabL = 6.5, cabZ = 0.6, wheelR = 1.4 },
	suv = { L = 14, W = 6.8, bodyH = 3, cabH = 2.4, cabL = 9, cabZ = 1.5, wheelR = 1.6 },
	pickup = { L = 15, W = 6.8, bodyH = 2.8, cabH = 2.4, cabL = 5, cabZ = -1.5, wheelR = 1.6 },
	sports = { L = 12.5, W = 6.4, bodyH = 1.7, cabH = 1.4, cabL = 5, cabZ = 0.8, wheelR = 1.3 },
	box = { L = 20, W = 7.4, bodyH = 3, cabH = 2.6, cabL = 4.5, cabZ = -6.5, wheelR = 1.7, box = 8 },
	engine = { L = 24, W = 7.6, bodyH = 4, cabH = 3, cabL = 6, cabZ = -8, wheelR = 1.8, box = 5 },
	bus = { L = 30, W = 8, bodyH = 3, cabH = 5, cabL = 29, cabZ = 0, wheelR = 1.8 },
}

local K = Vehicles.SCALE
local SHAPES: { [string]: Shape } = {}
for id, b in BASE_SHAPES do
	SHAPES[id] = {
		L = b.L * K, W = b.W * K, bodyH = b.bodyH * K, cabH = b.cabH * K, cabL = b.cabL * K, cabZ = b.cabZ * K,
		wheelR = b.wheelR * K, box = if b.box then b.box * K else nil,
	}
end

local VehicleService = {}

local BODY_GROUP = "VehicleBody"
local WHEEL_GROUP = "VehicleWheel"

local owned: { [Player]: Model } = {}
-- Fuel and health survive despawn / respawn for the rest of the session, so spawning a fresh
-- car isn't a free repair or refill. Not saved to the profile (resets when the player leaves).
local condition: { [Player]: { [string]: { fuel: number, health: number } } } = {}
local usedPlates: { [string]: boolean } = {}
-- Registered owner of each spawned vehicle. Server-only on purpose: instance attributes (and model
-- names) replicate to every client, which would let an exploiter map plates to owners without the MDT.
-- The owner's own client never needs it: V menu actions act on owned[player] server-side.
type OwnerRecord = { player: Player, userId: number, name: string }
local ownerRecords: { [Model]: OwnerRecord } = setmetatable({}, { __mode = "k" }) :: any
-- Vehicle record id (in the owner's profile) of each spawned personal car. Server-only for the same reason.
-- Job and agency vehicles have no record and aren't in here.
local recordIds: { [Model]: string } = setmetatable({}, { __mode = "k" }) :: any
-- Set by CuffService (it requires this module, so it can't be required back): true while escorted
VehicleService.isEscorted = nil :: ((Player) -> boolean)?
-- Set by KeyService (it requires this module): true if the player holds keys to this spawned car
VehicleService.hasKey = nil :: ((Player, Model) -> boolean)?

-- Helpers ------------------------------------------------------------------

local teamIdOf = Util.teamIdOf

local isLaw = Util.isLaw

local rootOf = Util.rootOf

-- A random plate no spawned vehicle is wearing, claimed right away
local function newPlate(): string
	for _ = 1, 50 do
		local plate = Registration.newPlate()
		if not usedPlates[plate] then
			usedPlates[plate] = true
			return plate
		end
	end
	local fallback = "OC" .. math.random(10000, 99999)
	usedPlates[fallback] = true
	return fallback
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

-- Wheel radius of the car this config builds (mesh or code-built, already scaled)
local function wheelRadiusOf(config: Vehicles.VehicleConfig): number
	local meta = VehicleDressing.lookup(config)
	return if meta then meta.wheelRadius else SHAPES[config.body].wheelR
end

-- Chassis center height above a pad when a car is placed (it drops the last bit)
local function spawnLift(config: Vehicles.VehicleConfig): number
	return wheelRadiusOf(config) + 1.5 * K
end

-- Torques are tuned at true size. Force = torque / wheel radius, so x K keeps acceleration in studs/s^2.
local PARK_TORQUE = 8000 * K -- parked: handbrake

-- Building -------------------------------------------------------------------

local function build(config: Vehicles.VehicleConfig, owner: Player, at: CFrame, plateText: string): Model
	local s = SHAPES[config.body]
	-- Blender mesh + metadata, or nil: then the old code-built car is made, exactly as before
	local meta, template = VehicleDressing.lookup(config)
	local model = Instance.new("Model")
	model.Name = config.name -- not the owner's name: Name replicates
	ownerRecords[model] = { player = owner, userId = owner.UserId, name = owner.DisplayName }

	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = at * CFrame.new(offset)
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end

	local chassis = piece("Chassis", if meta then VehicleDressing.chassisSize(meta) else Vector3.new(s.W, 1, s.L), Vector3.zero, Color3.fromRGB(30, 30, 30))
	chassis.CustomPhysicalProperties = PhysicalProperties.new(2 / K ^ 3, 0.3, 0, 1, 1) -- density / K^3: same mass as the true-size car
	if meta then
		chassis.Transparency = 1 -- the mesh is the visible car
	end
	model.PrimaryPart = chassis

	local function bodyPart(p: Part, collide: boolean?)
		p.Massless = true
		p.CanCollide = collide ~= false
		weld(chassis, p)
	end

	local dressed: VehicleDressing.Dressed? = nil
	if not meta then
		local base = 0.5 * K -- top of the chassis
		local top = base + s.bodyH
		bodyPart(piece("Body", Vector3.new(s.W, s.bodyH, s.L), Vector3.new(0, base + s.bodyH / 2, 0), config.color))
		local cabin = piece("Cabin", Vector3.new(s.W - 0.6 * K, s.cabH, s.cabL), Vector3.new(0, top + s.cabH / 2, s.cabZ), Color3.fromRGB(40, 50, 60), Enum.Material.Glass)
		cabin.Transparency = 0.35
		bodyPart(cabin)
		local roofTop = top + s.cabH

		if s.box then
			local boxStart = s.cabZ + s.cabL / 2 + 0.5 * K
			local boxLength = s.L / 2 - boxStart
			bodyPart(piece("Box", Vector3.new(s.W + 0.2 * K, s.box, boxLength), Vector3.new(0, top + s.box / 2, boxStart + boxLength / 2), config.color))
		end
		if config.accent then
			bodyPart(piece("Stripe", Vector3.new(s.W + 0.1 * K, s.bodyH * 0.45, s.L * 0.45), Vector3.new(0, base + s.bodyH * 0.55, s.cabZ * 0.5), config.accent), false)
		end

		if config.id == "PlowTruck" then
			-- Front plow blade (RoadService tracks the truck itself, the blade is just for show)
			bodyPart(piece("PlowBlade", Vector3.new(s.W + 2 * K, 2.4 * K, 0.6 * K), Vector3.new(0, 1.7 * K, -s.L / 2 - 0.7 * K), Color3.fromRGB(200, 200, 205), Enum.Material.Metal))
		end

		-- Lights. Off lamps are plain plastic; VehicleLights makes them glow. L / R are the driver's left / right.
		-- The real Light objects come from VehicleDressing.addLightRig below.
		local lampY = base + s.bodyH * 0.6
		local LC = VehicleLighting.COLORS
		for _, side in { -1, 1 } do
			local left = side < 0
			bodyPart(piece("HeadLight", Vector3.new(1.4, 0.6, 0.2) * K, Vector3.new(side * (s.W / 2 - K), lampY, -s.L / 2 - 0.1 * K), LC.headOff), false)
			bodyPart(piece(if left then "SignalFL" else "SignalFR", Vector3.new(0.9, 0.3, 0.2) * K, Vector3.new(side * (s.W / 2 - K), lampY - 0.55 * K, -s.L / 2 - 0.1 * K), LC.signalOff), false)
			bodyPart(piece(if left then "BrakeL" else "BrakeR", Vector3.new(1.4, 0.6, 0.2) * K, Vector3.new(side * (s.W / 2 - K), lampY, s.L / 2 + 0.1 * K), LC.brakeOff), false)
		end
		local reverse = piece("ReverseLight", Vector3.new(1.2, 0.3, 0.2) * K, Vector3.new(0, base + s.bodyH * 0.35 + 0.75 * K, s.L / 2 + 0.1 * K), LC.reverseOff)
		bodyPart(reverse, false)
		VehicleDressing.addReverseGlow(reverse)

		if config.lightbar then
			for _, side in { -1, 1 } do
				local color = if side < 0 then LC.redOn else (config.altLight or LC.blueOn)
				local light = piece(if side < 0 then "LightRed" else "LightBlue", Vector3.new(s.W * 0.35, 0.5 * K, K), Vector3.new(side * s.W * 0.2, roofTop + 0.25 * K, s.cabZ - s.cabL * 0.2), color)
				light.Transparency = VehicleLighting.ZONE_OFF_TRANSPARENCY -- VehicleLights makes them flash
				light:SetAttribute("OnColor", color)
				bodyPart(light, false)
			end
		end
		VehicleDressing.addLightRig(model, chassis, at, {
			headX = s.W / 2 - K,
			headY = lampY,
			headZ = -s.L / 2 - 0.1 * K,
			roofY = roofTop + 0.25 * K,
			roofZ = s.cabZ - s.cabL * 0.2,
			frontZ = -s.L / 2,
		}, config)
	else
		dressed = VehicleDressing.dress(model, chassis, config, meta, template :: Model, at)
	end

	if config.lightbar and Vehicles.SIREN_SOUND ~= "" then
		local siren = Instance.new("Sound")
		siren.Name = "Siren"
		siren.SoundId = Vehicles.SIREN_SOUND
		siren.Looped = true
		siren.RollOffMaxDistance = 400
		siren.Volume = 1
		siren.Parent = chassis
	end

	-- Horn: every car has one; emergency vehicles get the louder air horn. SoundIds live in
	-- Siren.luau and are empty until a vetted asset is pasted in (silent, but controls still work).
	local horn = Instance.new("Sound")
	horn.Name = "Horn"
	horn.SoundId = if config.lightbar then SirenConfig.AIR_HORN_SOUND else SirenConfig.HORN_SOUND
	horn.Looped = true
	horn.RollOffMaxDistance = if config.lightbar then 500 else 300
	horn.Volume = if config.lightbar then SirenConfig.AIR_HORN_VOLUME else SirenConfig.HORN_VOLUME
	horn.Parent = chassis

	-- Engine idle loop, played while someone drives. Each client sets the pitch from the car's speed
	-- (VehicleLights). No id = no Sound at all.
	if SirenConfig.ENGINE_SOUND ~= "" then
		local engine = Instance.new("Sound")
		engine.Name = "Engine"
		engine.SoundId = SirenConfig.ENGINE_SOUND
		engine.Looped = true
		engine.RollOffMaxDistance = SirenConfig.ENGINE_ROLLOFF
		engine.Volume = 0.4
		engine.PlaybackSpeed = 0.75
		engine.Parent = chassis
	end

	-- Plate
	local plateOffset = Vector3.new(0, 0.5 * K + s.bodyH * 0.35, s.L / 2 + 0.12 * K)
	if meta and dressed then
		plateOffset = Vector3.new(0, dressed.groundY + meta.height * 0.2, meta.rearZ + 0.1 * K)
	end
	local plateSize = Vector3.new(2.4, 0.9, 0.1) * K
	if meta and dressed then
		local fitSize, fitY, fitZ = VehicleDressing.plateFit(config, dressed.groundY)
		if fitSize and fitY then
			plateSize = fitSize -- this model has a plate recess
			plateOffset = Vector3.new(0, fitY, fitZ or plateOffset.Z)
		end
	end
	local plate = piece("Plate", plateSize, plateOffset, Color3.new(1, 1, 1))
	bodyPart(plate, false)
	local surface = Instance.new("SurfaceGui")
	surface.Name = "PlateGui"
	surface.Face = Enum.NormalId.Back
	surface.CanvasSize = Vector2.new(math.floor(90 * plateSize.X / plateSize.Y), 90)
	local label = Instance.new("TextLabel")
	label.Name = "PlateText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = plateText
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(20, 40, 120)
	label.Parent = surface
	surface.Parent = plate

	-- Seats
	local seatY = if meta and dressed then dressed.groundY + 1.7 * K else 1.2 * K
	local function seat(name: string, x: number, z: number, isDriver: boolean): Seat | VehicleSeat
		local st: Seat | VehicleSeat = if isDriver then Instance.new("VehicleSeat") else Instance.new("Seat")
		st.Name = name
		st.Size = Vector3.new(2, 0.4, 2)
		st.CFrame = at * CFrame.new(x, seatY, z)
		st.Transparency = 1
		st.CanCollide = false
		st.Massless = true
		if st:IsA("VehicleSeat") then
			st.MaxSpeed = 0
			st.Torque = 0
			st.HeadsUpDisplay = false
		end
		st.Parent = model
		weld(chassis, st)
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = if isDriver then "Drive" elseif string.find(name, "Rear") then "Ride (rear)" else "Ride"
		prompt.ObjectText = config.name
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 9 * K -- measured from the seat; the car is bigger
		prompt.Parent = st
		return st
	end
	local frontZ = s.cabZ - s.cabL * 0.15
	local rearZ = if s.box then s.cabZ + s.cabL / 2 + 3 else s.cabZ + s.cabL * 0.3
	local seatX = s.W * 0.22
	if meta then
		frontZ = meta.seatRowsZ[1] or 0
		rearZ = meta.seatRowsZ[2] or frontZ + 3
		seatX = meta.trackHalf * 0.42
	end
	seat("DriverSeat", -seatX, frontZ, true)
	seat("FrontSeat", seatX, frontZ, false)
	seat("RearLeft", -seatX, rearZ, false)
	seat("RearRight", seatX, rearZ, false)

	-- Wheels: x outside the body, front at -Z
	local wheelX = s.W / 2 + 0.7 * K
	local wheelZ = s.L * 0.33
	local axles = { -wheelZ, wheelZ }
	local wheelR = s.wheelR
	local wheelW = 1.2 * K
	if meta then
		wheelX = meta.trackHalf
		axles = VehicleDressing.wheelAxles(meta)
		wheelR = meta.wheelRadius
		wheelW = meta.wheelWidth
	end
	local wheelSpecs: { VehicleDressing.WheelSpec } = {}
	for _, z in axles do
		for _, side in { -1, 1 } do
			local front = z == axles[1]
			local position = Vector3.new(side * wheelX, VehicleDressing.WHEEL_Y, z)
			local wheel = piece(if front then "FrontWheel" else "RearWheel", Vector3.new(wheelW, wheelR * 2, wheelR * 2), position, Color3.fromRGB(25, 25, 25))
			table.insert(wheelSpecs, { part = wheel :: BasePart, position = position, side = side, rear = not front })
			wheel.Shape = Enum.PartType.Cylinder
			wheel.CustomPhysicalProperties = PhysicalProperties.new(0.7 / K ^ 3, 2, 0, 100, 1)

			local holder: BasePart = chassis
			if front then
				-- Steering knuckle: turns on a vertical servo, the wheel spins on it
				-- Needs real mass: a weightless knuckle gets spun around by the wheel motor
				local knuckle = piece("Knuckle", Vector3.new(K, K, K), position, Color3.new(0, 0, 0))
				knuckle.Transparency = 1
				knuckle.CanCollide = false
				knuckle.CanQuery = false
				knuckle.CustomPhysicalProperties = PhysicalProperties.new(4 / K ^ 3, 0.3, 0, 1, 1)
				local upright = CFrame.Angles(0, 0, math.pi / 2) -- primary axis pointing up
				local a0 = Instance.new("Attachment")
				a0.CFrame = CFrame.new(position) * upright
				a0.Parent = chassis
				local a1 = Instance.new("Attachment")
				a1.CFrame = upright
				a1.Parent = knuckle
				local steer = Instance.new("HingeConstraint")
				steer.Name = "Steer"
				steer.ActuatorType = Enum.ActuatorType.Servo
				steer.ServoMaxTorque = 60000 * K
				steer.AngularSpeed = 5
				steer.LimitsEnabled = true
				steer.LowerAngle = -40
				steer.UpperAngle = 40
				steer.Attachment0 = a0
				steer.Attachment1 = a1
				steer.Parent = knuckle
				holder = knuckle
			end

			local h0 = Instance.new("Attachment")
			h0.CFrame = if holder == chassis then CFrame.new(position) else CFrame.new()
			h0.Parent = holder
			local h1 = Instance.new("Attachment")
			h1.Parent = wheel
			local motor = Instance.new("HingeConstraint")
			motor.Name = "Motor"
			motor.ActuatorType = Enum.ActuatorType.Motor
			motor.MotorMaxTorque = PARK_TORQUE
			motor.AngularVelocity = 0
			motor.Attachment0 = h0
			motor.Attachment1 = h1
			motor.Parent = wheel
		end
	end

	if meta and dressed then
		VehicleDressing.addWheelVisuals(model, dressed, meta, at, wheelSpecs)
	end

	model:SetAttribute("VehicleId", config.id)
	model:SetAttribute("Plate", plateText)
	model:SetAttribute("MaxSpeed", config.maxSpeed)
	model:SetAttribute("WheelRadius", wheelR)
	model:SetAttribute("Police", config.lightbar)
	model:SetAttribute("Lights", false)
	model:SetAttribute("Siren", false)
	-- Lighting state (see Shared/VehicleLighting). Server owns it; the driver's client asks for changes.
	model:SetAttribute("Signal", "off")
	model:SetAttribute("HeadMode", "auto")
	model:SetAttribute("Headlights", 0)
	model:SetAttribute("Brake", false)
	model:SetAttribute("Reverse", false)
	model:SetAttribute("Handbrake", false)
	if config.lightbar then
		model:SetAttribute("SirenTone", SirenConfig.DEFAULT_TONE) -- audible anyway, fine to replicate
		model:SetAttribute("LightMode", "off") -- Lights stays true for both "rear" and "all"
		model:SetAttribute("Scene", false)
	end
	if Vehicles.usesCare(config) then
		-- VehicleCareService drains Fuel, applies crash damage and sets Limp / Disabled;
		-- VehicleController reads Limp / Disabled to slow or stop the car.
		model:SetAttribute("Fuel", 100)
		model:SetAttribute("Health", 100)
		model:SetAttribute("Limp", false)
		model:SetAttribute("Disabled", false)
	end
	-- Wheels sit right against the body, so they'd jam the steering if they could touch it
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = if part.Name == "FrontWheel" or part.Name == "RearWheel" then WHEEL_GROUP else BODY_GROUP
		end
	end
	CollectionService:AddTag(model, "OCVehicle")
	return model
end

-- Mod Shop: paint, wheels, custom plate ------------------------------------------

local function releasePlate(model: Model)
	local plate = model:GetAttribute("Plate")
	if typeof(plate) == "string" then
		usedPlates[plate] = nil
	end
end

-- True if a spawned vehicle (other than `except`) already wears this plate
function VehicleService.plateTaken(text: string, except: Model?): boolean
	if not usedPlates[text] then
		return false
	end
	return not (except ~= nil and except:GetAttribute("Plate") == text)
end

-- Puts a plate on a spawned vehicle. False if another spawned vehicle has it.
function VehicleService.setPlate(model: Model, text: string): boolean
	if model:GetAttribute("Plate") == text then
		return true
	end
	if usedPlates[text] then
		return false
	end
	releasePlate(model)
	usedPlates[text] = true
	model:SetAttribute("Plate", text)
	local label = model:FindFirstChild("PlateText", true)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
	return true
end

-- Paint and wheels from saved mods (nil / unknown ids = factory / stock)
local function applyLook(model: Model, config: Vehicles.VehicleConfig, mods: { paint: string?, wheels: string? })
	local paint = Customization.paintById[mods.paint or "factory"]
	local color = if paint and paint.color then paint.color else config.color
	local style = Customization.wheelById[mods.wheels or "stock"] or Customization.wheelById.stock
	for _, item in model:GetChildren() do
		if item:IsA("Part") then
			if item.Name == "Body" or item.Name == "Box" then
				item.Color = color
			elseif item.Name == "FrontWheel" or item.Name == "RearWheel" then
				item.Color = style.color
				item.Material = style.material
			end
		elseif item:IsA("MeshPart") then
			-- Blender mesh cars: paint goes to the Paint mesh, wheel style to the visual rims
			if item.Name == "Paint" then
				item.Color = color
			elseif item.Name == "RimVisual" then
				item.Color = style.color
				item.Material = style.material
			end
		end
	end
end

-- Applies the owner's saved mods to a freshly spawned (or just-modified) vehicle
local function applyMods(player: Player, model: Model)
	local config = Vehicles.byId[tostring(model:GetAttribute("VehicleId"))]
	if not config or not Vehicles.customizable(config) then
		return
	end
	local mods = DataService.getVehicleMods(player, config.id)
	applyLook(model, config, mods)
	if mods.plate then
		VehicleService.setPlate(model, mods.plate) -- someone else wears it right now: keep the generated plate
	end
end

-- Re-applies mods to the player's spawned copy of this vehicle (after a Mod Shop purchase)
function VehicleService.refreshMods(player: Player, vehicleId: string)
	local model = owned[player]
	if model and model:GetAttribute("VehicleId") == vehicleId then
		applyMods(player, model)
	end
end

-- Seats and ownership -------------------------------------------------------------

local function canDrive(player: Player, model: Model): boolean
	if VehicleService.ownerIdOf(model) == player.UserId then
		return true
	end
	-- Lent keys (personal cars only; KeyService enforces that)
	local hasKey = VehicleService.hasKey
	if hasKey ~= nil and hasKey(player, model) then
		return true
	end
	-- Any officer can move a police car; civilians only drive their own
	return model:GetAttribute("Police") == true and isLaw(player)
end

-- Lighting state ---------------------------------------------------------------------
-- Attributes on the car model (Shared/VehicleLighting lists them). Only this file writes them; the driver's
-- client asks for changes through VehicleAction. Nothing here looks at violations, suspects or flags.

local function setAttr(model: Model, name: string, value: any)
	if model:GetAttribute(name) ~= value then
		model:SetAttribute(name, value)
	end
end

local function isOccupied(model: Model): boolean
	local seat = model:FindFirstChild("DriverSeat")
	return seat ~= nil and seat:IsA("VehicleSeat") and seat.Occupant ~= nil
end

-- Headlights = the effective level for the picked HeadMode (auto reads the clock and the weather)
local function refreshHeadlights(model: Model)
	local level = VehicleLighting.headLevel(model:GetAttribute("HeadMode"), Lighting.ClockTime, workspace:GetAttribute("RoadWet"), isOccupied(model))
	setAttr(model, "Headlights", level)
end

local function setEngine(model: Model, on: boolean)
	local engine = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Engine")
	if engine and engine:IsA("Sound") then
		engine.Playing = on
	end
end

local function onDriverEnter(model: Model)
	refreshHeadlights(model)
	setEngine(model, true)
end

-- Driver left: brake, reverse and handbrake clear, auto headlights go off, a turn signal stops.
-- Hazards, emergency lights and the siren stay on.
local function onDriverLeave(model: Model)
	setAttr(model, "Brake", false)
	setAttr(model, "Reverse", false)
	setAttr(model, "Handbrake", false)
	local signal = model:GetAttribute("Signal")
	if signal == "left" or signal == "right" then
		setAttr(model, "Signal", "off")
	end
	refreshHeadlights(model)
	setEngine(model, false)
end

-- Seat:Sit can silently fail when the character is standing a few studs away and
-- colliding with the body. Move them onto the seat first, then retry once.
local function seatHumanoid(st: Seat, humanoid: Humanoid)
	st:Sit(humanoid)
	task.delay(0.25, function()
		if humanoid.SeatPart == st or not st.Parent or humanoid.Health <= 0 or st.Occupant then
			return
		end
		local character = humanoid.Parent :: Model
		character:PivotTo(st.CFrame * CFrame.new(0, 3, 0))
		st:Sit(humanoid)
		task.delay(0.25, function()
			if humanoid.SeatPart ~= st then
				warn(`[Vehicles] Couldn't seat {character.Name} in {st:GetFullName()} (state {humanoid:GetState().Name})`)
			end
		end)
	end)
end

local function enterSeat(player: Player, model: Model, st: Seat)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or st.Occupant or humanoid.SeatPart then
		return
	end
	if player:GetAttribute("Cuffed") or CustodyState.isJailed(player) then
		return
	end
	if st:IsA("VehicleSeat") and not canDrive(player, model) then
		notify:FireClient(player, "That's not your vehicle.")
		return
	end
	seatHumanoid(st, humanoid)
end

local function hookSeats(model: Model)
	local chassis = model.PrimaryPart :: BasePart
	for _, child in model:GetChildren() do
		if not (child:IsA("Seat") or child:IsA("VehicleSeat")) then
			continue
		end
		local st = child :: Seat
		local prompt = st:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
		local lastOccupant: Humanoid? = nil

		prompt.Triggered:Connect(function(player)
			enterSeat(player, model, st)
		end)

		st:GetPropertyChangedSignal("Occupant"):Connect(function()
			local occupant = st.Occupant
			prompt.Enabled = occupant == nil
			if occupant then
				lastOccupant = occupant
				if st:IsA("VehicleSeat") then
					local driver = Players:GetPlayerFromCharacter(occupant.Parent)
					if driver and chassis:CanSetNetworkOwnership() then
						chassis:SetNetworkOwner(driver)
					end
					onDriverEnter(model)
				end
				return
			end
			-- Someone got out: put them beside the car instead of inside it
			local left = lastOccupant
			lastOccupant = nil
			if st:IsA("VehicleSeat") then
				for _, motor in model:GetDescendants() do
					if motor:IsA("HingeConstraint") and motor.Name == "Motor" then
						motor.AngularVelocity = 0
						motor.MotorMaxTorque = PARK_TORQUE
					end
				end
				if chassis.Parent and chassis:CanSetNetworkOwnership() then
					chassis:SetNetworkOwner(nil)
				end
				onDriverLeave(model)
			end
			local character = left and left.Parent
			local player = character and Players:GetPlayerFromCharacter(character)
			if character and character:IsA("Model") and player and not (VehicleService.isEscorted ~= nil and VehicleService.isEscorted(player)) and not CustodyState.isJailed(player) then
				local side = if chassis.CFrame:PointToObjectSpace(st.Position).X < 0 then -1 else 1
				local halfWidth = chassis.Size.X / 2
				task.defer(function()
					if character.Parent and chassis.Parent then
						local seatZ = chassis.CFrame:PointToObjectSpace(st.Position).Z
						character:PivotTo(chassis.CFrame * CFrame.new(side * (halfWidth + 4), 3, seatZ)) -- player-sized offsets, not scaled
					end
				end)
			end
		end)
	end
end

local function despawn(player: Player)
	local model = owned[player]
	if model then
		owned[player] = nil
		local fuel, health, id = model:GetAttribute("Fuel"), model:GetAttribute("Health"), model:GetAttribute("VehicleId")
		if typeof(fuel) == "number" and typeof(health) == "number" and typeof(id) == "string" then
			local mine = condition[player]
			if not mine then
				mine = {}
				condition[player] = mine
			end
			mine[id] = { fuel = fuel, health = health }
		end
		local plate = model:GetAttribute("Plate")
		if typeof(plate) == "string" then
			usedPlates[plate] = nil
		end
		model:Destroy()
	end
end

-- Actions ------------------------------------------------------------------

local function nearestTagged(tagName: string, position: Vector3, range: number, filter: ((BasePart) -> boolean)?): BasePart?
	local best: BasePart? = nil
	local bestDistance = range
	for _, item in CollectionService:GetTagged(tagName) do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) and (not filter or filter(item)) then
			local d = (item.Position - position).Magnitude
			if d < bestDistance then
				best = item
				bestDistance = d
			end
		end
	end
	return best
end

-- A pad is open to the teams in its Teams attribute, and to the player named in its Owner
-- attribute (a UserId; HousingService sets it on a claimed home's parking pad).
local function padAllows(pad: BasePart, player: Player, teamId: string): boolean
	if pad:GetAttribute("Owner") == player.UserId then
		return true
	end
	local teams = pad:GetAttribute("Teams")
	if typeof(teams) ~= "string" then
		return false
	end
	for id in string.gmatch(teams, "[^,%s]+") do
		if id == teamId then
			return true
		end
	end
	return false
end

-- True if another car (not `except`) is sitting on the pad
local function padBlocked(pad: BasePart, except: Model?): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local others = {}
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if model ~= except then
			table.insert(others, model)
		end
	end
	params.FilterDescendantsInstances = others
	return #workspace:GetPartBoundsInBox(pad.CFrame + Vector3.new(0, 4 * K, 0), Vector3.new(12, 8, 26) * K, params) > 0
end

local function spawnVehicle(player: Player, vehicleId: string)
	local config = Vehicles.byId[vehicleId]
	local teamId = teamIdOf(player)
	local root = rootOf(player)
	if not config or not teamId or not root or CustodyState.isJailed(player) or player:GetAttribute("Cuffed") then
		return
	end
	if not Vehicles.allowed(config, teamId) then
		return
	end
	if config.job and player:GetAttribute("Job") ~= config.job then
		notify:FireClient(player, `The {config.name} is for the {config.job} job.`)
		return
	end
	if config.price > 0 and not DataService.ownsVehicle(player, vehicleId) then
		notify:FireClient(player, "Buy it at Greenville Motors first.")
		return
	end
	-- Tow states on a personal car's record (TowService sets them)
	local existing = if Vehicles.customizable(config) then DataService.recordForType(player, config.id) else nil
	if existing and existing.impounded == true then
		notify:FireClient(player, `Your {config.name} is impounded. Pay the ${Economy.IMPOUND_FEE} release fee at the Impound Lot.`)
		return
	end
	local atRepair = existing ~= nil and existing.towedTo == "repair"
	local found: BasePart?
	if atRepair then
		-- Towed to Greenville Auto Repair: it waits there, free to take back
		found = nearestTagged("RepairBay", root.Position, 80)
	else
		found = nearestTagged("VehicleSpawn", root.Position, Vehicles.SPAWN_RANGE, function(candidate)
			return padAllows(candidate, player, teamId)
		end)
	end
	if not found then
		notify:FireClient(
			player,
			if atRepair then `Your {config.name} is at Greenville Auto Repair. Go to the Repair Bay to take it back.` else "Go to one of your vehicle pads."
		)
		return
	end
	local pad: BasePart = found

	-- Don't spawn on top of another car
	if padBlocked(pad, owned[player]) then
		notify:FireClient(player, "The pad is blocked. Move the car that's on it.")
		return
	end

	local ready, wait = RateLimit.cooldown(player, "VehicleSpawn", Vehicles.SPAWN_COOLDOWN)
	if not ready then
		notify:FireClient(player, `Wait {math.ceil(wait)}s before spawning another vehicle.`)
		return
	end

	despawn(player)
	local at = CFrame.new(pad.Position + Vector3.new(0, spawnLift(config), 0)) * pad.CFrame.Rotation
	-- Personal cars wear their record's permanent plate; job and agency vehicles get a fresh random one
	local record = if Vehicles.customizable(config) then DataService.ensureRecord(player, config.id) else nil
	if record and record.towedTo ~= nil then
		record.towedTo = nil -- taken back from the repair bay
		DataService.notifyRecordsChanged(player)
	end
	local plateText: string
	if record then
		plateText = record.plate
		if usedPlates[plateText] then
			-- Another spawned car wears it (a clash between two players' plates): this one gets a new permanent plate
			plateText = newPlate()
			record.plate = plateText
			record.mods.plate = nil
		else
			usedPlates[plateText] = true
		end
	else
		plateText = newPlate()
	end
	local model = build(config, player, at, plateText)
	if record then
		recordIds[model] = record.id
	end
	model.Parent = workspace
	hookSeats(model)
	owned[player] = model
	local saved = condition[player] and condition[player][config.id]
	if saved and model:GetAttribute("Fuel") ~= nil then
		model:SetAttribute("Fuel", saved.fuel)
		model:SetAttribute("Health", saved.health)
	end
	applyMods(player, model)
	notify:FireClient(player, `{config.name} ready. Plate {model:GetAttribute("Plate")}. Press F at a door.`)
end

local function buyVehicle(player: Player, vehicleId: string)
	local config = Vehicles.byId[vehicleId]
	local root = rootOf(player)
	if not config or config.price <= 0 or not root then
		return
	end
	if not nearestTagged("Dealership", root.Position, 25) then
		return
	end
	if DataService.ownsVehicle(player, vehicleId) then
		notify:FireClient(player, "You already own that.")
		return
	end
	if not DataService.takeCash(player, config.price, "purchase") then
		notify:FireClient(player, `You need ${config.price}.`)
		return
	end
	DataService.giveVehicle(player, vehicleId)
	notify:FireClient(player, `Bought a {config.name}. Spawn it from any civilian vehicle pad.`)
end

-- Recovery: pay to have your own spawned car put upright on the nearest pad you can use.
-- Allowed when you're out of it, or it's disabled / upside down. Tops fuel up to 25.
local RECOVERY_MIN_FUEL = 25
local function recoverVehicle(player: Player)
	local model = owned[player]
	local chassis = model and model.PrimaryPart
	local teamId = teamIdOf(player)
	if not model or not chassis or not model.Parent or not teamId or CustodyState.isJailed(player) or player:GetAttribute("Cuffed") then
		notify:FireClient(player, "You don't have a vehicle out.")
		return
	end
	local config = Vehicles.byId[tostring(model:GetAttribute("VehicleId"))]
	if not config then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local inside = humanoid ~= nil and humanoid.SeatPart ~= nil and humanoid.SeatPart:IsDescendantOf(model)
	if inside then
		local upsideDown = chassis.CFrame.UpVector.Y < 0.25
		if model:GetAttribute("Disabled") ~= true and not upsideDown then
			notify:FireClient(player, "Get out of the car to call recovery (or wait until it's stuck or disabled).")
			return
		end
	end

	-- Closest usable pad that isn't blocked, measured from the car
	local pads = {}
	for _, item in CollectionService:GetTagged("VehicleSpawn") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) and padAllows(item, player, teamId) then
			table.insert(pads, item)
		end
	end
	local from = chassis.Position
	table.sort(pads, function(a, b)
		return (a.Position - from).Magnitude < (b.Position - from).Magnitude
	end)
	local target: BasePart? = nil
	for _, candidate in pads do
		if not padBlocked(candidate, model) then
			target = candidate
			break
		end
	end
	if not target then
		notify:FireClient(player, "No free vehicle pad for recovery right now.")
		return
	end

	-- Agency cars are free to recover (emergency crews shouldn't pay to unstick a cruiser)
	local price = if model:GetAttribute("Police") == true then 0 else Economy.RECOVERY_PRICE
	if DataService.cash(player) < price then
		notify:FireClient(player, `Recovery costs ${price}.`)
		return
	end
	local ready, wait = RateLimit.cooldown(player, "VehicleRecover", Economy.RECOVERY_COOLDOWN)
	if not ready then
		notify:FireClient(player, `Recovery is on cooldown for {math.ceil(wait)}s.`)
		return
	end
	if price > 0 and not DataService.takeCash(player, price, "purchase") then
		notify:FireClient(player, `Recovery costs ${price}.`)
		return
	end

	model:SetAttribute("GraceUntil", os.clock() + 2) -- the teleport isn't a crash
	chassis.AssemblyLinearVelocity = Vector3.zero
	chassis.AssemblyAngularVelocity = Vector3.zero
	model:PivotTo(CFrame.new(target.Position + Vector3.new(0, spawnLift(config), 0)) * target.CFrame.Rotation)
	chassis.AssemblyLinearVelocity = Vector3.zero
	chassis.AssemblyAngularVelocity = Vector3.zero
	local fuel = model:GetAttribute("Fuel")
	if typeof(fuel) == "number" and fuel < RECOVERY_MIN_FUEL then
		model:SetAttribute("Fuel", RECOVERY_MIN_FUEL)
	end
	notify:FireClient(player, `Vehicle recovered to the nearest pad. -${price}`)
end

-- The vehicle this player is driving right now (nil if not in a driver seat)
local function drivenVehicle(player: Player): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if not seat or not seat:IsA("VehicleSeat") then
		return nil
	end
	local model = seat.Parent
	if model and model:IsA("Model") and CollectionService:HasTag(model, "OCVehicle") then
		return model
	end
	return nil
end

-- Horn: only checks are "you drive it" and a short gap between starts. No gating on violations,
-- suspect state or flags (owner rule). Held = plays; release or SirenConfig.HORN_MAX_HOLD stops it.
local hornHolder: { [Model]: { player: Player, token: number } } = setmetatable({}, { __mode = "k" }) :: any
local hornLastStart: { [Player]: number } = {}
local hornToken = 0

local function stopHorn(model: Model, player: Player?)
	local holder = hornHolder[model]
	if not holder or (player ~= nil and holder.player ~= player) then
		return
	end
	hornHolder[model] = nil
	local horn = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Horn")
	if horn and horn:IsA("Sound") then
		horn:Stop()
	end
end

local function handleHorn(player: Player, down: unknown)
	if typeof(down) ~= "boolean" then
		return
	end
	if not down then
		-- Release: stop whatever horn this player is holding (they may have already left the seat)
		for model, holder in hornHolder do
			if holder.player == player then
				stopHorn(model, player)
			end
		end
		return
	end
	local model = drivenVehicle(player)
	if not model then
		return
	end
	local now = os.clock()
	if now - (hornLastStart[player] or 0) < SirenConfig.HORN_MIN_GAP then
		return
	end
	hornLastStart[player] = now
	local horn = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Horn")
	if not horn or not horn:IsA("Sound") then
		return
	end
	hornToken += 1
	local token = hornToken
	hornHolder[model] = { player = player, token = token }
	horn:Play()
	task.delay(SirenConfig.HORN_MAX_HOLD, function()
		local holder = hornHolder[model]
		if holder and holder.token == token then
			stopHorn(model, nil)
		end
	end)
end

-- Sets (or cycles) the siren tone. Works with the siren on or off; a playing siren keeps playing.
local function handleTone(player: Player, requested: unknown)
	local model = drivenVehicle(player)
	if not model or model:GetAttribute("Police") ~= true then
		return
	end
	local available = SirenConfig.tonesFor(tostring(model:GetAttribute("VehicleId")))
	local current = model:GetAttribute("SirenTone")
	local pick: SirenConfig.Tone? = nil
	if typeof(requested) == "string" then
		pick = SirenConfig.toneById[requested]
		if pick and not table.find(available, pick) then
			return
		end
	else
		local index = 0
		for i, t in available do
			if t.id == current then
				index = i
			end
		end
		pick = available[index % #available + 1]
	end
	if not pick then
		return
	end
	model:SetAttribute("SirenTone", pick.id)
	local siren = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Siren")
	if siren and siren:IsA("Sound") then
		if pick.soundId ~= "" and siren.SoundId ~= pick.soundId then
			siren.SoundId = pick.soundId -- per-tone sample: restarts, but only when one is configured
		end
		siren.PlaybackSpeed = SirenConfig.speedAt(pick, 0)
	end
end

-- Signals, headlights, emergency lights, scene lights and the driver's brake / reverse / handbrake flags.
-- Checks, in order: the player drives this car (drivenVehicle), exact argument types, and for emergency-only
-- actions the car's Police attribute. Never violations, suspects or flags (owner rule).
local LIGHT_ACTIONS: { [string]: boolean } = { signal = true, signalcancel = true, headlights = true, lights = true, siren = true, scene = true, drive = true }

local function handleLights(player: Player, action: string, arg: unknown, arg2: unknown, arg3: unknown)
	local model = drivenVehicle(player)
	if not model then
		return
	end
	local police = model:GetAttribute("Police") == true
	if action == "signal" then
		local pressed = VehicleLighting.requestedSignal(arg)
		if pressed then
			setAttr(model, "Signal", VehicleLighting.nextSignal(model:GetAttribute("Signal"), pressed))
		end
	elseif action == "signalcancel" then
		-- The driver's client says the turn is done. Only cancels the signal it names, so a late message
		-- can't turn off one the driver has just switched to.
		local current = model:GetAttribute("Signal")
		if (arg == "left" or arg == "right") and current == arg then
			setAttr(model, "Signal", "off")
		end
	elseif action == "headlights" then
		setAttr(model, "HeadMode", VehicleLighting.nextHeadMode(model:GetAttribute("HeadMode")))
		refreshHeadlights(model)
	elseif action == "drive" then
		if typeof(arg) == "boolean" and typeof(arg2) == "boolean" and typeof(arg3) == "boolean" then
			setAttr(model, "Brake", arg)
			setAttr(model, "Reverse", arg2)
			setAttr(model, "Handbrake", arg3)
		end
	elseif not police then
		return
	elseif action == "lights" then
		local mode = VehicleLighting.nextLightMode(VehicleLighting.asLightMode(model:GetAttribute("LightMode"), model:GetAttribute("Lights")))
		setAttr(model, "LightMode", mode)
		setAttr(model, "Lights", mode ~= "off") -- BodyCamService and TrafficService read this boolean
	elseif action == "scene" then
		setAttr(model, "Scene", model:GetAttribute("Scene") ~= true)
	elseif action == "siren" then
		local on = not model:GetAttribute("Siren")
		model:SetAttribute("Siren", on)
		if on then
			-- The siren forces every light zone on
			setAttr(model, "LightMode", "all")
			setAttr(model, "Lights", true)
		end
		local siren = model.PrimaryPart and model.PrimaryPart:FindFirstChild("Siren")
		if siren and siren:IsA("Sound") then
			siren.Playing = on
		end
	end
end

local function onVehicleAction(player: Player, action: unknown, arg: unknown, arg2: unknown, arg3: unknown)
	if typeof(action) == "string" and LIGHT_ACTIONS[action] then
		-- Own bucket: key mashing can't use up the spawn / buy allowance. The driver's client resends
		-- the final brake / reverse / handbrake state, so a dropped message is repaired.
		if RateLimit.allow(player, "VehicleLights", 16) then
			handleLights(player, action, arg, arg2, arg3)
		end
		return
	end
	if action == "horn" then
		if RateLimit.allow(player, "VehicleHorn", 8) then
			handleHorn(player, arg)
		end
		return
	elseif action == "tone" then
		if RateLimit.allow(player, "VehicleTone", 6) then
			handleTone(player, arg)
		end
		return
	end
	if not RateLimit.allow(player, "VehicleAction", 5) then
		return
	end
	if action == "buy" and not RateLimit.allow(player, "VehicleBuy", 2) then
		return
	end
	if action == "spawn" and typeof(arg) == "string" then
		spawnVehicle(player, arg)
	elseif action == "buy" and typeof(arg) == "string" then
		buyVehicle(player, arg)
	elseif action == "despawn" then
		despawn(player)
	elseif action == "flip" then
		local model = owned[player]
		local root = rootOf(player)
		if model and model.PrimaryPart and root and (model.PrimaryPart.Position - root.Position).Magnitude < 25 * K then
			local p = model.PrimaryPart.Position
			local look = model.PrimaryPart.CFrame.LookVector
			model:SetAttribute("GraceUntil", os.clock() + 1.5) -- the teleport isn't a crash
			model:PivotTo(CFrame.lookAt(p + Vector3.new(0, 4 * K, 0), p + Vector3.new(0, 4 * K, 0) + Vector3.new(look.X, 0, look.Z)))
		end
	elseif action == "recover" then
		recoverVehicle(player)
	end
end

-- Same checks as the F prompt. Used by admin commands and tests.
function VehicleService.enter(player: Player, seat: Seat)
	local model = seat.Parent
	if model and model:IsA("Model") and CollectionService:HasTag(model, "OCVehicle") then
		enterSeat(player, model, seat)
	end
end

-- Spawns a vehicle for a player at their nearest pad (same rules as the V menu)
function VehicleService.spawnFor(player: Player, vehicleId: string): Model?
	spawnVehicle(player, vehicleId)
	return owned[player]
end

function VehicleService.ownedBy(player: Player): Model?
	return owned[player]
end

-- Health a despawned car had (towed in, parked away). nil if this session never recorded one.
function VehicleService.savedHealth(player: Player, vehicleId: string): number?
	local saved = condition[player] and condition[player][vehicleId]
	return if saved then saved.health else nil
end

-- Repairs a despawned car (MechanicService, towed-in orders). It spawns with this health next time.
function VehicleService.setSavedHealth(player: Player, vehicleId: string, health: number)
	local mine = condition[player]
	if not mine then
		mine = {}
		condition[player] = mine
	end
	local saved = mine[vehicleId]
	if saved then
		saved.health = health
	else
		mine[vehicleId] = { fuel = 100, health = health }
	end
end

-- Registered owner of a spawned vehicle (nil if unknown or they've left)
function VehicleService.ownerOf(model: Model): Player?
	local record = ownerRecords[model]
	if record and record.player.Parent == Players then
		return record.player
	end
	return nil
end

-- Id of the spawned car's vehicle record in its owner's profile (nil for job and agency vehicles)
function VehicleService.recordIdOf(model: Model): string?
	return recordIds[model]
end

function VehicleService.ownerIdOf(model: Model): number?
	local record = ownerRecords[model]
	return if record then record.userId else nil
end

-- Display name recorded at spawn, for MDT plate lookups
function VehicleService.ownerNameOf(model: Model): string?
	local record = ownerRecords[model]
	return if record then record.name else nil
end

-- Removes a specific vehicle through the normal despawn path (impound). The owner keeps
-- their normal spawn cooldown and can spawn a new one from a pad.
function VehicleService.impound(model: Model): boolean
	for owner, vehicle in owned do
		if vehicle == model then
			despawn(owner)
			return true
		end
	end
	-- Not tracked (owner already gone): just clean it up
	if model.Parent then
		local plate = model:GetAttribute("Plate")
		if typeof(plate) == "string" then
			usedPlates[plate] = nil
		end
		model:Destroy()
		return true
	end
	return false
end

-- Finds the closest vehicle within range with a free rear seat (for putting suspects in)
function VehicleService.freeRearSeat(position: Vector3, range: number): Seat?
	local best: Seat? = nil
	local bestDistance = range
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if not model:IsA("Model") then
			continue
		end
		for _, name in { "RearLeft", "RearRight" } do
			local st = model:FindFirstChild(name)
			if st and st:IsA("Seat") and not st.Occupant then
				local d = (st.Position - position).Magnitude
				if d < bestDistance then
					best = st
					bestDistance = d
				end
			end
		end
	end
	return best
end

function VehicleService.findByPlate(plate: string): Model?
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if model:GetAttribute("Plate") == string.upper(plate) then
			return model
		end
	end
	return nil
end

function VehicleService.start()
	PhysicsService:RegisterCollisionGroup(BODY_GROUP)
	PhysicsService:RegisterCollisionGroup(WHEEL_GROUP)
	PhysicsService:CollisionGroupSetCollidable(BODY_GROUP, WHEEL_GROUP, false)
	-- Escorted suspects pass through everything, cars included (CuffService registers the group)
	if PhysicsService:IsCollisionGroupRegistered("Escorted") then
		PhysicsService:CollisionGroupSetCollidable("Escorted", BODY_GROUP, false)
		PhysicsService:CollisionGroupSetCollidable("Escorted", WHEEL_GROUP, false)
	end
	vehicleAction.OnServerEvent:Connect(onVehicleAction)

	-- Auto headlights follow the clock and the weather
	task.spawn(function()
		while true do
			task.wait(1)
			for _, model in CollectionService:GetTagged("OCVehicle") do
				if model:IsA("Model") and model:GetAttribute("HeadMode") == "auto" then
					refreshHeadlights(model)
				end
			end
		end
	end)

	for _, desk in CollectionService:GetTagged("Dealership") do
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Browse vehicles"
		prompt.ObjectText = "Greenville Motors"
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.Parent = desk
		prompt.Triggered:Connect(function(player)
			openMenu:FireClient(player, "Dealership")
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		despawn(player)
		condition[player] = nil
		hornLastStart[player] = nil
	end)
	local function onPlayerAdded(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			despawn(player)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return VehicleService
