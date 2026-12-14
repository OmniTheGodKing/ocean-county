--!strict
-- The driver's dashboard: a round speedometer (ticks, numbers, needle scaled to the car's top speed), big digital
-- MPH, gear letter, blinking turn arrows, indicator pills (headlights, high beam, handbrake, emergency lights,
-- siren and tone), and fuel / health for cars that have them. Built only from UI instances, no images.
-- Desktop: the dash plus a short key hint and a small Exit button. Phones: a compact dash and a grid of 44px+ buttons.
-- VehicleController owns the actions; this file just draws and reports button presses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = require(script.Parent:WaitForChild("UI"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Siren = require(Shared:WaitForChild("Siren"))
local Traffic = require(Shared:WaitForChild("Traffic"))
local VehicleLighting = require(Shared:WaitForChild("VehicleLighting"))

local VehicleDash = {}

export type Info = {
	speed: number, -- studs/s along the car, + forward
	throttle: number, -- -1..1
	headMode: string,
}

export type Dash = {
	update: (car: Model, info: Info) -> (),
	hide: () -> (),
	destroy: () -> (),
	setExitProgress: (fraction: number) -> (),
}

local NEEDLE = Color3.fromRGB(255, 92, 70)
local ARROW_OFF = Color3.fromRGB(44, 52, 68)
local ARROW_ON = Color3.fromRGB(70, 225, 110)
local AMBER = Color3.fromRGB(240, 160, 40)
local BLUE = Color3.fromRGB(70, 130, 255)

local MPH = Traffic.MPH_PER_STUD
local LOW_FUEL = 15

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local item = Instance.new(className)
	for key, value in props do
		(item :: any)[key] = value
	end
	item.Parent = parent
	return item
end

local function round(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = parent
end

-- Nice tick spacing for a top speed in mph
local function scaleFor(maxMph: number): (number, number)
	local step = if maxMph <= 100 then 10 else 20
	return step, math.max(step * 2, math.ceil(maxMph / step) * step)
end

-- A chevron arrow made of two bars. dir = -1 points left, 1 points right.
local function chevron(parent: Instance, dir: number): (Frame, (on: boolean) -> ())
	local holder = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1 }, parent)
	local bars: { Frame } = {}
	for i = 1, 2 do
		local up = i == 1
		local x = if dir < 0 then 6.5 else 13.5
		local rotation = (if up then -45 else 45) * (if dir < 0 then 1 else -1)
		local bar = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, if up then 6.5 else 13.5),
			Size = UDim2.fromOffset(12, 4),
			Rotation = rotation,
			BackgroundColor3 = ARROW_OFF,
			BorderSizePixel = 0,
		}, holder)
		UI.corner(bar, 2)
		table.insert(bars, bar)
	end
	return holder, function(on: boolean)
		for _, bar in bars do
			bar.BackgroundColor3 = if on then ARROW_ON else ARROW_OFF
		end
	end
end

type ButtonSpec = { id: string, text: string, hold: boolean, emergency: boolean }
local BUTTONS: { ButtonSpec } = {
	{ id = "signalL", text = "<", hold = false, emergency = false },
	{ id = "hazard", text = "Haz", hold = false, emergency = false },
	{ id = "signalR", text = ">", hold = false, emergency = false },
	{ id = "head", text = "Head", hold = false, emergency = false },
	{ id = "handbrake", text = "Brake", hold = true, emergency = false },
	{ id = "horn", text = "Horn", hold = true, emergency = false },
	{ id = "exit", text = "Exit", hold = false, emergency = false },
	{ id = "lights", text = "Lights", hold = false, emergency = true },
	{ id = "siren", text = "Siren", hold = false, emergency = true },
	{ id = "tone", text = "Tone", hold = false, emergency = true },
	{ id = "scene", text = "Scene", hold = false, emergency = true },
}

-- parent: the Vehicles ScreenGui. onAction(id, down): toggles fire on down only, "hold" ids on both.
function VehicleDash.new(parent: Instance, onAction: (id: string, down: boolean) -> ()): Dash
	local compact = UI.isCompact() -- fixed for this dash; VehicleController rebuilds it when the window changes shape
	local size = if compact then 92 else 190
	local extra = if compact then 36 else 62
	local shownCar: Model? = nil
	local builtTop = -1

	local root = make("Frame", { AnchorPoint = Vector2.new(1, 1), BackgroundTransparency = 1, Visible = false }, parent)

	-- Gauge face
	local face = make("Frame", { Size = UDim2.fromOffset(size, size), BackgroundColor3 = UI.DARK, BackgroundTransparency = 0.12, BorderSizePixel = 0 }, root)
	round(face)
	make("UIStroke", { Color = UI.PANEL, Thickness = 2 }, face)
	local ticks = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, face)

	local needleHolder = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3 }, face)
	local needle = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(if compact then 2 else 3, size * 0.5 - (if compact then 10 else 16)),
		BackgroundColor3 = NEEDLE,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, needleHolder)
	UI.corner(needle, 2)
	local cap = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = UI.MUTED, BorderSizePixel = 0, ZIndex = 4 }, face)
	round(cap)

	local mphLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.62 else 0.58),
		Size = UDim2.fromOffset(size * 0.5, size * 0.2),
		BackgroundTransparency = 1,
		Text = "0",
		TextColor3 = UI.TEXT,
		Font = Enum.Font.GothamBold,
		TextSize = if compact then 22 else 38,
		ZIndex = 5,
	}, face)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.76 else 0.72),
		Size = UDim2.fromOffset(40, 12),
		BackgroundTransparency = 1,
		Text = "MPH",
		TextColor3 = UI.MUTED,
		Font = Enum.Font.Gotham,
		TextSize = if compact then 10 else 12,
		ZIndex = 5,
	}, face)
	local gearLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.3 else 0.32),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		Text = "N",
		TextColor3 = UI.TEXT,
		Font = Enum.Font.GothamBold,
		TextSize = if compact then 16 else 24,
		ZIndex = 5,
	}, face)
	local arrowOffset = size * (if compact then 0.2 else 0.15)
	local leftArrow, setLeft = chevron(face, -1)
	leftArrow.Position = UDim2.new(0.5, -arrowOffset, if compact then 0.3 else 0.32, 0)
	leftArrow.ZIndex = 5
	local rightArrow, setRight = chevron(face, 1)
	rightArrow.Position = UDim2.new(0.5, arrowOffset, if compact then 0.3 else 0.32, 0)
	rightArrow.ZIndex = 5

	-- Fuel inside the gauge's open bottom
	local fuelText = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.8),
		Size = UDim2.fromOffset(62, 12),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = UI.MUTED,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		Visible = false,
		ZIndex = 5,
	}, face)
	local fuelBack = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.88 else 0.9),
		Size = UDim2.fromOffset(size * (if compact then 0.4 else 0.42), if compact then 4 else 6),
		BackgroundColor3 = UI.PANEL,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, face)
	UI.corner(fuelBack, 3)
	local fuelFill = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = UI.GOOD, BorderSizePixel = 0, ZIndex = 6 }, fuelBack)
	UI.corner(fuelFill, 3)

	-- Under the gauge: health line and indicator pills
	local below = make("Frame", { Position = UDim2.fromOffset(0, size), Size = UDim2.fromOffset(size, extra), BackgroundTransparency = 1 }, root)
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 2) }, below)
	local healthLabel = make("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, if compact then 14 else 16),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = UI.MUTED,
		Font = Enum.Font.GothamBold,
		TextSize = if compact then 11 else 12,
		Visible = false,
	}, below)

	local function row(order: number): Frame
		local r = make("Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, if compact then 16 else 18), BackgroundTransparency = 1 }, below)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 4),
		}, r)
		return r
	end
	local row1, row2 = row(2), row(3)
	local function pill(rowFrame: Frame, order: number, color: Color3): TextLabel
		local p = make("TextLabel", {
			LayoutOrder = order,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, if compact then 15 else 17),
			BackgroundColor3 = color,
			Text = "",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = if compact then 10 else 11,
			Visible = false,
		}, rowFrame)
		UI.corner(p, 4)
		make("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, p)
		return p
	end
	local headPill = pill(row1, 1, UI.GOOD)
	local highPill = pill(row1, 2, BLUE)
	local handPill = pill(row1, 3, UI.BAD)
	local lightsPill = pill(row2, 1, UI.BAD)
	local sirenPill = pill(row2, 2, UI.ACCENT)

	-- Key hint (desktop only)
	local hint1 = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(420, 18),
		BackgroundTransparency = 1,
		Text = ",  .  signals    Z hazards    [ headlights    Space handbrake    X horn    hold F exit",
		TextColor3 = UI.MUTED,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right,
		Visible = false,
	}, parent)
	local hint2 = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(420, 18),
		BackgroundTransparency = 1,
		Text = "L lights    ] scene    H siren    Q tone",
		TextColor3 = UI.MUTED,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right,
		Visible = false,
	}, parent)

	-- Buttons: a grid on phones; on desktop just Exit
	local grid = make("Frame", { AnchorPoint = Vector2.new(1, 1), BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, Visible = false }, parent)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(48, 44),
		CellPadding = UDim2.fromOffset(4, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
	}, grid)
	local buttons: { [string]: TextButton } = {}
	local exitFills: { Frame } = {}
	local desktopExit: TextButton? = nil

	local function styleButton(b: TextButton, spec: ButtonSpec)
		b.BackgroundColor3 = UI.DARK
		b.BackgroundTransparency = 0.15
		b.Text = spec.text
		b.TextColor3 = UI.TEXT
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.AutoButtonColor = true
		UI.corner(b, 8)
		if spec.id == "exit" then
			local fill = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(0, 0, 0, 4), BackgroundColor3 = UI.ACCENT, BorderSizePixel = 0, ZIndex = 3 }, b)
			table.insert(exitFills, fill)
		end
		if spec.hold then
			b.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onAction(spec.id, true)
				end
			end)
			b.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onAction(spec.id, false)
				end
			end)
		else
			b.Activated:Connect(function()
				onAction(spec.id, true)
			end)
		end
	end
	for i, spec in BUTTONS do
		local b = make("TextButton", { LayoutOrder = i, Name = spec.id }, grid)
		styleButton(b :: TextButton, spec)
		buttons[spec.id] = b :: TextButton
	end
	do
		local b = make("TextButton", { AnchorPoint = Vector2.new(1, 1), Size = UDim2.fromOffset(64, 28), Visible = false }, parent)
		styleButton(b :: TextButton, { id = "exit", text = "Exit", hold = false, emergency = false })
		desktopExit = b :: TextButton
	end

	local function layout()
		if compact then
			root.Position = UDim2.new(1, -16, 1, -130)
			grid.Position = UDim2.new(1, -(16 + size + 8), 1, -130)
			grid.Size = UDim2.fromOffset(4 * 52, 0)
		else
			-- Above the button bar. The key hints go beside the dial: there's no room over it on a short screen.
			root.Position = UDim2.new(1, -20, 1, -60)
			hint2.Position = UDim2.new(1, -(20 + size + 10), 1, -(60 + extra + 36))
			hint1.Position = UDim2.new(1, -(20 + size + 10), 1, -(60 + extra + 54))
			if desktopExit then
				desktopExit.Position = UDim2.new(1, -(20 + size + 10), 1, -(60 + extra))
			end
		end
		root.Size = UDim2.fromOffset(size, size + extra)
	end
	layout()

	-- Rebuilds the tick marks and numbers when the top of the scale changes
	local function buildScale(top: number)
		if top == builtTop then
			return
		end
		builtTop = top
		for _, child in ticks:GetChildren() do
			child:Destroy()
		end
		local step = scaleFor(top)
		local radius = size / 2 - 4
		local count = top / step
		local half = if compact then 0 else 1
		for i = 0, count * (1 + half) do
			local major = half == 0 or i % 2 == 0
			local frac = i / (count * (1 + half))
			local angle = -135 + 270 * frac
			local rad = math.rad(angle)
			local length = if major then (if compact then 7 else 11) else 5
			local mid = radius - length / 2
			local tick = make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, math.sin(rad) * mid, 0.5, -math.cos(rad) * mid),
				Size = UDim2.fromOffset(if major then 2 else 1, length),
				Rotation = angle,
				BackgroundColor3 = if major then UI.TEXT else UI.MUTED,
				BorderSizePixel = 0,
			}, ticks)
			tick.Name = "Tick"
			if major and not compact then
				local labelRadius = radius - length - 11
				make("TextLabel", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.new(0.5, math.sin(rad) * labelRadius, 0.5, -math.cos(rad) * labelRadius),
					Size = UDim2.fromOffset(26, 14),
					BackgroundTransparency = 1,
					Text = tostring(math.floor(frac * top + 0.5)),
					TextColor3 = UI.MUTED,
					Font = Enum.Font.Gotham,
					TextSize = 11,
					Name = "Number",
				}, ticks)
			end
		end
	end

	local shownAngle = -135
	local lastTime = os.clock()
	local lastVisible: { [string]: boolean } = {}
	local function setVisible(item: GuiObject, id: string, visible: boolean)
		if lastVisible[id] ~= visible then
			lastVisible[id] = visible
			item.Visible = visible
		end
	end
	local function setPill(p: TextLabel, id: string, text: string?)
		if text then
			p.Text = text
		end
		setVisible(p, id, text ~= nil)
	end

	local dash = {} :: Dash

	dash.update = function(car: Model, info: Info)
		local now = os.clock()
		local dt = math.min(now - lastTime, 0.1)
		lastTime = now
		shownCar = car
		setVisible(root, "root", true)

		local mph = math.abs(info.speed) * MPH
		local maxSpeed = car:GetAttribute("MaxSpeed")
		local maxMph = (if typeof(maxSpeed) == "number" then maxSpeed else 90) * MPH
		local _, top = scaleFor(maxMph)
		buildScale(top)
		local target = -135 + 270 * math.clamp(mph / top, 0, 1)
		shownAngle += (target - shownAngle) * math.min(1, dt * 14)
		needleHolder.Rotation = shownAngle
		mphLabel.Text = tostring(math.floor(mph))

		local handbrake = car:GetAttribute(VehicleLighting.LOCAL_HANDBRAKE) == true or car:GetAttribute("Handbrake") == true
		local reverse = car:GetAttribute(VehicleLighting.LOCAL_REVERSE) == true
		local gear = if math.abs(info.speed) < 1 and handbrake then "P" elseif reverse or info.speed < -1 then "R" elseif math.abs(info.speed) < 1 and info.throttle == 0 then "N" else "D"
		gearLabel.Text = gear
		gearLabel.TextColor3 = if gear == "P" then UI.BAD elseif gear == "R" then AMBER else UI.TEXT

		local signal = car:GetAttribute("Signal")
		local blink = VehicleLighting.signalOn(workspace:GetServerTimeNow())
		setLeft(blink and VehicleLighting.signalSide(signal, "left"))
		setRight(blink and VehicleLighting.signalSide(signal, "right"))

		-- Indicator pills: only lit ones show, like warning lamps
		local head = car:GetAttribute("Headlights")
		local level = if typeof(head) == "number" then head else 0
		setPill(headPill, "head", if level >= 1 then `HEAD {string.upper(info.headMode)}` else nil)
		setPill(highPill, "high", if level >= 2 then "HIGH" else nil)
		setPill(handPill, "hand", if handbrake then "BRAKE" else nil)
		local police = car:GetAttribute("Police") == true
		local mode = VehicleLighting.asLightMode(car:GetAttribute("LightMode"), car:GetAttribute("Lights"))
		setPill(lightsPill, "lights", if police and mode ~= "off" then `LIGHTS {string.upper(VehicleLighting.lightModeName(mode))}` else nil)
		local toneDef = Siren.toneById[tostring(car:GetAttribute("SirenTone"))]
		setPill(sirenPill, "siren", if police and car:GetAttribute("Siren") == true then `SIREN {string.upper(if toneDef then toneDef.name else "")}` else nil)

		-- Fuel and health (personal cars only)
		local fuel = car:GetAttribute("Fuel")
		local health = car:GetAttribute("Health")
		if typeof(fuel) == "number" and typeof(health) == "number" then
			local low = fuel < LOW_FUEL
			setVisible(fuelBack, "fuelBack", true)
			setVisible(fuelText, "fuelText", not compact)
			fuelFill.Size = UDim2.fromScale(math.clamp(fuel / 100, 0, 1), 1)
			fuelFill.BackgroundColor3 = if low then UI.BAD else UI.GOOD
			fuelText.Text = if fuel <= 0 then "NO FUEL" elseif low then `LOW FUEL {math.floor(fuel)}%` else `FUEL {math.floor(fuel)}%`
			fuelText.TextColor3 = if low then UI.BAD else UI.MUTED
			local label = `HEALTH {math.ceil(health)}%`
			local color = UI.MUTED
			if health <= 0 then
				label ..= "  WRECKED"
				color = UI.BAD
			elseif car:GetAttribute("Limp") == true then
				label ..= "  LIMP MODE"
				color = AMBER
			end
			healthLabel.Text = label
			healthLabel.TextColor3 = color
			setVisible(healthLabel, "health", true)
			if compact and fuel <= 0 then
				healthLabel.Text = "NO FUEL  " .. label
			end
		else
			setVisible(fuelBack, "fuelBack", false)
			setVisible(fuelText, "fuelText", false)
			setVisible(healthLabel, "health", false)
		end

		-- Buttons and hints
		if compact then
			setVisible(grid, "grid", true)
			setVisible(hint1, "hint1", false)
			setVisible(hint2, "hint2", false)
			if desktopExit then
				setVisible(desktopExit, "dexit", false)
			end
			for _, spec in BUTTONS do
				local b = buttons[spec.id]
				local show = not spec.emergency or police
				setVisible(b, "b_" .. spec.id, show)
				if spec.id == "head" then
					b.Text = VehicleLighting.headModeName(info.headMode)
				elseif spec.id == "lights" then
					b.Text = if mode == "off" then "Lights" else VehicleLighting.lightModeName(mode)
				elseif spec.id == "tone" then
					b.Text = if toneDef then toneDef.name else "Tone"
				end
				local active = (spec.id == "hazard" and signal == "hazard")
					or (spec.id == "signalL" and signal == "left")
					or (spec.id == "signalR" and signal == "right")
					or (spec.id == "handbrake" and handbrake)
					or (spec.id == "head" and level > 0)
					or (spec.id == "lights" and mode ~= "off")
					or (spec.id == "siren" and car:GetAttribute("Siren") == true)
					or (spec.id == "scene" and car:GetAttribute("Scene") == true)
				b.BackgroundColor3 = if active then UI.ACCENT else UI.DARK
			end
		else
			setVisible(grid, "grid", false)
			setVisible(hint1, "hint1", true)
			setVisible(hint2, "hint2", police)
			if desktopExit then
				setVisible(desktopExit, "dexit", true)
			end
		end
	end

	dash.hide = function()
		if shownCar ~= nil then
			shownCar = nil
		end
		setVisible(root, "root", false)
		setVisible(grid, "grid", false)
		setVisible(hint1, "hint1", false)
		setVisible(hint2, "hint2", false)
		if desktopExit then
			setVisible(desktopExit, "dexit", false)
		end
		shownAngle = -135
	end

	dash.setExitProgress = function(fraction: number)
		for _, fill in exitFills do
			fill.Size = UDim2.new(math.clamp(fraction, 0, 1), 0, 0, 4)
		end
	end

	dash.destroy = function()
		root:Destroy()
		hint1:Destroy()
		hint2:Destroy()
		grid:Destroy()
		if desktopExit then
			desktopExit:Destroy()
		end
	end

	return dash
end

return VehicleDash
