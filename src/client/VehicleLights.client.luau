--!strict
-- Draws every vehicle's lights: headlights, turn signals, brake / reverse lamps, emergency light
-- patterns, scene lights, plus the engine pitch and the in-car signal tick.
-- State comes from attributes on the car model (see Shared/VehicleLighting); this script only looks.
-- Each car's light parts are found once (and when parts stream in or out), never per frame, and cars
-- far from the camera are skipped. Blinks and patterns use workspace:GetServerTimeNow() so every client agrees.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local VehicleLighting = require(Shared:WaitForChild("VehicleLighting"))
local Siren = require(Shared:WaitForChild("Siren"))

local player = Players.LocalPlayer
local LC = VehicleLighting.COLORS
local NEON = Enum.Material.Neon
local PLASTIC = Enum.Material.SmoothPlastic
local NEAR_DISTANCE = 350 -- studs from the camera; farther cars are left alone

type Entry = {
	part: BasePart,
	info: VehicleLighting.PartInfo,
	state: number, -- last look written (-1 = nothing yet)
	onColor: Color3, -- lit color of a flashing zone
	amber: boolean, -- turn lamp with its own amber lens: no white running light
	offColor: Color3,
	ownOff: Color3?, -- the model's own unlit lamp color, if it has one
	glows: { Light }, -- old maps: a PointLight inside the lamp itself
}

type Car = {
	model: Model,
	entries: { Entry },
	byPart: { [BasePart]: Entry },
	groups: { [string]: { Light } }, -- head, scene, spot, glowRed, glowBlue, reverse
	lightState: { [string]: number }, -- last state written per light group
	hasRear: boolean,
	near: boolean,
	idle: boolean, -- everything already written as off
	engine: Sound?,
	conns: { RBXScriptConnection },
}

local cars: { [Model]: Car } = {}
local carList: { Car } = {}
local reduced = GuiService.ReducedMotionEnabled
GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
	reduced = GuiService.ReducedMotionEnabled
end)

-- Scanning --------------------------------------------------------------------------------------

local function rebuildFlags(car: Car)
	car.hasRear = false
	for _, e in car.entries do
		if e.info.role == "zone" and e.info.zone == "Rear" then
			car.hasRear = true
		end
	end
end

local function addPart(car: Car, part: BasePart)
	if car.byPart[part] then
		return
	end
	local info = VehicleLighting.partInfo(part.Name)
	if not info then
		return
	end
	local attr = part:GetAttribute("OnColor")
	local onColor = if typeof(attr) == "Color3" then attr elseif info.color == "blue" then LC.blueOn else LC.redOn
	local off = part:GetAttribute("OffColor") -- unlit color on models that need their own
	local tail = info.role == "brakeL" or info.role == "brakeR" or info.role == "tail"
	local offColor = if typeof(off) == "Color3" then off elseif tail then LC.brakeOff else onColor:Lerp(LC.zoneOffMix, VehicleLighting.ZONE_OFF_MIX)
	local entry: Entry = {
		part = part,
		info = info,
		amber = part:GetAttribute("Amber") == true,
		state = -1,
		onColor = onColor,
		offColor = offColor,
		ownOff = if typeof(off) == "Color3" then off else nil,
		glows = {},
	}
	for _, child in part:GetChildren() do
		if child:IsA("PointLight") and (info.role == "zone" or info.role == "legacy") then
			table.insert(entry.glows, child)
		end
	end
	car.byPart[part] = entry
	table.insert(car.entries, entry)
	car.idle = false
	rebuildFlags(car)
end

local function addLight(car: Car, light: Light)
	local parent = light.Parent
	local group = parent and VehicleLighting.lightGroup(parent.Name)
	if not group then
		return
	end
	local list = car.groups[group]
	if not list then
		list = {}
		car.groups[group] = list
	end
	if not table.find(list, light) then
		table.insert(list, light)
	end
	car.lightState[group] = -1
	car.idle = false
end

local function addGlowToEntry(car: Car, light: PointLight)
	local parent = light.Parent
	if not parent or not parent:IsA("BasePart") then
		return
	end
	local entry = car.byPart[parent]
	if entry and (entry.info.role == "zone" or entry.info.role == "legacy") and not table.find(entry.glows, light) then
		table.insert(entry.glows, light)
	end
end

local function onAdded(car: Car, item: Instance)
	if item:IsA("BasePart") then
		addPart(car, item)
	elseif item:IsA("Light") then
		addLight(car, item)
		if item:IsA("PointLight") then
			addGlowToEntry(car, item)
		end
	elseif item:IsA("Sound") and item.Name == "Engine" and item.Parent == car.model.PrimaryPart then
		car.engine = item
	end
end

local function onRemoving(car: Car, item: Instance)
	if item:IsA("BasePart") then
		local entry = car.byPart[item]
		if entry then
			car.byPart[item] = nil
			local index = table.find(car.entries, entry)
			if index then
				table.remove(car.entries, index)
			end
			rebuildFlags(car)
		end
	elseif item:IsA("Light") then
		for _, list in car.groups do
			local index = table.find(list, item)
			if index then
				table.remove(list, index)
			end
		end
	elseif item == car.engine then
		car.engine = nil
	end
end

local function register(model: Instance)
	if not model:IsA("Model") or cars[model] then
		return
	end
	local car: Car = {
		model = model,
		entries = {},
		byPart = {},
		groups = {},
		lightState = {},
		hasRear = false,
		near = false,
		idle = false,
		engine = nil,
		conns = {},
	}
	cars[model] = car
	table.insert(carList, car)
	-- One scan now; parts that stream in later arrive through DescendantAdded
	for _, item in model:GetDescendants() do
		onAdded(car, item)
	end
	table.insert(car.conns, model.DescendantAdded:Connect(function(item)
		onAdded(car, item)
	end))
	table.insert(car.conns, model.DescendantRemoving:Connect(function(item)
		onRemoving(car, item)
	end))
end

local function unregister(model: Instance)
	local car = if model:IsA("Model") then cars[model] else nil
	if not car then
		return
	end
	for _, c in car.conns do
		c:Disconnect()
	end
	cars[car.model] = nil
	local index = table.find(carList, car)
	if index then
		table.remove(carList, index)
	end
end

CollectionService:GetInstanceAddedSignal("OCVehicle"):Connect(register)
CollectionService:GetInstanceRemovedSignal("OCVehicle"):Connect(unregister)
for _, model in CollectionService:GetTagged("OCVehicle") do
	register(model)
end

-- Drawing ---------------------------------------------------------------------------------------

-- Writes a look only when it changed
local function look(e: Entry, code: number, material: Enum.Material, color: Color3, transparency: number?)
	if e.state == code then
		return
	end
	e.state = code
	local part = e.part
	part.Material = material
	part.Color = color
	if transparency then
		part.Transparency = transparency
	end
end

local function setLights(car: Car, group: string, state: number, apply: (Light, number) -> ())
	if car.lightState[group] == state then
		return
	end
	car.lightState[group] = state
	local list = car.groups[group]
	if list then
		for _, light in list do
			apply(light, state)
		end
	end
end

local function applyHead(light: Light, level: number)
	light.Enabled = level > 0
	if level > 0 and light:IsA("SpotLight") then
		local beam = VehicleLighting.BEAM[level]
		light.Range = beam.range
		light.Brightness = beam.brightness
		light.Angle = beam.angle
	end
end

local function applyEnabled(light: Light, state: number)
	light.Enabled = state > 0
end

-- Local override for the car you drive (instant), the server's attribute for everyone else
local function flag(car: Car, localName: string, name: string): boolean
	local l = car.model:GetAttribute(localName)
	if typeof(l) == "boolean" then
		return l
	end
	return car.model:GetAttribute(name) == true
end

local function draw(car: Car, now: number)
	local model = car.model
	local signal = model:GetAttribute("Signal")
	local head = model:GetAttribute("Headlights")
	local level = if typeof(head) == "number" then math.clamp(math.floor(head), 0, 2) else 0
	local mode = VehicleLighting.asLightMode(model:GetAttribute("LightMode"), model:GetAttribute("Lights"))
	local scene = model:GetAttribute("Scene") == true
	local brake = flag(car, VehicleLighting.LOCAL_BRAKE, "Brake")
	local reverse = flag(car, VehicleLighting.LOCAL_REVERSE, "Reverse")
	local handbrake = flag(car, VehicleLighting.LOCAL_HANDBRAKE, "Handbrake")
	local signaling = signal == "left" or signal == "right" or signal == "hazard"

	if signal ~= "left" and signal ~= "right" and signal ~= "hazard" and level == 0 and mode == "off" and not scene and not brake and not reverse and not handbrake then
		if car.idle then
			return
		end
		car.idle = true
	else
		car.idle = false
	end

	local blink = VehicleLighting.signalOn(now)
	local leftBlink = VehicleLighting.signalSide(signal, "left")
	local rightBlink = VehicleLighting.signalSide(signal, "right")
	local braking = brake or handbrake
	local redLit, blueLit = false, false

	for _, e in car.entries do
		local role = e.info.role
		if role == "head" then
			if level == 0 then
				look(e, 0, PLASTIC, e.ownOff or LC.headOff)
			elseif level == 1 then
				look(e, 1, NEON, LC.headLow)
			else
				look(e, 2, NEON, LC.headHigh)
			end
		elseif role == "signalL" or role == "signalR" then
			local mine = if role == "signalL" then leftBlink else rightBlink
			if mine then
				if blink then
					look(e, 3, NEON, LC.signalOn)
				else
					look(e, 0, PLASTIC, if e.amber then LC.signalAmber else LC.signalOff)
				end
			elseif level > 0 and not e.amber then
				look(e, 1, NEON, LC.signalRun)
			else
				look(e, 0, PLASTIC, if e.amber then LC.signalAmber else LC.signalOff)
			end
		elseif role == "brakeL" or role == "brakeR" or role == "tail" then
			local mine = if role == "brakeL" then leftBlink elseif role == "brakeR" then rightBlink else false
			if mine then
				-- a signal overrides the brake lamp on its own side
				if blink then
					look(e, 2, NEON, LC.brakeOn) -- rear signals blink red, like the real car
				elseif level > 0 then
					look(e, 1, NEON, LC.brakeDim)
				else
					look(e, 0, PLASTIC, e.offColor)
				end
			elseif braking then
				look(e, 2, NEON, LC.brakeOn)
			elseif level > 0 then
				look(e, 1, NEON, LC.brakeDim)
			else
				look(e, 0, PLASTIC, e.offColor)
			end
		elseif role == "reverse" then
			if reverse then
				look(e, 1, NEON, LC.reverseOn)
			else
				look(e, 0, PLASTIC, LC.reverseOff)
			end
		elseif role == "scene" or role == "spotLens" then
			if scene then
				look(e, 1, NEON, LC.sceneOn)
			else
				look(e, 0, PLASTIC, e.ownOff or LC.sceneOff)
			end
		elseif role == "zone" or role == "legacy" then
			local lit = VehicleLighting.zoneLit(e.info, mode, now, reduced, car.hasRear)
			if lit then
				if e.info.color == "red" then
					redLit = true
				else
					blueLit = true
				end
				look(e, 1, NEON, e.onColor, 0)
			else
				look(e, 0, PLASTIC, e.offColor, VehicleLighting.ZONE_OFF_TRANSPARENCY)
			end
			if #e.glows > 0 then
				for _, g in e.glows do
					g.Enabled = lit
				end
			end
		end
	end

	setLights(car, "head", level, applyHead)
	setLights(car, "reverse", if reverse then 1 else 0, applyEnabled)
	setLights(car, "scene", if scene then 1 else 0, applyEnabled)
	setLights(car, "spot", if scene then 1 else 0, applyEnabled)
	setLights(car, "glowRed", if redLit then 1 else 0, applyEnabled)
	setLights(car, "glowBlue", if blueLit then 1 else 0, applyEnabled)
	if signaling then
		car.idle = false
	end
end

-- Which cars are near the camera: checked a few times a second, not every frame
task.spawn(function()
	while true do
		local camera = workspace.CurrentCamera
		if camera then
			local from = camera.CFrame.Position
			for _, car in carList do
				local chassis = car.model.PrimaryPart
				local near = chassis ~= nil and (chassis.Position - from).Magnitude < NEAR_DISTANCE
				if near and not car.near then
					-- Coming back into range: write everything again
					for _, e in car.entries do
						e.state = -1
					end
					for group in car.lightState do
						car.lightState[group] = -1
					end
					car.idle = false
				end
				car.near = near
			end
		end
		task.wait(0.25)
	end
end)

-- Sounds ---------------------------------------------------------------------------------------

-- Turn signal click: only for people sitting in the car. Empty id = no Sound, nothing to play.
local tick: Sound? = nil
if Siren.SIGNAL_TICK_SOUND ~= "" then
	local sound = Instance.new("Sound")
	sound.Name = "SignalTick"
	sound.SoundId = Siren.SIGNAL_TICK_SOUND
	sound.Volume = Siren.SIGNAL_TICK_VOLUME
	sound.Parent = SoundService
	tick = sound
end
local lastBlink = false

local function myCar(): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local model = seat and seat.Parent
	if model and model:IsA("Model") and cars[model] then
		return model
	end
	return nil
end

RunService.Heartbeat:Connect(function()
	local now = workspace:GetServerTimeNow()
	for _, car in carList do
		if car.near then
			draw(car, now)
			local engine = car.engine
			local chassis = car.model.PrimaryPart
			if engine and chassis and engine.IsPlaying then
				local top = car.model:GetAttribute("MaxSpeed")
				local fraction = chassis.AssemblyLinearVelocity.Magnitude / (if typeof(top) == "number" and top > 0 then top else 90)
				engine.PlaybackSpeed = VehicleLighting.enginePitch(fraction)
				engine.Volume = VehicleLighting.engineVolume(fraction)
			end
		end
	end

	local blink = VehicleLighting.signalOn(now)
	if tick and blink and not lastBlink then
		local mine = myCar()
		local signal = mine and mine:GetAttribute("Signal")
		if signal == "left" or signal == "right" or signal == "hazard" then
			tick.TimePosition = 0
			tick:Play()
		end
	end
	lastBlink = blink
end)
