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
local DeathService = require(script.Parent.DeathService)
local RateLimit = require(script.Parent.RateLimit)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)
local SirenConfig = require(ReplicatedStorage.Shared.Siren)
local Customization = require(ReplicatedStorage.Shared.Customization)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Registration = require(ReplicatedStorage.Shared.Registration)
local Util = require(ReplicatedStorage.Shared.Util)
local VehicleLighting = require(ReplicatedStorage.Shared.VehicleLighting)
local VehicleDressing = require(script.Parent.VehicleDressing)
local VehiclePackages = require(ReplicatedStorage.Shared.VehiclePackages)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local remotes = ReplicatedStorage.Remotes
local vehicleAction = remotes.VehicleAction :: RemoteEvent
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

-- Shapes of the code-built cars live in Shared/VehiclePackages (the dealer preview builds the same car)
type Shape = VehiclePackages.Shape
local K = Vehicles.SCALE
local SHAPES = VehiclePackages.SHAPES

local VehicleService = {}

-- Saved fuel / health are 0-100. Anything else (nil, NaN, a hand-edited save) reads as a full tank / fresh car.
local IMPOUND_MIN_HEALTH = 35 -- health floor for cars delivered to or released from the impound
local SPAWN_MIN_HEALTH = 1 -- a saved 0 spawns Limp, not Disabled

local function clampCondition(value: number?): number
	if typeof(value) ~= "number" or value ~= value then
		return 100
	end
	return math.clamp(value, 0, 100)
end

local BODY_GROUP = "VehicleBody"
local WHEEL_GROUP = "VehicleWheel"

local owned: { [Player]: Model } = {}
local usedPlates: { [string]: boolean } = {}
-- Registered owner of each spawned vehicle. Server-only on purpose: instance attributes (and model
-- names) replicate to every client, which would let an exploiter map plates to owners without the MDT.
-- The owner's own client never needs it: V menu actions act on owned[player] server-side.
type OwnerRecord = { player: Player, userId: number, name: string }
local ownerRecords: { [Model]: OwnerRecord } = InstanceMap() :: any
-- Vehicle record id (in the owner's profile) of each spawned personal car. Server-only for the same reason.
-- Job and agency vehicles have no record and aren't in here.
local recordIds: { [Model]: string } = InstanceMap() :: any
-- Session-only condition for record-less vehicles (agency and job cars): player -> vehicleId -> { fuel, health }.
-- Restored when the same player spawns that vehicle again this session; never saved.
local sessionCondition: { [Player]: { [string]: { fuel: number, health: number } } } = InstanceMap() :: any
-- Set by CuffService (it requires this module, so it can't be required back): true while escorted
VehicleService.isEscorted = nil :: ((Player) -> boolean)?
-- Set by KeyService (it requires this module): true if the player holds keys to this spawned car
VehicleService.hasKey = nil :: ((Player, Model) -> boolean)?
-- Set by TrafficStopService (same reason): true while the player, or the car they have out, is in a traffic stop.
-- Anything that would make that car vanish or jump away is refused until the stop ends.
VehicleService.heldByStop = function(_player: Player): boolean
	return false
end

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

local function build(baseConfig: Vehicles.VehicleConfig, owner: Player, at: CFrame, plateText: string, packageId: string, opts: VehiclePackages.Options): Model
	-- The package paints the config (color, accent, livery, door text, roof). Speed and handling come from baseConfig only.
	local look = VehiclePackages.resolve(baseConfig, packageId)
	local config = VehiclePackages.effective(baseConfig, look)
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
		-- Code-built stand-in (VehiclePackages.buildBody, shared with the dealer preview): welded on, only Body, Cabin,
		-- Box and the plow collide
		VehiclePackages.buildBody(model, function(p: Part, collide: boolean)
			bodyPart(p, collide)
		end, at, config, s, look, opts, false)
		local rig = VehiclePackages.rigFor(s)
		-- The old builder put one reverse glow on the reverse lamp
		local reverse = model:FindFirstChild("ReverseLight")
		if reverse and reverse:IsA("BasePart") then
			VehicleDressing.addReverseGlow(reverse)
		end
		VehicleDressing.addLightRig(model, chassis, at, rig, config)
	else
		dressed = VehicleDressing.dress(model, chassis, config, meta, template :: Model, at, look, opts)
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
	local plateOffset = Vector3.new(0, VehiclePackages.BASE + s.bodyH * 0.35, s.L / 2 + 0.12 * K)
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
	local seatY = if meta and dressed then dressed.groundY + VehicleDressing.seatHeight(config) else VehiclePackages.BASE + 0.7 * K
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

	-- Wheels: tucked into the body, front at -Z
	local wheelX = VehiclePackages.wheelX(s)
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
			if not meta then
				VehiclePackages.addRim(model, wheel, wheelR, wheelW) -- stand-in rim and hub (mesh cars bring their own)
			end
			if not meta then
				-- The stand-in's wheels sit inside its collision boxes
				for _, name in { "Chassis", "Body" } do
					local other = model:FindFirstChild(name)
					if other and other:IsA("BasePart") then
						local pass = Instance.new("NoCollisionConstraint")
						pass.Part0 = wheel
						pass.Part1 = other
						pass.Parent = wheel
					end
				end
			end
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
	model:SetAttribute("Package", look.package) -- cosmetic only; harmless to replicate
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
		model:SetAttribute("SpawnedAt", os.clock())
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
	local packageColor = VehiclePackages.resolve(config, tostring(model:GetAttribute("Package"))).color
	local color = if paint and paint.color then paint.color else packageColor
	local style = Customization.wheelById[mods.wheels or "stock"] or Customization.wheelById.stock
	for _, item in model:GetChildren() do
		if item:IsA("Part") then
			if item.Name == "Body" or item.Name == "Box" or item.Name == "Paint" then
				item.Color = color
			elseif item.Name == "RimVisual" or item.Name == "FrontWheel" or item.Name == "RearWheel" then
				item.Color = style.color
				item.Material = style.material
			end
		elseif item:IsA("MeshPart") then
			-- Blender mesh cars: paint goes to the Paint mesh, wheel style to the visual rims
			local maps = item:FindFirstChildOfClass("SurfaceAppearance")
			if item.Name == "Paint" then
				item.Color = color
				if maps then
					maps.Color = color
				end
			elseif item.Name == "RimVisual" then
				if maps then
					maps.Color = style.color
				end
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

-- Writes a spawned personal car's Fuel and Health onto its saved record (no-op for job and agency vehicles,
-- which have no record). Called when it despawns and every few seconds while it is out.
local function saveCondition(player: Player, model: Model)
	local recordId = recordIds[model]
	local profile = DataService.get(player)
	local record = if recordId and profile then profile.vehicleRecords[recordId] else nil
	local fuel, health = model:GetAttribute("Fuel"), model:GetAttribute("Health")
	if record and typeof(fuel) == "number" and typeof(health) == "number" then
		record.fuel = clampCondition(fuel)
		record.health = clampCondition(health)
	elseif not record and typeof(fuel) == "number" and typeof(health) == "number" then
		local vehicleId = model:GetAttribute("VehicleId")
		if typeof(vehicleId) == "string" then
			local map = sessionCondition[player]
			if not map then
				map = {}
				sessionCondition[player] = map
			end
			map[vehicleId] = { fuel = clampCondition(fuel), health = clampCondition(health) }
		end
	end
end

local function despawn(player: Player)
	local model = owned[player]
	if model then
		owned[player] = nil
		-- Fuel and health live on the vehicle's saved record, so despawning (or leaving) is not a free refuel and repair
		saveCondition(player, model)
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

-- Fleet desks (FleetService): agency vehicles are handed out by the officer at the team's own station.
local DESK_RANGE = 22 -- how close to the officer you must be
local DESK_PADS = 200 -- a desk uses its team's pads within this distance

local function isAgency(config: Vehicles.VehicleConfig): boolean
	return not Vehicles.allowed(config, "Civilian")
end

local function teamHasDesk(teamId: string): boolean
	for _, desk in CollectionService:GetTagged("FleetDesk") do
		if desk:GetAttribute("Team") == teamId then
			return true
		end
	end
	return false
end

local function deskNear(position: Vector3, teamId: string): BasePart?
	return nearestTagged("FleetDesk", position, DESK_RANGE, function(desk)
		return desk:GetAttribute("Team") == teamId
	end)
end

-- The team's pads around a point, closest first
local function teamPads(teamId: string, from: Vector3, range: number): { BasePart }
	local pads: { BasePart } = {}
	for _, pad in CollectionService:GetTagged("VehicleSpawn") do
		local teams = pad:GetAttribute("Teams")
		if pad:IsA("BasePart") and pad:IsDescendantOf(workspace) and typeof(teams) == "string" and (pad.Position - from).Magnitude <= range then
			for id in string.gmatch(teams, "[^,%s]+") do
				if id == teamId then
					table.insert(pads, pad)
					break
				end
			end
		end
	end
	table.sort(pads, function(a, b)
		return (a.Position - from).Magnitude < (b.Position - from).Magnitude
	end)
	return pads
end

-- Puts the player who just got this car behind the wheel
local function seatDriver(player: Player, model: Model)
	task.delay(0.25, function()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local seat = model:FindFirstChild("DriverSeat", true)
		if not humanoid or humanoid.Health <= 0 or not model.Parent or owned[player] ~= model or not seat or not seat:IsA("VehicleSeat") or seat.Occupant then
			return
		end
		if player:GetAttribute("Cuffed") or CustodyState.isJailed(player) then
			return
		end
		humanoid.Sit = false
		task.wait()
		seat:Sit(humanoid)
	end)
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

-- The package and light options this player last saved for a vehicle (paid packages need to be owned)
local function savedSetup(player: Player, config: Vehicles.VehicleConfig): (string, VehiclePackages.Options)
	local profile = DataService.get(player)
	local setup = if profile then profile.vehicleSetup[config.id] else nil
	return VehiclePackages.sanitize(config, setup, function(packageId: string): boolean
		return profile ~= nil and profile.packages[VehiclePackages.key(config.id, packageId)] == true
	end)
end

-- Where this player can take this vehicle out right now, or nil and the reason. The only places (Kendrick, 2026-12-19):
--   agency vehicles   the fleet officer at the team's own station
--   personal cars     the dealership (or the repair shop, when the car was towed there)
--   job vehicles      that job's civilian pads
-- Player homes don't hand out cars. Nobody can put a car away: it stays out until its owner takes out another one,
-- switches team, leaves, or it is towed.
local DEALER_RANGE = 60 -- studs from the dealership desk or one of its pads
local DEALER_PADS = 140 -- the dealership uses the civilian pads this close to its desk

local function pickupSpot(player: Player, config: Vehicles.VehicleConfig, teamId: string, root: BasePart): (BasePart?, string?)
	local mine = owned[player]
	local function firstFree(pads: { BasePart }): BasePart?
		for _, pad in pads do
			if not padBlocked(pad, mine) then
				return pad
			end
		end
		return nil
	end

	if isAgency(config) and teamHasDesk(teamId) then
		local desk = deskNear(root.Position, teamId)
		if not desk then
			return nil, "Talk to the fleet officer at your station to get a vehicle."
		end
		local pad = firstFree(teamPads(teamId, desk.Position, DESK_PADS))
		return pad, if pad then nil else "Every pickup spot outside is taken. Move the car that's on it."
	end

	if Vehicles.customizable(config) then
		local record = DataService.recordForType(player, config.id)
		if record and record.towedTo == "repair" then
			local bay = nearestTagged("RepairBay", root.Position, 80)
			if not bay then
				return nil, `Your {config.name} is at Greenville Auto Repair. Go to the Repair Bay to take it back.`
			end
			return if padBlocked(bay, mine) then nil else bay, "The repair bay is blocked. Move the car that's on it."
		end
		for _, desk in CollectionService:GetTagged("Dealership") do
			if not desk:IsA("BasePart") or not desk:IsDescendantOf(workspace) then
				continue
			end
			local pads = teamPads("Civilian", desk.Position, DEALER_PADS)
			local near = (desk.Position - root.Position).Magnitude <= DEALER_RANGE
			for _, pad in pads do
				near = near or (pad.Position - root.Position).Magnitude <= DEALER_RANGE
			end
			if near then
				local pad = firstFree(pads)
				return pad, if pad then nil else "Every pickup spot at the dealership is taken. Move the car that's on it."
			end
		end
		return nil, "Your own cars are picked up at Greenville Motors."
	end

	local pad = nearestTagged("VehicleSpawn", root.Position, Vehicles.SPAWN_RANGE, function(candidate)
		return candidate:GetAttribute("Owner") == nil and padAllows(candidate, player, teamId)
	end)
	if not pad then
		return nil, "Go to one of your vehicle pads."
	elseif padBlocked(pad, mine) then
		return nil, "The pad is blocked. Move the car that's on it."
	end
	return pad, nil
end

-- True if the car was spawned. Every refusal tells the player why through Notify.
local function spawnVehicle(player: Player, vehicleId: string): boolean
	local config = Vehicles.byId[vehicleId]
	local teamId = teamIdOf(player)
	local root = rootOf(player)
	if not config or not teamId or not root or CustodyState.isJailed(player) or player:GetAttribute("Cuffed") then
		return false
	end
	if not Vehicles.allowed(config, teamId) then
		return false
	end
	if config.job and player:GetAttribute("Job") ~= config.job then
		notify:FireClient(player, `The {config.name} is for the {config.job} job.`)
		return false
	end
	if config.price > 0 and not DataService.ownsVehicle(player, vehicleId) then
		notify:FireClient(player, "Buy it at Greenville Motors first.")
		return false
	end
	-- Tow states on a personal car's record (TowService sets them)
	local existing = if Vehicles.customizable(config) then DataService.recordForType(player, config.id) else nil
	if existing and existing.impounded == true then
		notify:FireClient(player, `Your {config.name} is impounded. Pay the ${Economy.IMPOUND_FEE} release fee at the Impound Lot.`)
		return false
	end
	if VehicleService.heldByStop(player) then
		notify:FireClient(player, "Finish the traffic stop first.")
		return false
	end
	local pad, refusal = pickupSpot(player, config, teamId, root)
	if not pad then
		notify:FireClient(player, refusal or "You can't take that out here.")
		return false
	end
	local fromDesk = isAgency(config) and teamHasDesk(teamId)

	local ready, wait = RateLimit.cooldown(player, "VehicleSpawn", Vehicles.SPAWN_COOLDOWN)
	if not ready then
		notify:FireClient(player, `Wait {math.ceil(wait)}s before spawning another vehicle.`)
		return false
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
	local packageId, lightOpts = savedSetup(player, config)
	local model = build(config, player, at, plateText, packageId, lightOpts)
	if record then
		recordIds[model] = record.id
	end
	model.Parent = workspace
	hookSeats(model)
	owned[player] = model
	if record and model:GetAttribute("Fuel") ~= nil then
		-- Back from the saved record (clamped; a record from before v16 reads as full)
		model:SetAttribute("Fuel", clampCondition(record.fuel))
		model:SetAttribute("Health", math.max(clampCondition(record.health), SPAWN_MIN_HEALTH))
	end
	local remembered = if record == nil then sessionCondition[player] else nil
	local saved = if remembered then remembered[config.id] else nil
	if saved and model:GetAttribute("Fuel") ~= nil then
		model:SetAttribute("Fuel", saved.fuel)
		model:SetAttribute("Health", math.max(saved.health, SPAWN_MIN_HEALTH))
	end
	applyMods(player, model)
	if fromDesk then
		seatDriver(player, model)
		notify:FireClient(player, `{config.name} is yours. Plate {model:GetAttribute("Plate")}.`)
	else
		notify:FireClient(player, `{config.name} ready. Plate {model:GetAttribute("Plate")}. Press F at a door.`)
	end
	return true
end

-- Recovery: pay to have your own spawned car put upright on the nearest pad you can use.
-- Allowed when you're out of it, or it's disabled / upside down. Tops fuel up to 25.
local RECOVERY_MIN_FUEL = 25
local function recoverVehicle(player: Player)
	local model = owned[player]
	local chassis = model and model.PrimaryPart
	local teamId = teamIdOf(player)
	if not model or not chassis or not model.Parent or not teamId or CustodyState.isJailed(player) or player:GetAttribute("Cuffed") or player:GetAttribute("Downed") or DeathService.isWanted(player) then
		notify:FireClient(player, "You don't have a vehicle out.")
		return
	end
	if VehicleService.heldByStop(player) then
		notify:FireClient(player, "Finish the traffic stop first.")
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
local hornHolder: { [Model]: { player: Player, token: number } } = InstanceMap() :: any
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
	if action == "flip" then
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

-- Same rules as the V menu (pad range, cooldown, ownership, impound). True if a car was spawned.
-- Uses the player's saved package and light options (DealerService saves them first).
function VehicleService.trySpawn(player: Player, vehicleId: string): boolean
	return spawnVehicle(player, vehicleId)
end

-- The player's team, and whether they are standing at this desk (or any of their team's desks)
function VehicleService.deskTeam(player: Player): string?
	return teamIdOf(player)
end

function VehicleService.atFleetDesk(player: Player, desk: BasePart): boolean
	local root = rootOf(player)
	return root ~= nil and desk:GetAttribute("Team") == teamIdOf(player) and (root.Position - desk.Position).Magnitude <= DESK_RANGE
end

function VehicleService.usesDesk(player: Player): boolean
	local teamId = teamIdOf(player)
	return teamId ~= nil and teamId ~= "Civilian" and teamHasDesk(teamId)
end

function VehicleService.teamPadNear(teamId: string, from: Vector3): boolean
	return #teamPads(teamId, from, DESK_PADS) > 0
end

-- True if this pad belongs to a team that gets its vehicles from a fleet officer
function VehicleService.padHasDesk(pad: Instance): boolean
	local teams = pad:GetAttribute("Teams")
	if typeof(teams) ~= "string" then
		return false
	end
	for id in string.gmatch(teams, "[^,%s]+") do
		if id ~= "Civilian" and teamHasDesk(id) then
			return true
		end
	end
	return false
end

-- True if this player could take this vehicle out from where they stand, else false and why
function VehicleService.canTakeOut(player: Player, config: Vehicles.VehicleConfig): (boolean, string?)
	local teamId = teamIdOf(player)
	local root = rootOf(player)
	if not teamId or not root then
		return false, nil
	end
	local pad, refusal = pickupSpot(player, config, teamId, root)
	return pad ~= nil, refusal
end

-- True if this pad is open to the player's team (used by the pad hold prompts in DealerService)
function VehicleService.padUsable(pad: BasePart, player: Player): boolean
	local teamId = teamIdOf(player)
	return teamId ~= nil and padAllows(pad, player, teamId)
end

function VehicleService.ownedBy(player: Player): Model?
	return owned[player]
end

-- Health a despawned car had (towed in, parked away). nil if this session never recorded one.
function VehicleService.savedHealth(player: Player, vehicleId: string): number?
	local record = DataService.recordForType(player, vehicleId)
	return if record then clampCondition(record.health) else nil
end

-- Repairs a despawned car (MechanicService, towed-in orders). It spawns with this health next time.
-- Impound release: the car comes back drivable (health at least 35, fuel at least 10)
function VehicleService.applyImpoundFloor(record: DataService.VehicleRecord)
	record.health = math.max(clampCondition(record.health), IMPOUND_MIN_HEALTH)
	record.fuel = math.max(clampCondition(record.fuel), 10)
end

function VehicleService.setSavedHealth(player: Player, vehicleId: string, health: number)
	local record = DataService.recordForType(player, vehicleId)
	if record then
		record.health = clampCondition(health)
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
			-- Towed in: never leave the owner a Disabled car, so the impound loop can't strand them
			local health = model:GetAttribute("Health")
			if typeof(health) == "number" and health < IMPOUND_MIN_HEALTH then
				model:SetAttribute("Health", IMPOUND_MIN_HEALTH)
			end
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

	-- Keep the saved record close to the live car, so a crash or a server that dies mid-session loses little
	task.spawn(function()
		while true do
			task.wait(20)
			for player, model in owned do
				if model.Parent then
					saveCondition(player, model)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		despawn(player)
		hornLastStart[player] = nil
	end)
	local function onPlayerAdded(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			despawn(player)
		end)
		-- A job-locked vehicle (the Plow Truck) goes away when you quit or change that job
		player:GetAttributeChangedSignal("Job"):Connect(function()
			local model = owned[player]
			local config = if model then Vehicles.byId[tostring(model:GetAttribute("VehicleId"))] else nil
			if config and config.job and player:GetAttribute("Job") ~= config.job then
				despawn(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return VehicleService
