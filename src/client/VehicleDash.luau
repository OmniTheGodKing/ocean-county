--!strict
-- The driver's dash, kept small: big speed, gear, turn arrows and one info line (headlights, brake, and fuel /
-- health when the car has them). Cars with Police get an emergency row, Lights / Siren / Tone / Scene, as real
-- buttons with key chips and a visible state. On touch (and in a phone-sized window) the driving buttons show too:
-- signals, hazards, headlights, handbrake, horn and exit. It lives in the HUD's "dash" slot, so it never overlaps
-- the context stack or the tool slot. Built only from UI instances, no images.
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

local ARROW_OFF = Color3.fromRGB(44, 52, 68)
local ARROW_ON = Color3.fromRGB(70, 225, 110)
local AMBER = Color3.fromRGB(240, 160, 40)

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

-- A chevron arrow made of two bars. dir = -1 points left, 1 points right.
local function chevron(parent: Instance, dir: number): (Frame, (on: boolean) -> ())
	local holder = make("Frame", { Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1 }, parent)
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

type ButtonSpec = { id: string, text: string, key: string?, hold: boolean, group: string }
local DRIVE_BUTTONS: { ButtonSpec } = {
	{ id = "signalL", text = "<", key = ",", hold = false, group = "drive" },
	{ id = "hazard", text = "Haz", key = "Z", hold = false, group = "drive" },
	{ id = "signalR", text = ">", key = ".", hold = false, group = "drive" },
	{ id = "head", text = "Head", key = "[", hold = false, group = "drive" },
	{ id = "handbrake", text = "Brake", key = "Space", hold = true, group = "drive" },
	{ id = "horn", text = "Horn", key = "X", hold = true, group = "drive" },
	{ id = "exit", text = "Exit", key = "F", hold = false, group = "drive" },
}
local EMERGENCY_BUTTONS: { ButtonSpec } = {
	{ id = "lights", text = "Lights", key = "L", hold = false, group = "emergency" },
	{ id = "siren", text = "Siren", key = "H", hold = false, group = "emergency" },
	{ id = "tone", text = "Tone", key = "Q", hold = false, group = "emergency" },
	{ id = "scene", text = "Scene", key = "]", hold = false, group = "emergency" },
}

-- parent: the Vehicles ScreenGui (unused: the dash lives in the HUD's "dash" slot).
-- onAction(id, down): toggles fire on down only, "hold" ids on both.
function VehicleDash.new(_parent: Instance, onAction: (id: string, down: boolean) -> ()): Dash
	local compact = UI.isCompact() -- fixed for this dash; VehicleController rebuilds it when the window changes shape
	local rowHeight = if compact then UI.TOUCH_MIN else 40

	local root = make("Frame", {
		Name = "Dash",
		Size = if compact then UDim2.new(1, 0, 0, 0) else UDim2.fromOffset(272, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = UI.DARK,
		BackgroundTransparency = if compact then 0.3 else 0.12,
		Visible = false,
	}, UI.slot("dash"))
	UI.corner(root, UI.RADIUS.panel)
	make("UIStroke", { Color = UI.EDGE, Thickness = 1, Transparency = 0.45 }, root)
	local edge = if compact then 4 else 8
	make("UIPadding", { PaddingTop = UDim.new(0, edge), PaddingBottom = UDim.new(0, edge), PaddingLeft = UDim.new(0, edge), PaddingRight = UDim.new(0, edge) }, root)
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, if compact then 3 else 6) }, root)

	-- Readout: speed, gear, turn arrows
	local readout = make("Frame", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, if compact then 30 else 40), BackgroundTransparency = 1 }, root)
	local speedLabel = make("TextLabel", {
		Size = UDim2.new(0, 64, 1, 0),
		BackgroundTransparency = 1,
		Text = "0",
		TextColor3 = UI.TEXT,
		Font = UI.FONT_BOLD,
		TextSize = UI.SIZE.speed,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, readout)
	make("TextLabel", {
		Position = UDim2.fromOffset(68, 0),
		Size = UDim2.new(0, 40, 1, 0),
		BackgroundTransparency = 1,
		Text = "mph",
		TextColor3 = UI.MUTED,
		Font = UI.FONT,
		TextSize = UI.SIZE.body,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, readout)
	local gearLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 32, 1, 0),
		BackgroundTransparency = 1,
		Text = "N",
		TextColor3 = UI.TEXT,
		Font = UI.FONT_BOLD,
		TextSize = UI.SIZE.title,
	}, readout)
	local arrows = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -36, 0.5, 0),
		Size = UDim2.fromOffset(48, 20),
		BackgroundTransparency = 1,
	}, readout)
	local leftArrow, setLeft = chevron(arrows, -1)
	local rightArrow, setRight = chevron(arrows, 1)
	rightArrow.Position = UDim2.fromOffset(28, 0)
	leftArrow.Position = UDim2.fromOffset(0, 0)

	-- One info line: headlights, brake, fuel and health (only for cars that have them)
	local info = make("TextLabel", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "",
		RichText = true,
		TextColor3 = UI.MUTED,
		Font = UI.FONT,
		TextSize = UI.SIZE.body,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, root)

	-- Button rows
	local buttons: { [string]: TextButton } = {}
	local exitFills: { Frame } = {}

	local function buttonRow(order: number, wraps: boolean): Frame
		local r = make("Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false }, root)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Wraps = wraps,
			Padding = UDim.new(0, 4),
		}, r)
		return r
	end
	local driveRow = buttonRow(3, true)
	local emergencyRow = buttonRow(4, false)
	if not compact then
		-- Room for the key chips that sit on the top edge of these buttons (they overlapped Exit above)
		make("UIPadding", { PaddingTop = UDim.new(0, 12) }, emergencyRow)
	end

	local function addButton(spec: ButtonSpec, row: Frame, order: number)
		local b = make("TextButton", {
			Name = spec.id,
			LayoutOrder = order,
			Size = UDim2.fromOffset(if spec.group == "emergency" then 56 else 44, rowHeight),
			BackgroundColor3 = UI.QUIET,
			Text = spec.text,
			RichText = true,
			TextColor3 = UI.TEXT,
			Font = UI.FONT_BOLD,
			TextSize = UI.SIZE.body,
			AutoButtonColor = true,
		}, row)
		UI.corner(b, UI.RADIUS.control)
		make("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }, b)
		make("UIStroke", { Name = "State", Color = UI.EDGE, Thickness = 2, Enabled = false }, b)
		if spec.key and spec.group == "emergency" then
			-- The key chip sits on the top edge so the label and state keep the whole button
			local chip = UI.keyChip(b, spec.key, UI.SIZE.caption)
			chip.AnchorPoint = Vector2.new(0.5, 0.5)
			chip.Position = UDim2.new(0.5, 0, 0, 0)
			chip.Size = UDim2.fromOffset(0, 18)
		end
		if spec.id == "exit" then
			local fill = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(0, 0, 0, 4), BackgroundColor3 = UI.SAND, BorderSizePixel = 0, ZIndex = 3 }, b)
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
		buttons[spec.id] = b
	end
	for i, spec in DRIVE_BUTTONS do
		addButton(spec, driveRow, i)
	end
	for i, spec in EMERGENCY_BUTTONS do
		addButton(spec, emergencyRow, i)
	end

	local lastVisible: { [string]: boolean } = {}
	local function setVisible(item: GuiObject, id: string, visible: boolean)
		if lastVisible[id] ~= visible then
			lastVisible[id] = visible
			item.Visible = visible
		end
	end
	local lastText: { [string]: string } = {}
	local function setText(b: TextButton, id: string, text: string)
		if lastText[id] ~= text then
			lastText[id] = text
			b.Text = text
		end
	end
	local function setActive(id: string, active: boolean)
		local b = buttons[id]
		b.BackgroundColor3 = if active then UI.QUIET_ON else UI.QUIET;
		(b:FindFirstChild("State") :: UIStroke).Enabled = active
	end
	-- Two lines: the label, then its state in the muted tone
	local function labeled(label: string, state: string): string
		return `{label}\n<font size="{UI.SIZE.body}" color="#96a2b6">{state}</font>`
	end

	local dash = {} :: Dash

	dash.update = function(car: Model, data: Info)
		setVisible(root, "root", true)

		local mph = math.abs(data.speed) * MPH
		speedLabel.Text = tostring(math.floor(mph))

		local handbrake = car:GetAttribute(VehicleLighting.LOCAL_HANDBRAKE) == true or car:GetAttribute("Handbrake") == true
		local reverse = car:GetAttribute(VehicleLighting.LOCAL_REVERSE) == true
		local gear = if math.abs(data.speed) < 1 and handbrake then "P" elseif reverse or data.speed < -1 then "R" elseif math.abs(data.speed) < 1 and data.throttle == 0 then "N" else "D"
		gearLabel.Text = gear
		gearLabel.TextColor3 = if gear == "P" then UI.BAD elseif gear == "R" then AMBER else UI.TEXT

		local signal = car:GetAttribute("Signal")
		local blink = VehicleLighting.signalOn(workspace:GetServerTimeNow())
		setLeft(blink and VehicleLighting.signalSide(signal, "left"))
		setRight(blink and VehicleLighting.signalSide(signal, "right"))

		-- Info line
		local head = car:GetAttribute("Headlights")
		local level = if typeof(head) == "number" then head else 0
		local parts: { string } = { `Head {VehicleLighting.headModeName(data.headMode)}{if level >= 2 then " (high)" else ""}` }
		if handbrake then
			table.insert(parts, `<font color="#e66a6a">BRAKE</font>`)
		end
		local fuel = car:GetAttribute("Fuel")
		local health = car:GetAttribute("Health")
		if typeof(fuel) == "number" and typeof(health) == "number" then
			if fuel <= 0 then
				table.insert(parts, `<font color="#e66a6a">NO FUEL</font>`)
			elseif fuel < LOW_FUEL then
				table.insert(parts, `<font color="#e66a6a">LOW FUEL {math.floor(fuel)}%</font>`)
			else
				table.insert(parts, `Fuel {math.floor(fuel)}%`)
			end
			if health <= 0 then
				table.insert(parts, `<font color="#e66a6a">WRECKED</font>`)
			elseif car:GetAttribute("Limp") == true then
				table.insert(parts, `<font color="#f0a028">LIMP {math.ceil(health)}%</font>`)
			else
				table.insert(parts, `Health {math.ceil(health)}%`)
			end
		end
		local text = table.concat(parts, "  ·  ")
		setVisible(info, "info", not compact or string.find(text, "<font", 1, true) ~= nil) -- phones: warnings only
		if info.Text ~= text then
			info.Text = text
		end

		-- Driving buttons: touch, gamepad and phone-sized windows. On a keyboard only Exit shows.
		local showDrive = compact or UI.inputMode() ~= "keyboard"
		setVisible(driveRow, "driveRow", true)
		for _, spec in DRIVE_BUTTONS do
			setVisible(buttons[spec.id], "b_" .. spec.id, showDrive or spec.id == "exit")
		end
		setText(buttons.head, "head", VehicleLighting.headModeName(data.headMode))
		setActive("hazard", signal == "hazard")
		setActive("signalL", signal == "left")
		setActive("signalR", signal == "right")
		setActive("handbrake", handbrake)
		setActive("head", level > 0)

		-- Emergency row: always there for cars with Police, never gated on anything else
		local police = car:GetAttribute("Police") == true
		setVisible(emergencyRow, "emergencyRow", police)
		if police then
			local mode = VehicleLighting.asLightMode(car:GetAttribute("LightMode"), car:GetAttribute("Lights"))
			local siren = car:GetAttribute("Siren") == true
			local scene = car:GetAttribute("Scene") == true
			local toneDef = Siren.toneById[tostring(car:GetAttribute("SirenTone"))]
			setText(buttons.lights, "lights", labeled("Lights", if mode == "off" then "Off" else VehicleLighting.lightModeName(mode)))
			setText(buttons.siren, "siren", labeled("Siren", if siren then "On" else "Off"))
			setText(buttons.tone, "tone", labeled("Tone", if toneDef then toneDef.name else "-"))
			setText(buttons.scene, "scene", labeled("Scene", if scene then "On" else "Off"))
			setActive("lights", mode ~= "off")
			setActive("siren", siren)
			setActive("scene", scene)
			setActive("tone", false)
		end
	end

	dash.hide = function()
		setVisible(root, "root", false)
	end

	dash.setExitProgress = function(fraction: number)
		for _, fill in exitFills do
			fill.Size = UDim2.new(math.clamp(fraction, 0, 1), 0, 0, 4)
		end
	end

	dash.destroy = function()
		root:Destroy()
	end

	return dash
end

return VehicleDash
