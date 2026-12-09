--!strict
-- Keybinds are listed in Shared/Controls.luau; keep it in sync.
-- Driving (this client simulates the car it's driving), flashing police lights for every car,
-- the speedometer, and the vehicle spawn (V) and dealership menus.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local UI = require(script.Parent:WaitForChild("UI"))
local KeysUI = require(script.Parent:WaitForChild("KeysUI"))
local Vehicles = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Vehicles"))
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))
local Siren = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Siren"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local vehicleAction = remotes:WaitForChild("VehicleAction") :: RemoteEvent
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent
local privateStatus = remotes:WaitForChild("PrivateStatus") :: RemoteEvent
local payFines = remotes:WaitForChild("PayFines") :: RemoteEvent
local towRequest = remotes:WaitForChild("TowRequest") :: RemoteEvent

local player = Players.LocalPlayer

local MAX_STEER = math.rad(32)
local REVERSE_SPEED = 30
local DRIVE_TORQUE = 4000
local BRAKE_TORQUE = 9000
local COAST_TORQUE = 250
local MPH = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Traffic")).MPH_PER_STUD -- studs/s to mph
local Weather = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weather"))
local LIMP_SPEED_MULT = 0.45 -- top speed multiplier while the car is in limp mode (Health < 35)
local LOW_FUEL = 15

-- Driving ------------------------------------------------------------------

local gui = UI.screen("Vehicles")

local speedo = Instance.new("TextLabel")
speedo.AnchorPoint = Vector2.new(1, 1)
speedo.Position = UDim2.new(1, -20, 1, -20)
speedo.Size = UDim2.fromOffset(170, 56)
speedo.BackgroundColor3 = UI.DARK
speedo.BackgroundTransparency = 0.2
speedo.TextColor3 = UI.TEXT
speedo.Font = Enum.Font.GothamBold
speedo.TextSize = 26
speedo.Visible = false
speedo.Parent = gui
UI.corner(speedo)

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(1, 1)
hint.Position = UDim2.new(1, -20, 1, -80)
hint.Size = UDim2.fromOffset(170, 22)
hint.BackgroundTransparency = 1
hint.TextColor3 = UI.MUTED
hint.Font = Enum.Font.Gotham
hint.TextSize = 14
hint.TextXAlignment = Enum.TextXAlignment.Right
hint.Size = UDim2.fromOffset(260, 22)
hint.Text = "L lights  H siren  Q tone  X horn"
hint.Visible = false
hint.Parent = gui

local currentCar: () -> (VehicleSeat?, Model?)

-- Lights / siren buttons next to the speedometer (police cars only). The keys still work.
local function carButton(text: string, action: string): TextButton
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(1, 1)
	b.Size = UDim2.fromOffset(64, 44)
	b.BackgroundColor3 = UI.DARK
	b.BackgroundTransparency = 0.2
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.Visible = false
	b.Parent = gui
	UI.corner(b)
	b.Activated:Connect(function()
		local _, car = currentCar()
		if car and car:GetAttribute("Police") then
			vehicleAction:FireServer(action)
		end
	end)
	return b
end
local lightsButton = carButton("Lights", "lights")
local sirenButton = carButton("Siren", "siren")
local toneButton = carButton("Tone", "tone")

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
local hornButton = carButton("Horn", "horn")
hornButton.Text = "Horn (X)"
hornButton.Size = UDim2.fromOffset(78, 44)
hornButton.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		setHorn(true)
	end
end)
hornButton.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		setHorn(false)
	end
end)

-- Fuel bar and health line (only for cars with Fuel / Health attributes)
local care = Instance.new("Frame")
care.AnchorPoint = Vector2.new(1, 1)
care.Position = UDim2.new(1, -20, 1, -106)
care.Size = UDim2.fromOffset(200, 44)
care.BackgroundTransparency = 1
care.Visible = false
care.Parent = gui

local fuelBack = Instance.new("Frame")
fuelBack.Size = UDim2.new(1, 0, 0, 18)
fuelBack.BackgroundColor3 = UI.DARK
fuelBack.BackgroundTransparency = 0.2
fuelBack.Parent = care
UI.corner(fuelBack, 4)

local fuelFill = Instance.new("Frame")
fuelFill.Size = UDim2.fromScale(1, 1)
fuelFill.BackgroundColor3 = UI.GOOD
fuelFill.BorderSizePixel = 0
fuelFill.Parent = fuelBack
UI.corner(fuelFill, 4)

local fuelText = Instance.new("TextLabel")
fuelText.Size = UDim2.fromScale(1, 1)
fuelText.BackgroundTransparency = 1
fuelText.TextColor3 = UI.TEXT
fuelText.Font = Enum.Font.GothamBold
fuelText.TextSize = 14
fuelText.ZIndex = 2
fuelText.Parent = fuelBack

local healthText = Instance.new("TextLabel")
healthText.Position = UDim2.fromOffset(0, 22)
healthText.Size = UDim2.new(1, 0, 0, 20)
healthText.BackgroundTransparency = 1
healthText.TextColor3 = UI.MUTED
healthText.Font = Enum.Font.GothamBold
healthText.TextSize = 14
healthText.TextXAlignment = Enum.TextXAlignment.Right
healthText.Parent = care

-- Desktop keeps the corner stack. On a phone it moves up so the jump button (bottom right) stays
-- clear, and the lights / siren buttons sit in a row to the left of the speedometer.
-- Button row, right to left: siren, lights, tone, horn (police cars); just the horn in other cars.
local dashPolice = false
local function layoutDash()
	local right, bottom, speedoWidth
	if UI.isCompact() then
		bottom = -130
		right = -16
		speedoWidth = 150
		speedo.Size = UDim2.fromOffset(150, 52)
		speedo.Position = UDim2.new(1, right, 1, bottom)
		care.Position = UDim2.new(1, -16, 1, bottom - 52 - 6)
		hint.Visible = false
	else
		bottom = -20
		right = -20
		speedoWidth = 170
		speedo.Size = UDim2.fromOffset(170, 56)
		speedo.Position = UDim2.new(1, right, 1, bottom)
		care.Position = UDim2.new(1, -20, 1, -106)
	end
	local x = right - speedoWidth - 6
	local order: { TextButton } = if dashPolice then { sirenButton, lightsButton, toneButton, hornButton } else { hornButton }
	for _, b in order do
		b.Position = UDim2.new(1, x, 1, bottom)
		x -= b.Size.X.Offset + 6
	end
end
layoutDash()
UI.onCompactChanged(layoutDash)

local function updateCare(car: Model)
	local fuel = car:GetAttribute("Fuel")
	local health = car:GetAttribute("Health")
	if typeof(fuel) ~= "number" or typeof(health) ~= "number" then
		care.Visible = false
		return
	end
	care.Visible = true
	fuelFill.Size = UDim2.fromScale(math.clamp(fuel / 100, 0, 1), 1)
	local low = fuel < LOW_FUEL
	fuelFill.BackgroundColor3 = if low then UI.BAD else UI.GOOD
	fuelText.Text = if fuel <= 0 then "NO FUEL" elseif low then `LOW FUEL {math.floor(fuel)}%` else `FUEL {math.floor(fuel)}%`

	local label = `HEALTH {math.ceil(health)}%`
	local color = UI.MUTED
	if health <= 0 then
		label ..= "  WRECKED"
		color = UI.BAD
	elseif car:GetAttribute("Limp") == true then
		label ..= "  LIMP MODE"
		color = Color3.fromRGB(240, 160, 40)
	end
	healthText.Text = label
	healthText.TextColor3 = color
end

function currentCar(): (VehicleSeat?, Model?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat and seat:IsA("VehicleSeat") and seat.Parent and CollectionService:HasTag(seat.Parent, "OCVehicle") then
		return seat, seat.Parent :: Model
	end
	return nil, nil
end

local function drive(seat: VehicleSeat, car: Model)
	local chassis = car.PrimaryPart
	if not chassis then
		return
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
	-- Wet roads (workspace RoadWet 0/1/2): milder top speed, acceleration and steering. Feel only, no control is gated.
	local wetLevel = workspace:GetAttribute("RoadWet")
	local wet = Weather.wetFeel[(if typeof(wetLevel) == "number" then math.clamp(math.floor(wetLevel), 0, 2) else 0) + 1]
	maxSpeed *= wet.maxSpeed
	if car:GetAttribute("Disabled") == true and not (throttle < 0 and speed > 3) then
		throttle = 0
	end

	local target, torque
	if throttle > 0 then
		target, torque = maxSpeed * throttle, DRIVE_TORQUE * wet.torque
	elseif throttle < 0 then
		if speed > 3 then
			target, torque = 0, BRAKE_TORQUE
		else
			target, torque = -REVERSE_SPEED, DRIVE_TORQUE
		end
	else
		target, torque = 0, COAST_TORQUE
	end

	-- Wheels roll forward (-Z) when spinning negative around their X axis
	local angular = -target / radius
	-- Less steering at speed so it doesn't flip
	local steerAngle = -steer * MAX_STEER * wet.steer * (1 - math.clamp(math.abs(speed) / maxSpeed, 0, 1) * 0.6)

	for _, item in car:GetDescendants() do
		if item:IsA("HingeConstraint") then
			if item.Name == "Motor" then
				item.AngularVelocity = angular
				item.MotorMaxTorque = torque
			elseif item.Name == "Steer" then
				item.TargetAngle = math.deg(steerAngle)
			end
		end
	end

	speedo.Text = `{math.floor(math.abs(speed) * MPH)} MPH`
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

RunService.Heartbeat:Connect(function()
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
	if seat and car then
		drive(seat, car)
		speedo.Visible = true
		local police = car:GetAttribute("Police") == true
		hint.Visible = police and not UI.isCompact()
		lightsButton.Visible = police
		sirenButton.Visible = police
		toneButton.Visible = police
		hornButton.Visible = true
		if police ~= dashPolice then
			dashPolice = police
			layoutDash()
		end
		local toneDef = Siren.toneById[tostring(car:GetAttribute("SirenTone"))]
		toneButton.Text = if toneDef then toneDef.name else "Tone"
		hornButton.BackgroundColor3 = if hornDown then UI.ACCENT else UI.DARK
		lightsButton.BackgroundColor3 = if car:GetAttribute("Lights") == true then UI.ACCENT else UI.DARK
		sirenButton.BackgroundColor3 = if car:GetAttribute("Siren") == true then UI.ACCENT else UI.DARK
		updateCare(car)
	else
		speedo.Visible = false
		hint.Visible = false
		lightsButton.Visible = false
		sirenButton.Visible = false
		toneButton.Visible = false
		hornButton.Visible = false
		if hornDown then
			hornDown = false
			vehicleAction:FireServer("horn", false)
		end
		care.Visible = false
	end
end)

-- Flashing lights on every police vehicle ---------------------------------------

task.spawn(function()
	local phase = false
	while true do
		phase = not phase
		for _, car in CollectionService:GetTagged("OCVehicle") do
			local on = car:GetAttribute("Lights") == true
			for _, name in { "LightRed", "LightBlue" } do
				local light = car:FindFirstChild(name)
				if light and light:IsA("BasePart") then
					local lit = on and ((name == "LightRed") == phase)
					light.Transparency = if lit then 0 else 0.6
					local glow = light:FindFirstChildOfClass("PointLight")
					if glow then
						glow.Enabled = lit
					end
				end
			end
		end
		task.wait(0.3)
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

local spawnMenu, spawnList = UI.panel(gui, "Vehicles")
local dealerMenu, dealerList = UI.panel(gui, "Greenville Motors")

local function openSpawnMenu()
	local teamId = myTeamId()
	if not teamId then
		return
	end
	UI.clear(spawnList)
	local atPad = nearPad()
	if not atPad then
		UI.label(spawnList, "Go to one of your team's yellow vehicle pads to spawn.", 14)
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

local function openDealer()
	UI.clear(dealerList)
	UI.label(dealerList, `Cash: {UI.money((player:GetAttribute("Cash") :: number?) or 0)}`, 15, UI.TEXT)
	for _, config in Vehicles.list do
		if config.price > 0 then
			local have = owns(config.id)
			local text = if have then `{config.name}  ·  owned` else `{config.name}  ·  {UI.money(config.price)}`
			UI.button(dealerList, text, function()
				if not have then
					vehicleAction:FireServer("buy", config.id)
					dealerMenu.Visible = false
				end
			end, if have then UI.DARK else UI.GOOD)
		end
	end
	dealerMenu.Visible = true
end

openMenu.OnClientEvent:Connect(function(name: unknown)
	if name == "Dealership" then
		openDealer()
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.V then
		if spawnMenu.Visible then
			spawnMenu.Visible = false
		else
			openSpawnMenu()
		end
	elseif input.KeyCode == Enum.KeyCode.L or input.KeyCode == Enum.KeyCode.H then
		local _, car = currentCar()
		if car and car:GetAttribute("Police") then
			vehicleAction:FireServer(if input.KeyCode == Enum.KeyCode.L then "lights" else "siren")
		end
	elseif input.KeyCode == Enum.KeyCode.Q then
		local _, car = currentCar()
		if car and car:GetAttribute("Police") then
			vehicleAction:FireServer("tone")
		end
	elseif input.KeyCode == Enum.KeyCode.X then
		setHorn(true)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.X then
		setHorn(false)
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
	if spawnMenu.Visible then
		spawnMenu.Visible = false
	else
		openSpawnMenu()
	end
end)

task.spawn(function()
	while true do
		vButton.Visible = player.Character ~= nil and not player:GetAttribute("InCustody")
		task.wait(0.5)
	end
end)
