--!strict
-- The driver's dashboard (docs/UI_SPEC.md "Visual pass v2", point 3). A round speedometer made of UI instances: an arc of
-- ticks that fills with speed, the big speed number and "mph", the gear, turn arrows, and small tells that only appear when
-- they apply (headlights, handbrake). Under it on desktop: fuel and condition bars and a small Exit icon (F hold). Cars with
-- Police add an emergency row, Lights / Siren / Tone / Scene, as icon buttons that light up and say their state in words,
-- with a key chip on desktop. Built only from UI instances, no images.
--
-- Desktop: one stack in the HUD's "dash" slot (bottom right). Phone (and any phone-sized window): a compact gauge in the
-- "dash" slot with a Left / Hazard / Right row under it, the touch driving buttons (Exit, Horn, Brake, Headlights) as a
-- column in the "drive" slot and the emergency icons as a column in the "strip" slot, both down the right edge, so the
-- center of the screen stays clear. Touch and gamepad on a desktop-sized window get a wrapped row of driving buttons.
-- VehicleController owns the actions; this file just draws and reports button presses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Icons = require(script.Parent:WaitForChild("Icons"))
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

local ARROW_OFF = Color3.fromRGB(70, 80, 98)
local ARROW_ON = UI.LIVE
local LIT_BLUE = Color3.fromRGB(20, 62, 96)
local HEAD_HIGH = Color3.fromRGB(120, 190, 255)

local MPH = Traffic.MPH_PER_STUD
local MAX_MPH = 100 -- the arc is full here
local SWEEP = 270 -- degrees of arc
local LOW_FUEL = 15

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local item = Instance.new(className)
	for key, value in props do
		(item :: any)[key] = value
	end
	item.Parent = parent
	return item
end

type ButtonSpec = { id: string, icon: string, key: string?, hold: boolean }
local SPECS: { [string]: ButtonSpec } = {
	signalL = { id = "signalL", icon = "left", key = ",", hold = false },
	hazard = { id = "hazard", icon = "hazard", key = "Z", hold = false },
	signalR = { id = "signalR", icon = "right", key = ".", hold = false },
	head = { id = "head", icon = "head", key = "[", hold = false },
	handbrake = { id = "handbrake", icon = "brake", key = "Space", hold = true },
	horn = { id = "horn", icon = "horn", key = "X", hold = true },
	exit = { id = "exit", icon = "exit", key = "F", hold = false },
	lights = { id = "lights", icon = "lights", key = "L", hold = false },
	siren = { id = "siren", icon = "siren", key = "H", hold = false },
	tone = { id = "tone", icon = "tone", key = "Q", hold = false },
	scene = { id = "scene", icon = "scene", key = "]", hold = false },
}

type Btn = { button: TextButton, icon: Icons.Icon, stroke: UIStroke, caption: TextLabel?, lit: boolean }

-- parent: the Vehicles ScreenGui (unused: the dash lives in the HUD's slots).
-- onAction(id, down): toggles fire on down only, "hold" ids on both.
function VehicleDash.new(_parent: Instance, onAction: (id: string, down: boolean) -> ()): Dash
	local compact = UI.isCompact() -- fixed for this dash; VehicleController rebuilds it when the window changes shape
	local dialPx = if compact then 116 else 188
	local rootWidth = if compact then 140 else 220
	local owned: { Instance } = {} -- everything this dash put in slots, so destroy() leaves nothing behind

	local root = make("Frame", {
		Name = "Dash",
		Size = UDim2.fromOffset(rootWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
	}, UI.slot("dash"))
	make("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, root)
	table.insert(owned, root)

	-- Buttons --------------------------------------------------------------------------------------------
	local buttons: { [string]: Btn } = {}
	local exitFills: { Frame } = {}

	-- An icon button: glass, the icon, optionally a state word under it and a key chip on its top edge
	local function addButton(id: string, parent: Instance, w: number, h: number, caption: boolean, withKey: boolean, order: number): Btn
		local spec = SPECS[id]
		local b = make("TextButton", {
			Name = id,
			LayoutOrder = order,
			Size = UDim2.fromOffset(w, h),
			Text = "",
			AutoButtonColor = false,
		}, parent)
		local stroke = UI.glass(b, UI.RADIUS.control, 0.2)
		local iconSize = if caption then 22 else if compact then 24 else 22
		local icon = Icons.make(spec.icon, b, iconSize, UI.TEXT)
		icon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.holder.Position = if caption then UDim2.new(0.5, 0, 0, (if withKey then 10 else 6) + iconSize / 2) else UDim2.fromScale(0.5, 0.5)
		local label: TextLabel? = nil
		if caption then
			label = make("TextLabel", {
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -3),
				Size = UDim2.new(1, -4, 0, UI.caption() + 2),
				BackgroundTransparency = 1,
				Text = "",
				TextColor3 = UI.MUTED,
				Font = UI.FONT_BOLD,
				TextSize = UI.caption(),
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, b)
		end
		if withKey and spec.key then
			local chip = UI.keyChip(b, spec.key, UI.SIZE.caption)
			chip.AnchorPoint = Vector2.new(0.5, 0.5)
			chip.Position = UDim2.new(0.5, 0, 0, 0)
			chip.Size = UDim2.fromOffset(0, 16)
		end
		if id == "exit" then
			local fill = make("Frame", {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(0, 0, 0, 3),
				BackgroundColor3 = UI.SAND,
				BorderSizePixel = 0,
				ZIndex = 3,
			}, b)
			table.insert(exitFills, fill)
		end
		if spec.hold then
			b.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onAction(id, true)
				end
			end)
			b.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					onAction(id, false)
				end
			end)
		else
			b.Activated:Connect(function()
				onAction(id, true)
			end)
		end
		local btn: Btn = { button = b, icon = icon, stroke = stroke, caption = label, lit = false }
		buttons[id] = btn
		return btn
	end

	local function setLit(id: string, lit: boolean, tint: Color3?)
		local btn = buttons[id]
		if not btn or btn.lit == lit then
			return
		end
		btn.lit = lit
		local on = tint or UI.EDGE
		btn.button.BackgroundColor3 = if lit then (if tint then tint else LIT_BLUE) else UI.GLASS
		btn.button.BackgroundTransparency = if lit then 0.05 else 0.2
		btn.stroke.Color = if lit then on else UI.HAIR
		btn.stroke.Transparency = if lit then 0 else UI.HAIR_T
		btn.stroke.Thickness = if lit then 2 else 1
		btn.icon.setColor(if lit then UI.TEXT else UI.MUTED)
	end

	local lastCaption: { [string]: string } = {}
	local function setCaption(id: string, text: string)
		local btn = buttons[id]
		if btn and btn.caption and lastCaption[id] ~= text then
			lastCaption[id] = text
			btn.caption.Text = text
		end
	end

	-- The dial ---------------------------------------------------------------------------------------------------
	local dial = make("Frame", { Name = "Dial", LayoutOrder = 1, Size = UDim2.fromOffset(dialPx, dialPx) }, root)
	UI.glass(dial, UI.RADIUS.pill, 0.22)

	local tickCount = if compact then 19 else 33
	local tickLength = if compact then 9 else 12
	local tickRadius = dialPx / 2 - (if compact then 9 else 12)
	local ticks: { Frame } = {}
	for i = 1, tickCount do
		local theta = math.rad(-SWEEP / 2 + SWEEP * (i - 1) / (tickCount - 1))
		local major = (i - 1) % 4 == 0
		local tick = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(dialPx / 2 + tickRadius * math.sin(theta), dialPx / 2 - tickRadius * math.cos(theta)),
			Size = UDim2.fromOffset(if major then 3 else 2, if major then tickLength else tickLength - 3),
			Rotation = math.deg(theta),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.82,
			BorderSizePixel = 0,
		}, dial)
		UI.corner(tick, 1)
		table.insert(ticks, tick)
	end

	local numberSize = if compact then UI.SIZE.numeric else UI.SIZE.speed
	local speedLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.5 else 0.47),
		Size = UDim2.fromOffset(dialPx * 0.6, numberSize + 4),
		BackgroundTransparency = 1,
		Text = "0",
		TextColor3 = UI.TEXT,
		Font = UI.FONT_BOLD,
		TextSize = numberSize,
	}, dial)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.7 else 0.64),
		Size = UDim2.fromOffset(60, UI.caption() + 2),
		BackgroundTransparency = 1,
		Text = "mph",
		TextColor3 = UI.MUTED,
		Font = UI.FONT,
		TextSize = UI.caption(),
	}, dial)
	local gearLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.87 else 0.84),
		Size = UDim2.fromOffset(28, 24),
		BackgroundTransparency = 1,
		Text = "N",
		TextColor3 = UI.TEXT,
		Font = UI.FONT_BOLD,
		TextSize = if compact then UI.SIZE.body else UI.SIZE.title,
	}, dial)

	-- Turn arrows, either side above the number
	local arrowSize = if compact then 18 else 22
	local leftArrow = Icons.make("left", dial, arrowSize, ARROW_OFF)
	leftArrow.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	leftArrow.holder.Position = UDim2.fromScale(0.5 - (if compact then 0.2 else 0.17), if compact then 0.27 else 0.25)
	local rightArrow = Icons.make("right", dial, arrowSize, ARROW_OFF)
	rightArrow.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	rightArrow.holder.Position = UDim2.fromScale(0.5 + (if compact then 0.2 else 0.17), if compact then 0.27 else 0.25)

	-- Tells: they only show while they apply, so a shape (the icon) appears, not just a color change
	local brakeTell = Icons.make("brake", dial, 20, UI.BAD)
	brakeTell.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	brakeTell.holder.Position = UDim2.fromScale(0.27, 0.8)
	brakeTell.holder.Visible = false
	local headTell = Icons.make("head", dial, 20, UI.TEXT)
	headTell.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	headTell.holder.Position = UDim2.fromScale(0.73, 0.8)
	headTell.holder.Visible = false
	local headWord = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.73, 0.88),
		Size = UDim2.fromOffset(40, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = UI.MUTED,
		Font = UI.FONT_BOLD,
		TextSize = UI.SIZE.caption,
		Visible = false,
	}, dial)
	if compact then
		brakeTell.holder.Visible = false
		headTell.holder.Visible = false
	end

	-- Desktop: fuel, condition and Exit under the dial ---------------------------------------------------------------
	local fuelFill: Frame? = nil
	local condFill: Frame? = nil
	local fuelWord: TextLabel? = nil
	local condWord: TextLabel? = nil
	local gaugeRow: Frame? = nil
	local warning: TextLabel? = nil

	local barHolders: { [string]: Frame } = {}
	local function bar(parent: Instance, x: number, title: string): (Frame, TextLabel)
		local holder = make("Frame", { Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(70, 34), BackgroundTransparency = 1 }, parent)
		local word = make("TextLabel", {
			Size = UDim2.new(1, 0, 0, 16),
			BackgroundTransparency = 1,
			Text = title,
			TextColor3 = UI.MUTED,
			Font = UI.FONT_BOLD,
			TextSize = UI.SIZE.caption,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, holder)
		local track = make("Frame", {
			Position = UDim2.fromOffset(0, 20),
			Size = UDim2.new(1, 0, 0, 6),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.85,
			BorderSizePixel = 0,
		}, holder)
		UI.corner(track, 3)
		local fill = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = UI.TEXT, BorderSizePixel = 0 }, track)
		UI.corner(fill, 3)
		barHolders[title] = holder
		return fill, word
	end

	if not compact then
		local gauges: Frame = make("Frame", { Name = "Gauges", LayoutOrder = 2, Size = UDim2.fromOffset(dialPx + 8, 36), BackgroundTransparency = 1, Visible = false }, root)
		gaugeRow = gauges
		fuelFill, fuelWord = bar(gauges, 2, "FUEL")
		condFill, condWord = bar(gauges, 76, "CONDITION")
		local exitBtn = addButton("exit", gauges, 36, 34, false, false, 1)
		exitBtn.button.AnchorPoint = Vector2.new(1, 0)
		exitBtn.button.Position = UDim2.new(1, -6, 0, 0)
		exitBtn.icon.setColor(UI.TEXT)
		local hint = UI.keyChip(exitBtn.button, "F", UI.SIZE.caption)
		hint.AnchorPoint = Vector2.new(1, 1)
		hint.Position = UDim2.new(1, 3, 1, 3)
		hint.Size = UDim2.fromOffset(0, 14)
	else
		warning = make("TextLabel", {
			Name = "Warning",
			LayoutOrder = 3,
			Size = UDim2.fromOffset(rootWidth, 22),
			BackgroundTransparency = 1,
			Text = "",
			TextColor3 = UI.AMBER,
			Font = UI.FONT_BOLD,
			TextSize = UI.SIZE.body,
			Visible = false,
		}, root)
	end

	-- Driving buttons: touch, gamepad and phone-sized windows. On a desktop keyboard only Exit shows (it is above).
	local driveRow: Frame? = nil
	local driveColumn: { GuiObject } = {} -- phone: the touch buttons that live in the "drive" slot
	local function showDriveColumn(on: boolean)
		for _, item in driveColumn do
			item.Visible = on
		end
	end
	if compact then
		local signals: Frame = make("Frame", { Name = "Signals", LayoutOrder = 2, Size = UDim2.fromOffset(rootWidth, 44), BackgroundTransparency = 1 }, root)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
		}, signals)
		addButton("signalL", signals, UI.TOUCH_MIN, UI.TOUCH_MIN, false, false, 1)
		addButton("hazard", signals, UI.TOUCH_MIN, UI.TOUCH_MIN, false, false, 2)
		addButton("signalR", signals, UI.TOUCH_MIN, UI.TOUCH_MIN, false, false, 3)
		local column = UI.slot("drive")
		local order = 0
		for _, id in { "exit", "horn", "handbrake", "head" } do
			order += 1
			local btn = addButton(id, column, UI.TOUCH_MIN, UI.TOUCH_MIN, false, false, order)
			btn.button.Visible = false
			table.insert(owned, btn.button)
			table.insert(driveColumn, btn.button)
		end
	else
		local row: Frame = make("Frame", { Name = "DriveRow", LayoutOrder = 3, Size = UDim2.fromOffset(rootWidth, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false }, root)
		driveRow = row
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Wraps = true,
			Padding = UDim.new(0, 4),
		}, row)
		for i, id in { "signalL", "hazard", "signalR", "head", "handbrake", "horn" } do
			addButton(id, row, 44, 44, false, false, i)
		end
	end

	-- Emergency row (cars with Police): always there for them, never gated on anything else
	local emergencyHolder: Frame
	if compact then
		emergencyHolder = UI.slot("strip") :: Frame
	else
		emergencyHolder = make("Frame", { Name = "Emergency", LayoutOrder = 4, Size = UDim2.fromOffset(rootWidth, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false }, root)
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 4),
		}, emergencyHolder)
		make("UIPadding", { PaddingTop = UDim.new(0, 8) }, emergencyHolder)
	end
	local emergencyFrames: { Instance } = {}
	for i, id in { "lights", "siren", "tone", "scene" } do
		local btn = if compact then addButton(id, emergencyHolder, UI.TOUCH_MIN, 56, true, false, i) else addButton(id, emergencyHolder, 52, 56, true, true, i)
		table.insert(emergencyFrames, btn.button)
		if compact then
			table.insert(owned, btn.button)
		end
	end
	local function showEmergency(on: boolean)
		if compact then
			for _, f in emergencyFrames do
				(f :: GuiObject).Visible = on
			end
		else
			emergencyHolder.Visible = on
		end
	end
	showEmergency(false)

	-- Per-frame update ---------------------------------------------------------------------------------------------------

	local cache: { [string]: any } = {}
	local function changed(key: string, value: any): boolean
		if cache[key] == value then
			return false
		end
		cache[key] = value
		return true
	end

	local litTicks = -1
	local function paintTicks(count: number)
		if count == litTicks then
			return
		end
		litTicks = count
		for i, tick in ticks do
			if i <= count then
				tick.BackgroundColor3 = if i > tickCount * 0.82 then UI.AMBER else UI.TEXT
				tick.BackgroundTransparency = 0
			else
				tick.BackgroundColor3 = Color3.new(1, 1, 1)
				tick.BackgroundTransparency = 0.82
			end
		end
	end

	local function paintBar(fill: Frame?, word: TextLabel?, title: string, value: number, warn: string?, hot: boolean)
		if not fill or not word then
			return
		end
		fill.Size = UDim2.fromScale(math.clamp(value / 100, 0, 1), 1)
		fill.BackgroundColor3 = if hot then UI.AMBER else UI.TEXT
		local text = if warn then `{title} · {warn}` else title
		if word.Text ~= text then
			word.Text = text
		end
		word.TextColor3 = if hot then UI.AMBER else UI.MUTED
	end

	local dash = {} :: Dash

	dash.update = function(car: Model, data: Info)
		local police = car:GetAttribute("Police") == true
		if changed("root", true) then
			root.Visible = true
			showDriveColumn(true)
		end
		UI.setDriveLayout(true, police)

		local mph = math.abs(data.speed) * MPH
		local shown = math.floor(mph)
		if changed("speed", shown) then
			speedLabel.Text = tostring(shown)
		end
		paintTicks(math.floor(math.clamp(mph / MAX_MPH, 0, 1) * tickCount + 0.5))

		local handbrake = car:GetAttribute(VehicleLighting.LOCAL_HANDBRAKE) == true or car:GetAttribute("Handbrake") == true
		local reverse = car:GetAttribute(VehicleLighting.LOCAL_REVERSE) == true
		local gear = if math.abs(data.speed) < 1 and handbrake then "P" elseif reverse or data.speed < -1 then "R" elseif math.abs(data.speed) < 1 and data.throttle == 0 then "N" else "D"
		if changed("gear", gear) then
			gearLabel.Text = gear
			gearLabel.TextColor3 = if gear == "P" then UI.BAD elseif gear == "R" then UI.AMBER else UI.TEXT
		end

		local signal = car:GetAttribute("Signal")
		local blink = VehicleLighting.signalOn(workspace:GetServerTimeNow())
		local leftOn = blink and VehicleLighting.signalSide(signal, "left")
		local rightOn = blink and VehicleLighting.signalSide(signal, "right")
		if changed("left", leftOn) then
			leftArrow.setColor(if leftOn then ARROW_ON else ARROW_OFF)
		end
		if changed("right", rightOn) then
			rightArrow.setColor(if rightOn then ARROW_ON else ARROW_OFF)
		end

		-- Tells and the headlight word
		local head = car:GetAttribute("Headlights")
		local level = if typeof(head) == "number" then head else 0
		if not compact then
			if changed("brakeTell", handbrake) then
				brakeTell.holder.Visible = handbrake
			end
			if changed("headTell", level) then
				headTell.holder.Visible = level > 0
				headWord.Visible = level > 0
				headTell.setColor(if level >= 2 then HEAD_HIGH else UI.TEXT)
				headWord.Text = if level >= 2 then "HIGH" else "LOW"
			end
		end

		-- Fuel and condition (only for cars that have them)
		local fuel = car:GetAttribute("Fuel")
		local health = car:GetAttribute("Health")
		local fuelWarn: string? = nil
		local healthWarn: string? = nil
		if typeof(fuel) == "number" then
			fuelWarn = if fuel <= 0 then "EMPTY" elseif fuel < LOW_FUEL then "LOW" else nil
		end
		if typeof(health) == "number" then
			healthWarn = if health <= 0 then "WRECKED" elseif car:GetAttribute("Limp") == true then "LIMP" else nil
		end
		if gaugeRow then
			if changed("gauges", true) then
				gaugeRow.Visible = true
			end
			-- Each bar shows when the car reports its number
			if typeof(fuel) == "number" then
				paintBar(fuelFill, fuelWord, "FUEL", fuel, fuelWarn, fuelWarn ~= nil)
			end
			if typeof(health) == "number" then
				paintBar(condFill, condWord, "CONDITION", health, healthWarn, healthWarn ~= nil)
			end
			if barHolders.FUEL and changed("fuelBar", typeof(fuel) == "number") then
				barHolders.FUEL.Visible = typeof(fuel) == "number"
			end
			if barHolders.CONDITION and changed("condBar", typeof(health) == "number") then
				barHolders.CONDITION.Visible = typeof(health) == "number"
			end
		elseif warning then
			-- Phones: warnings only
			local text = fuelWarn and `{if fuelWarn == "EMPTY" then "NO FUEL" else "LOW FUEL"}` or healthWarn or ""
			if changed("warn", text) then
				warning.Text = text
				warning.Visible = text ~= ""
			end
		end

		-- Driving buttons: touch, gamepad, phone-sized windows
		local showDrive = compact or UI.inputMode() ~= "keyboard"
		if driveRow and changed("driveRow", showDrive) then
			driveRow.Visible = showDrive
		end
		if showDrive or compact then
			setLit("hazard", signal == "hazard")
			setLit("signalL", signal == "left")
			setLit("signalR", signal == "right")
			setLit("handbrake", handbrake, Color3.fromRGB(110, 36, 36))
			setLit("head", level > 0)
		end

		-- Emergency row
		if changed("police", police) then
			showEmergency(police)
		end
		if police then
			local mode = VehicleLighting.asLightMode(car:GetAttribute("LightMode"), car:GetAttribute("Lights"))
			local siren = car:GetAttribute("Siren") == true
			local scene = car:GetAttribute("Scene") == true
			local toneDef = Siren.toneById[tostring(car:GetAttribute("SirenTone"))]
			setCaption("lights", if mode == "off" then "Off" else VehicleLighting.lightModeName(mode))
			setCaption("siren", if siren then "On" else "Off")
			setCaption("tone", if toneDef then toneDef.name else "-")
			setCaption("scene", if scene then "On" else "Off")
			setLit("lights", mode ~= "off")
			setLit("siren", siren)
			setLit("scene", scene)
			setLit("tone", false)
		end
	end

	dash.hide = function()
		if changed("root", false) then
			root.Visible = false
		end
		showDriveColumn(false)
		cache.police = nil
		showEmergency(false)
		UI.setDriveLayout(false, false)
	end

	dash.setExitProgress = function(fraction: number)
		for _, fill in exitFills do
			fill.Size = UDim2.new(math.clamp(fraction, 0, 1), 0, 0, 3)
		end
	end

	dash.destroy = function()
		UI.setDriveLayout(false, false)
		for _, item in owned do
			item:Destroy()
		end
	end

	return dash
end

return VehicleDash
