--!strict
-- Keybinds are listed in Shared/Controls.luau; keep it in sync.
-- Driving (this client simulates the car it's driving), the dashboard (VehicleDash), turn signals, headlights,
-- handbrake, exit-the-car, and the vehicle spawn (V) and dealership menus. The light visuals live in VehicleLights.
--
-- Keys: , left signal  . right signal  Z hazards  [ headlights  Space handbrake (hold)  hold F exit
--       X horn  L lights  H siren  Q tone  ] scene lights (emergency vehicles)  V vehicles

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local UI = require(script.Parent:WaitForChild("UI"))
local KeysUI = require(script.Parent:WaitForChild("KeysUI"))
local VehicleDash = require(script.Parent:WaitForChild("VehicleDash"))
local Vehicles = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Vehicles"))
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))
local Siren = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Siren"))
local VehicleLighting = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("VehicleLighting"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local vehicleAction = remotes:WaitForChild("VehicleAction") :: RemoteEvent
local privateStatus = remotes:WaitForChild("PrivateStatus") :: RemoteEvent
local payFines = remotes:WaitForChild("PayFines") :: RemoteEvent
local towRequest = remotes:WaitForChild("TowRequest") :: RemoteEvent

local player = Players.LocalPlayer

local K = Vehicles.SCALE -- vehicles are K times bigger than true size (Shared/Vehicles)
-- Wheelbase grows by K, so tan(angle) x K keeps the turn radius in studs (and lateral accel) as before. The servo limit is +-40.
local MAX_STEER = math.atan(math.tan(math.rad(32)) * K)
local REVERSE_SPEED = 30
-- Torques x K: force = torque / wheel radius, and the radius grew by K, so acceleration in studs/s^2 is unchanged
local DRIVE_TORQUE = 4000 * K
local BRAKE_TORQUE = 9000 * K
local COAST_TORQUE = 250 * K
local Weather = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weather"))
local LIMP_SPEED_MULT = 0.45 -- top speed multiplier while the car is in limp mode (Health < 35)

local HANDBRAKE_TORQUE = 30000 * K -- rear wheels locked, and all four when stopped
local HANDBRAKE_HOLD_SPEED = 3 -- below this (studs/s) the handbrake holds the whole car
local HANDBRAKE_GRIP = 0.55 -- rear wheel friction multiplier while the handbrake is held
local EXIT_HOLD = 0.5 -- seconds of holding F to get out
local SEND_GAP = 0.12 -- shortest time between brake / reverse / handbrake messages
local RECONCILE_GAP = 0.75 -- re-send if the server's copy still disagrees after this long

-- Driving ------------------------------------------------------------------

local gui = UI.screen("Vehicles")

local currentCar: () -> (VehicleSeat?, Model?)

-- Horn works in any car you drive: hold the button (or X). Tap or hold; release stops it.
local hornDown = false
local function setHorn(down: boolean)
	if down == hornDown then
		return
	end
	if down then
		local _, car = currentCar()
		if not car then
			return
		end
	end
	hornDown = down
	vehicleAction:FireServer("horn", down)
end

-- Handbrake: held with Space (ContextActionService, only while driving) or the phone button
local handbrakeHeld = false

-- Exit: hold F for EXIT_HOLD seconds, or the Exit button. A ProximityPrompt that triggers or starts its hold
-- during the same F press wins (F is also the prompt key), and cuffed or jailed players never get out this way.
local exitHoldStart: number? = nil
local exitCancelled = false

local function mayExit(): boolean
	return player:GetAttribute("Cuffed") ~= true and player:GetAttribute("InCustody") ~= true
end

local function exitCar()
	local _, car = currentCar()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (car and humanoid and mayExit()) then
		return
	end
	-- Same path as pressing jump, so CuffController's "no jumping, no climbing out of a seat" still applies.
	-- The default controls write Jump every rendered frame, so set it right before physics for a few steps.
	task.spawn(function()
		for _ = 1, 10 do
			RunService.PreSimulation:Wait()
			if humanoid.SeatPart == nil or not mayExit() then
				break
			end
			humanoid.Jump = true
		end
	end)
end

local function doAction(id: string, down: boolean)
	local _, car = currentCar()
	if not car then
		return
	end
	if id == "horn" then
		setHorn(down)
		return
	elseif id == "handbrake" then
		handbrakeHeld = down
		return
	elseif not down then
		return
	end
	local police = car:GetAttribute("Police") == true
	if id == "signalL" then
		vehicleAction:FireServer("signal", "left")
	elseif id == "signalR" then
		vehicleAction:FireServer("signal", "right")
	elseif id == "hazard" then
		vehicleAction:FireServer("signal", "hazard")
	elseif id == "head" then
		vehicleAction:FireServer("headlights")
	elseif id == "exit" then
		exitCar()
	elseif police and (id == "lights" or id == "siren" or id == "scene") then
		vehicleAction:FireServer(id)
	elseif police and id == "tone" then
		vehicleAction:FireServer("tone")
	end
end

local dash = VehicleDash.new(gui, doAction)
UI.onCompactChanged(function()
	-- The held buttons go away with the old dash, so their release would never arrive
	handbrakeHeld = false
	setHorn(false)
	dash.destroy()
	dash = VehicleDash.new(gui, doAction)
end)

function currentCar(): (VehicleSeat?, Model?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat and seat:IsA("VehicleSeat") and seat.Parent and CollectionService:HasTag(seat.Parent, "OCVehicle") then
		return seat, seat.Parent :: Model
	end
	return nil, nil
end

-- The motors, steering servos and rear wheels of the car being driven, found once instead of every frame
type Rig = {
	car: Model,
	motors: { HingeConstraint },
	rearMotors: { HingeConstraint },
	steers: { HingeConstraint },
	rearWheels: { BasePart },
	saved: { [BasePart]: { props: PhysicalProperties? } }, -- rear wheel properties before the handbrake
	gripped: boolean,
	scannedAt: number,
}
local rig: Rig? = nil

local function scanRig(car: Model): Rig
	local found: Rig = { car = car, motors = {}, rearMotors = {}, steers = {}, rearWheels = {}, saved = {}, gripped = false, scannedAt = os.clock() }
	for _, item in car:GetDescendants() do
		if item:IsA("HingeConstraint") then
			if item.Name == "Motor" then
				table.insert(found.motors, item)
				local wheel = item.Parent
				if wheel and wheel:IsA("BasePart") and wheel.Name == "RearWheel" then
					table.insert(found.rearMotors, item)
					table.insert(found.rearWheels, wheel)
				end
			elseif item.Name == "Steer" then
				table.insert(found.steers, item)
			end
		end
	end
	return found
end

-- Lower or restore the rear wheels' grip. Restoring puts back exactly what was there.
local function setGrip(r: Rig, on: boolean)
	if on == r.gripped then
		return
	end
	r.gripped = on
	if on then
		for _, wheel in r.rearWheels do
			local original = wheel.CustomPhysicalProperties
			r.saved[wheel] = { props = original }
			if original then
				wheel.CustomPhysicalProperties = PhysicalProperties.new(original.Density, original.Friction * HANDBRAKE_GRIP, original.Elasticity, original.FrictionWeight, original.ElasticityWeight)
			end
		end
	else
		for wheel, before in r.saved do
			wheel.CustomPhysicalProperties = before.props :: any
		end
		table.clear(r.saved)
	end
end

local FLAT_STEER = math.rad(5) -- how far a flat tire turns the wheels on its own

local function drive(seat: VehicleSeat, car: Model, r: Rig): (number, boolean, boolean)
	local chassis = car.PrimaryPart
	if not chassis then
		return 0, false, false
	end
	local maxSpeed = (car:GetAttribute("MaxSpeed") :: number?) or 90
	local radius = (car:GetAttribute("WheelRadius") :: number?) or 1.4
	local throttle = seat.ThrottleFloat
	local steer = seat.SteerFloat
	local speed = chassis.AssemblyLinearVelocity:Dot(chassis.CFrame.LookVector) -- + forward
	-- VehicleCareService: damaged cars crawl, out-of-fuel / wrecked cars can't accelerate (braking still works)
	if car:GetAttribute("Limp") == true then
		maxSpeed *= LIMP_SPEED_MULT
	end
	-- RoadService: snowy segments slow cars down (SpeedScale 0..1, unset elsewhere)
	local scale = car:GetAttribute("SpeedScale")
	if typeof(scale) == "number" then
		maxSpeed *= math.clamp(scale, 0.2, 1)
	end
	-- EquipmentService: spike strips. A flat car is slow and drags to one side
	local flatPull = 0
	local flatSpeed = car:GetAttribute("FlatSpeed")
	if car:GetAttribute("FlatTires") == true and typeof(flatSpeed) == "number" then
		maxSpeed *= math.clamp(flatSpeed, 0.2, 1)
		flatPull = ((car:GetAttribute("FlatPull") :: number?) or 0) * FLAT_STEER * math.clamp(math.abs(speed) / 20, 0, 1)
	end
	-- Wet roads (workspace RoadWet 0/1/2): milder top speed, acceleration and steering. Feel only, no control is gated.
	local wetLevel = workspace:GetAttribute("RoadWet")
	local wet = Weather.wetFeel[(if typeof(wetLevel) == "number" then math.clamp(math.floor(wetLevel), 0, 2) else 0) + 1]
	maxSpeed *= wet.maxSpeed
	if car:GetAttribute("Disabled") == true and not (throttle < 0 and speed > 3) then
		throttle = 0
	end

	local target, torque
	local braking, reversing = false, false
	if throttle > 0 then
		target, torque = maxSpeed * throttle, DRIVE_TORQUE * wet.torque
	elseif throttle < 0 then
		if speed > 3 then
			target, torque = 0, BRAKE_TORQUE
			braking = true
		else
			target, torque = -REVERSE_SPEED, DRIVE_TORQUE
			reversing = true
		end
	else
		target, torque = 0, COAST_TORQUE
	end

	-- Wheels roll forward (-Z) when spinning negative around their X axis
	local angular = -target / radius
	-- Less steering at speed so it doesn't flip
	local steerAngle = -flatPull - steer * MAX_STEER * wet.steer * (1 - math.clamp(math.abs(speed) / maxSpeed, 0, 1) * 0.6)

	-- Streamed-in wheels can arrive late: look again now and then until all four are found
	if #r.motors < 4 and os.clock() - r.scannedAt > 0.5 then
		local fresh = scanRig(car)
		r.motors, r.rearMotors, r.steers, r.rearWheels, r.scannedAt = fresh.motors, fresh.rearMotors, fresh.steers, fresh.rearWheels, fresh.scannedAt
	end

	for _, motor in r.motors do
		motor.AngularVelocity = angular
		motor.MotorMaxTorque = torque
	end
	for _, servo in r.steers do
		servo.TargetAngle = math.deg(steerAngle)
	end

	-- Handbrake: rear wheels locked and a bit slippery; it holds the whole car when it is nearly stopped
	setGrip(r, handbrakeHeld)
	if handbrakeHeld then
		for _, motor in r.rearMotors do
			motor.AngularVelocity = 0
			motor.MotorMaxTorque = HANDBRAKE_TORQUE
		end
		if math.abs(speed) < HANDBRAKE_HOLD_SPEED then
			for _, motor in r.motors do
				motor.AngularVelocity = 0
				motor.MotorMaxTorque = HANDBRAKE_TORQUE
			end
		end
	end
	return speed, braking, reversing
end

-- Brake / reverse / handbrake -> the server (for everyone else's lights). Sent only when they change, no faster
-- than SEND_GAP; every frame checks again so the final state always gets out, and a copy the server still
-- disagrees with later is sent again. The driver's own lights read the Local* attributes instead.
local sent = { brake = false, reverse = false, handbrake = false }
local lastSend = 0

local function pushDriveState(car: Model, brake: boolean, reverse: boolean, handbrake: boolean, now: number)
	car:SetAttribute(VehicleLighting.LOCAL_BRAKE, brake)
	car:SetAttribute(VehicleLighting.LOCAL_REVERSE, reverse)
	car:SetAttribute(VehicleLighting.LOCAL_HANDBRAKE, handbrake)
	local differs = brake ~= sent.brake or reverse ~= sent.reverse or handbrake ~= sent.handbrake
	if not differs and now - lastSend >= RECONCILE_GAP then
		differs = car:GetAttribute("Brake") ~= brake or car:GetAttribute("Reverse") ~= reverse or car:GetAttribute("Handbrake") ~= handbrake
	end
	if differs and now - lastSend >= SEND_GAP then
		sent.brake, sent.reverse, sent.handbrake = brake, reverse, handbrake
		lastSend = now
		vehicleAction:FireServer("drive", brake, reverse, handbrake)
	end
end

-- Hide the seat prompts of the car you're sitting in (they'd float over your view).
-- Local only: the server still decides which seats are free.
local hiddenIn: Model? = nil
local function setSeatPrompts(car: Model, visible: boolean)
	for _, child in car:GetChildren() do
		if child:IsA("Seat") or child:IsA("VehicleSeat") then
			local prompt = child:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.Enabled = visible and (child :: Seat).Occupant == nil
			end
		end
	end
end

-- Space is the handbrake only while sitting in a driver seat; everywhere else it still jumps
local HANDBRAKE_ACTION = "OCHandbrake"
local function onHandbrakeKey(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		handbrakeHeld = true
	else
		handbrakeHeld = false
	end
	return Enum.ContextActionResult.Sink
end

local activeCar: Model? = nil
local cancelState = VehicleLighting.newCancel()

local function enterCar(car: Model)
	activeCar = car
	rig = scanRig(car)
	sent.brake, sent.reverse, sent.handbrake = false, false, false
	lastSend = 0
	handbrakeHeld = false
	cancelState = VehicleLighting.newCancel()
	ContextActionService:BindActionAtPriority(HANDBRAKE_ACTION, onHandbrakeKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Space)
end

-- Left the seat (or the car went away): put grip back exactly, clear local flags, let go of horn and exit
local function leaveCar()
	ContextActionService:UnbindAction(HANDBRAKE_ACTION)
	handbrakeHeld = false
	local r = rig
	if r then
		setGrip(r, false)
	end
	rig = nil
	local car = activeCar
	activeCar = nil
	if car then
		car:SetAttribute(VehicleLighting.LOCAL_BRAKE, nil)
		car:SetAttribute(VehicleLighting.LOCAL_REVERSE, nil)
		car:SetAttribute(VehicleLighting.LOCAL_HANDBRAKE, nil)
	end
	exitHoldStart = nil
	exitCancelled = false
	dash.setExitProgress(0)
	if hornDown then
		hornDown = false
		vehicleAction:FireServer("horn", false)
	end
	dash.hide()
end

RunService.Heartbeat:Connect(function(dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seatPart = humanoid and humanoid.SeatPart
	local sittingIn = if seatPart and seatPart.Parent and CollectionService:HasTag(seatPart.Parent, "OCVehicle") then seatPart.Parent :: Model else nil
	if sittingIn ~= hiddenIn then
		if hiddenIn and hiddenIn.Parent then
			setSeatPrompts(hiddenIn, true)
		end
		if sittingIn then
			setSeatPrompts(sittingIn, false)
		end
		hiddenIn = sittingIn
	end

	local seat, car = currentCar()
	if activeCar and activeCar ~= car then
		leaveCar()
	end
	if not (seat and car) then
		return
	end
	if activeCar ~= car then
		enterCar(car)
	end
	local r = rig
	if not r then
		return
	end

	local now = os.clock()
	local speed, braking, reversing = drive(seat, car, r)
	pushDriveState(car, braking, reversing, handbrakeHeld, now)

	-- Turn signal cancels itself after a real turn, once the wheel is straight again
	local signal = car:GetAttribute("Signal")
	local chassis = car.PrimaryPart
	if chassis and VehicleLighting.stepCancel(cancelState, dt, tostring(signal), seat.SteerFloat, chassis.AssemblyAngularVelocity.Y, speed) then
		vehicleAction:FireServer("signalcancel", signal)
		cancelState.turned = 0
		cancelState.straight = 0
	end

	-- Holding F
	local started = exitHoldStart
	if started then
		local fraction = (now - started) / EXIT_HOLD
		dash.setExitProgress(if exitCancelled then 0 else fraction)
		if fraction >= 1 then
			exitHoldStart = nil
			dash.setExitProgress(0)
			if not exitCancelled then
				exitCar()
			end
		end
	end

	dash.update(car, {
		speed = speed,
		throttle = seat.ThrottleFloat,
		headMode = VehicleLighting.asHeadMode(car:GetAttribute("HeadMode")),
	})
end)

local function cancelExitHold()
	if exitHoldStart then
		exitCancelled = true
		dash.setExitProgress(0)
	end
end
ProximityPromptService.PromptTriggered:Connect(cancelExitHold)
ProximityPromptService.PromptButtonHoldBegan:Connect(cancelExitHold)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.F then
		local _, car = currentCar()
		if car and mayExit() then
			exitHoldStart = os.clock()
			exitCancelled = false
		end
	elseif key == Enum.KeyCode.Comma then
		doAction("signalL", true)
	elseif key == Enum.KeyCode.Period then
		doAction("signalR", true)
	elseif key == Enum.KeyCode.Z then
		doAction("hazard", true)
	elseif key == Enum.KeyCode.LeftBracket then
		doAction("head", true)
	elseif key == Enum.KeyCode.RightBracket then
		doAction("scene", true)
	elseif key == Enum.KeyCode.L then
		doAction("lights", true)
	elseif key == Enum.KeyCode.H then
		doAction("siren", true)
	elseif key == Enum.KeyCode.Q then
		doAction("tone", true)
	elseif key == Enum.KeyCode.X then
		setHorn(true)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.X then
		setHorn(false)
	elseif input.KeyCode == Enum.KeyCode.F then
		exitHoldStart = nil
		exitCancelled = false
		dash.setExitProgress(0)
	end
end)

-- Siren tones: the server sets SirenTone and plays the sound; each client sweeps the pitch locally
-- so a wail or yelp doesn't need constant property replication.
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for _, car in CollectionService:GetTagged("OCVehicle") do
		if car:GetAttribute("Siren") == true then
			local tone = Siren.toneById[tostring(car:GetAttribute("SirenTone"))]
			local chassis = car:IsA("Model") and car.PrimaryPart
			local sound = chassis and chassis:FindFirstChild("Siren")
			if tone and sound and sound:IsA("Sound") then
				sound.PlaybackSpeed = Siren.speedAt(tone, now)
			end
		end
	end
end)

-- Menus -----------------------------------------------------------------------

local function myTeamId(): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

local function owns(id: string): boolean
	local list = player:GetAttribute("OwnedVehicles")
	if typeof(list) ~= "string" then
		return false
	end
	return table.find(string.split(list, ","), id) ~= nil
end

local function nearPad(): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local teamId = myTeamId()
	if not root or not root:IsA("BasePart") or not teamId then
		return false
	end
	local deskExists = false
	for _, desk in CollectionService:GetTagged("FleetDesk") do
		if desk:IsA("BasePart") and desk:GetAttribute("Team") == teamId then
			deskExists = true
			if (desk.Position - root.Position).Magnitude < 22 then
				return true
			end
		end
	end
	if deskExists then
		return false -- agency vehicles come from the fleet officer only
	end
	for _, pad in CollectionService:GetTagged("VehicleSpawn") do
		if pad:IsA("BasePart") and (pad.Position - root.Position).Magnitude < Vehicles.SPAWN_RANGE then
			if pad:GetAttribute("Owner") == player.UserId then
				return true -- your home's parking pad
			end
			local teams = pad:GetAttribute("Teams")
			if typeof(teams) == "string" and table.find(string.split(teams:gsub("%s", ""), ","), teamId) then
				return true
			end
		end
	end
	return false
end

-- My cars' plates, registration and unpaid camera fines (private, sent by VehicleRecords)
local myVehicles: { any } = {}
local towOpen = false -- I have a tow request open (sent by TowService)
privateStatus.OnClientEvent:Connect(function(status: unknown)
	local list = if typeof(status) == "table" then (status :: any).vehicles else nil
	myVehicles = if typeof(list) == "table" then list else {}
	local tow = if typeof(status) == "table" then (status :: any).tow else nil
	towOpen = typeof(tow) == "table" and (tow :: any).open == true
end)

-- The dealer (Browse / Purchase / Spawn) lives in DealerController. V and the Vehicles button ask it to toggle through
-- this BindableEvent, and its Spawn tab asks for this panel (keys, fines, tow, recover) through OpenGarage.
local toggleDealer = Instance.new("BindableEvent")
toggleDealer.Name = "ToggleDealer"
toggleDealer.Parent = gui
local openGarage = Instance.new("BindableEvent")
openGarage.Name = "OpenGarage"
openGarage.Parent = gui

local spawnMenu, spawnList = UI.panel(gui, "Garage")

local function openSpawnMenu()
	local teamId = myTeamId()
	if not teamId then
		return
	end
	UI.clear(spawnList)
	local atPad = nearPad()
	if not atPad then
		UI.label(spawnList, if teamId == "Civilian" then "Go to one of your team's yellow vehicle pads to spawn." else "Talk to the fleet officer at your station to get a vehicle.", 14)
	end
	for _, config in Vehicles.list do
		if not Vehicles.allowed(config, teamId) or (config.job and player:GetAttribute("Job") ~= config.job) then
			continue
		end
		local locked = config.price > 0 and not owns(config.id)
		local text = if locked then `{config.name}  ·  buy at Greenville Motors` else config.name
		local b = UI.button(spawnList, text, function()
			vehicleAction:FireServer("spawn", config.id)
			spawnMenu.Visible = false
		end, if locked or not atPad then UI.DARK else UI.ACCENT)
		b.AutoButtonColor = not locked and atPad
		b.Active = not locked and atPad
		if locked or not atPad then
			b.TextColor3 = UI.MUTED
		end
	end
	if #myVehicles > 0 then
		UI.label(spawnList, "Fines", 15, UI.TEXT)
		local owed = 0
		for _, v in myVehicles do
			local unpaid = tonumber(v.unpaid) or 0
			owed += tonumber(v.owed) or 0
			local line = `{tostring(v.name)}  {tostring(v.plate)}  {string.upper(tostring(v.registration))}`
			if unpaid > 0 then
				line ..= `  ·  {unpaid} camera fine(s), {UI.money(tonumber(v.owed) or 0)}`
			elseif (tonumber(v.owed) or 0) > 0 then
				line ..= `  ·  {UI.money(tonumber(v.owed) or 0)} owed (tow / repair bill)`
			end
			local flagged = v.registration ~= "valid"
			if v.impounded == true then
				line ..= `  ·  IMPOUNDED (release {UI.money(Economy.IMPOUND_FEE)} at the Impound Lot)`
				flagged = true
			elseif v.towedTo == "repair" then
				line ..= "  ·  at Greenville Auto Repair (free to take back)"
			end
			UI.label(spawnList, line, 13, if flagged then UI.BAD else UI.MUTED)
		end
		if owed > 0 then
			UI.button(spawnList, `Pay all ({UI.money(owed)})`, function()
				payFines:FireServer()
				spawnMenu.Visible = false
			end, UI.GOOD)
		end
	end
	KeysUI.render(spawnList, openSpawnMenu)
	UI.button(spawnList, "Flip my vehicle", function()
		vehicleAction:FireServer("flip")
	end)
	UI.button(spawnList, `Recover my vehicle ({UI.money(Economy.RECOVERY_PRICE)})`, function()
		vehicleAction:FireServer("recover")
		spawnMenu.Visible = false
	end)
	if towOpen then
		UI.button(spawnList, "Cancel tow request", function()
			towRequest:FireServer("cancel")
			spawnMenu.Visible = false
		end, UI.DARK)
	else
		UI.button(spawnList, `Request tow ({UI.money(Economy.TOW_REQUEST_PRICE)}, paid on delivery)`, function()
			towRequest:FireServer("request")
			spawnMenu.Visible = false
		end)
	end
	UI.button(spawnList, "Despawn my vehicle", function()
		vehicleAction:FireServer("despawn")
		spawnMenu.Visible = false
	end, UI.BAD)
	spawnMenu.Visible = true
end

KeysUI.onChange(function()
	if spawnMenu.Visible then
		openSpawnMenu()
	end
end)

openGarage.Event:Connect(function()
	if spawnMenu.Visible then
		spawnMenu.Visible = false
	else
		openSpawnMenu()
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.V then
		toggleDealer:Fire()
	end
end)

-- Mobile / mouse users get a button too
local vButton = Instance.new("TextButton")
vButton.AnchorPoint = Vector2.new(0, 1)
vButton.Position = UDim2.new(0, 184, 1, -16)
vButton.Size = UDim2.fromOffset(120, 36)
vButton.BackgroundColor3 = UI.PANEL
vButton.Text = "Vehicles (V)"
vButton.TextColor3 = UI.TEXT
vButton.TextSize = 14
vButton.Font = Enum.Font.GothamMedium
vButton.Parent = gui
UI.corner(vButton)
UI.dockInBar(vButton, 8) -- phones: joins the Menu grid instead of sitting under the thumbstick
vButton.Activated:Connect(function()
	toggleDealer:Fire()
end)

task.spawn(function()
	while true do
		vButton.Visible = player.Character ~= nil and not player:GetAttribute("InCustody")
		task.wait(0.5)
	end
end)
