--!strict
-- Small helpers so every menu looks the same: theme, panels (one main panel at a time), key chips,
-- input mode, and the shared HUD slots that keep the corner widgets from overlapping.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local UI = {}

-- Theme (docs/UI_SPEC.md "Look"): deep navy-slate surfaces, a thin county blue edge on the active thing, one warm
-- sand accent for money and objectives, red only for danger, wanted and Panic. The older names stay and point at
-- the new palette, so panels nobody has touched yet follow along.
UI.DARK = Color3.fromRGB(14, 19, 28) -- deepest surface
UI.PANEL = Color3.fromRGB(19, 27, 40) -- panels and cards
UI.NEUTRAL = Color3.fromRGB(38, 50, 70) -- raised controls
UI.TEXT = Color3.fromRGB(234, 238, 245)
UI.MUTED = Color3.fromRGB(150, 162, 182)
UI.EDGE = Color3.fromRGB(0, 98, 155) -- county blue, the thin line on the active thing
UI.ACCENT = UI.EDGE -- primary buttons (UI.TEXT on it is about 5.6:1)
UI.SAND = Color3.fromRGB(228, 190, 120) -- money and objectives
UI.GOOD = Color3.fromRGB(38, 140, 88)
UI.BAD = Color3.fromRGB(190, 52, 52) -- danger, wanted, Panic only

UI.QUIET = Color3.fromRGB(34, 44, 62)
UI.QUIET_ON = Color3.fromRGB(58, 76, 104)
UI.ACCENT_QUIET = UI.EDGE

-- HUD glass (visual pass v2): HUD containers are translucent dark with a hairline, never solid slabs. Vital readouts
-- use UI.TEXT, secondary text UI.MUTED, a lit control uses UI.EDGE. UI.LIVE is the "on / go" green (always paired
-- with text or a shape), UI.AMBER the warning tone.
UI.GLASS = Color3.fromRGB(10, 15, 24)
UI.GLASS_T = 0.3 -- BackgroundTransparency for glass
UI.HAIR = Color3.fromRGB(255, 255, 255) -- hairline stroke color; UI.HAIR_T is its transparency
UI.HAIR_T = 0.88
UI.LIVE = Color3.fromRGB(70, 214, 120)
UI.AMBER = Color3.fromRGB(240, 168, 52)

-- Type sizes, spacing, corners, motion
-- The one HUD type scale: title 20, body 14 (also the floor on phones), caption 12 (desktop only, see UI.caption()),
-- numeric 28 for the big speed. action 16 is for buttons.
UI.SIZE = { caption = 12, body = 14, action = 16, title = 20, numeric = 28, speed = 40 }
UI.SPACE = { xs = 4, sm = 8, md = 12, lg = 16 }
UI.RADIUS = { control = 6, panel = 10, pill = 100 }
UI.FADE = 0.12
UI.FONT = Enum.Font.GothamMedium -- the face the game already renders
UI.FONT_BOLD = Enum.Font.GothamBold
UI.TOUCH_MIN = 44 -- smallest tap target

-- Sizes the HUD layout is built around
UI.MAP_DESKTOP = 176
UI.MAP_PHONE = 92
UI.STRIP_HEIGHT = 34 -- the slim status strip under the map

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

local function channel(c: number): number
	return if c <= 0.03928 then c / 12.92 else ((c + 0.055) / 1.055) ^ 2.4
end

local function luminance(c: Color3): number
	return 0.2126 * channel(c.R) + 0.7152 * channel(c.G) + 0.0722 * channel(c.B)
end

-- WCAG contrast ratio between two colors (1 to 21)
function UI.contrast(a: Color3, b: Color3): number
	local la, lb = luminance(a), luminance(b)
	return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05)
end

-- Turns a loud button color (red, blue, green, anything saturated) into the quiet palette.
-- Already-neutral colors pass through. Only UI.ACCENT can become the accent, and only if accentOk.
function UI.quietColor(requested: Color3, accentOk: boolean): Color3
	if requested == UI.ACCENT then
		return if accentOk then UI.ACCENT_QUIET else UI.QUIET
	end
	local chroma = math.max(requested.R, requested.G, requested.B) - math.min(requested.R, requested.G, requested.B)
	if chroma <= 0.25 then
		return requested
	end
	return if requested == UI.BAD or requested == UI.GOOD then UI.QUIET_ON else UI.QUIET
end

-- How much world decoration (wind, haze, mist) to run: 0 off, 1 reduced, 2 full.
-- Off on graphics levels 1 to 4, reduced on levels 5 to 6 and on phones.
function UI.effectsTier(): number
	local ok, level = pcall(function()
		return (UserSettings().GameSettings.SavedQualityLevel :: any).Value :: number
	end)
	local q = if ok then level else 0
	if q >= 1 and q <= 4 then
		return 0
	end
	if (q >= 5 and q <= 6) or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled) then
		return 1
	end
	return 2
end

-- Input mode ---------------------------------------------------------------------------
-- UserInputService.PreferredInput decides key chips (keyboard), button glyphs (gamepad) or touch buttons, live.

export type InputMode = "keyboard" | "gamepad" | "touch"

local function readInputMode(): InputMode
	local ok, preferred = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if ok and preferred ~= nil then
		local name = (preferred :: any).Name
		if name == "Touch" then
			return "touch"
		elseif name == "Gamepad" then
			return "gamepad"
		end
		return "keyboard"
	end
	-- Older clients without PreferredInput
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "touch"
	end
	return "keyboard"
end

local inputMode: InputMode = readInputMode()
local inputListeners: { (InputMode) -> () } = {}

local function recheckInputMode()
	local now: InputMode = readInputMode()
	if now ~= inputMode then
		inputMode = now
		for _, callback in table.clone(inputListeners) do
			task.spawn(callback, now)
		end
	end
end
do
	local ok, signal = pcall(function()
		return UserInputService:GetPropertyChangedSignal("PreferredInput")
	end)
	if ok then
		signal:Connect(recheckInputMode)
	else
		UserInputService.LastInputTypeChanged:Connect(recheckInputMode)
	end
end

function UI.inputMode(): InputMode
	return inputMode
end

-- Calls back (with the new mode) whenever it changes. Returns a function that stops the callbacks.
function UI.onInputModeChanged(callback: (InputMode) -> ()): () -> ()
	table.insert(inputListeners, callback)
	return function()
		local at = table.find(inputListeners, callback)
		if at then
			table.remove(inputListeners, at)
		end
	end
end

-- Phone / small-window detection ------------------------------------------------------

local COMPACT_WIDTH = 900 -- narrower than this counts as a phone-sized window

local viewportListeners: { () -> () } = {}
local compactListeners: { (boolean) -> () } = {}

local function viewportSize(): Vector2
	local camera = workspace.CurrentCamera :: Camera?
	return if camera then camera.ViewportSize else Vector2.new(1920, 1080)
end

local function computeCompact(): boolean
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return true
	end
	return viewportSize().X < COMPACT_WIDTH
end

local compact = computeCompact()

local function recheck()
	for _, callback in viewportListeners do
		task.spawn(callback)
	end
	local now = computeCompact()
	if now ~= compact then
		compact = now
		for _, callback in compactListeners do
			task.spawn(callback, now)
		end
	end
end

local hookedCamera: Camera? = nil
local cameraConnection: RBXScriptConnection? = nil
local function hookCamera()
	local camera = workspace.CurrentCamera :: Camera?
	if camera and camera ~= hookedCamera then
		hookedCamera = camera
		if cameraConnection then
			cameraConnection:Disconnect()
		end
		cameraConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(recheck)
	end
	recheck()
end
hookCamera()
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookCamera)
UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(recheck)
UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(recheck)

-- True on phones (touch, no keyboard) and in windows narrower than 900px
function UI.isCompact(): boolean
	return compact
end

-- Calls back (with the new value) whenever isCompact() flips
function UI.onCompactChanged(callback: (boolean) -> ())
	table.insert(compactListeners, callback)
end

-- Calls back whenever the viewport size changes
function UI.onViewportChanged(callback: () -> ())
	table.insert(viewportListeners, callback)
end

function UI.viewportSize(): Vector2
	return viewportSize()
end

function UI.mapSize(): number
	return if compact then UI.MAP_PHONE else UI.MAP_DESKTOP
end

-- 12 on desktop, 14 in a phone-sized window (nothing smaller than 14 there)
function UI.caption(): number
	return if compact then UI.SIZE.body else UI.SIZE.caption
end

-- The bottom-left (phone: top-left) cluster: round map, then the strip under it. Width and height in pixels.
function UI.clusterSize(): Vector2
	local map = UI.mapSize()
	return Vector2.new(map + (if compact then 44 else 40), map + 6 + UI.STRIP_HEIGHT)
end

function UI.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
end

-- The look of a big centered panel (menu, MDT, store, locker, team picker, dealer): deep surface, 10 px corners, hairline.
-- Hand-built panels call this instead of picking their own corner and color.
function UI.skinPanel(frame: GuiObject, radius: number?): UIStroke
	frame.BackgroundColor3 = UI.PANEL
	frame.BackgroundTransparency = 0.03
	frame.BorderSizePixel = 0
	local existing = frame:FindFirstChildOfClass("UICorner")
	if existing then
		existing.CornerRadius = UDim.new(0, radius or UI.RADIUS.panel)
	else
		UI.corner(frame, radius or UI.RADIUS.panel)
	end
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Hairline"
	stroke.Color = UI.HAIR
	stroke.Transparency = 0.8
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return stroke
end

-- Translucent dark container with a hairline: the HUD surface. Returns the stroke so callers can light it
-- (UI.EDGE) for an active state.
function UI.glass(item: GuiObject, radius: number?, transparency: number?): UIStroke
	item.BackgroundColor3 = UI.GLASS
	item.BackgroundTransparency = transparency or UI.GLASS_T
	item.BorderSizePixel = 0
	UI.corner(item, radius or UI.RADIUS.control)
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Hairline"
	stroke.Color = UI.HAIR
	stroke.Transparency = UI.HAIR_T
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = item
	return stroke
end

-- A ScreenGui in PlayerGui. It sits inside the safe area (notches, the Roblox top bar) via CoreUISafeInsets.
function UI.screen(name: string, displayOrder: number?): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder or 10
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

-- Keeps a fixed-width element from being wider than the screen (adds a UISizeConstraint)
function UI.fitWidth(obj: GuiObject, margin: number?)
	local m = margin or 12
	local constraint = Instance.new("UISizeConstraint")
	constraint.Parent = obj
	local function update()
		constraint.MaxSize = Vector2.new(math.max(viewportSize().X - m * 2, 200), math.huge)
	end
	update()
	UI.onViewportChanged(update)
end

-- Key chip: a small rounded square with the key on it. Only shown to keyboard players (it follows the input
-- mode live), so touch and gamepad screens don't carry key letters nobody can press.
function UI.keyChip(parent: Instance, key: string, textSize: number?): TextLabel
	local chip = Instance.new("TextLabel")
	chip.Name = "KeyChip"
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.Size = UDim2.fromOffset(0, 22)
	chip.BackgroundColor3 = UI.NEUTRAL
	chip.TextColor3 = UI.TEXT
	chip.Font = UI.FONT_BOLD
	chip.TextSize = textSize or UI.SIZE.caption + 2
	chip.Text = key
	chip.Visible = inputMode == "keyboard"
	chip.Parent = parent
	UI.corner(chip, 4)
	local stroke = Instance.new("UIStroke")
	stroke.Color = UI.MUTED
	stroke.Transparency = 0.5
	stroke.Thickness = 1
	stroke.Parent = chip
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.Parent = chip
	local stop = UI.onInputModeChanged(function(mode)
		chip.Visible = mode == "keyboard"
	end)
	chip.Destroying:Once(stop)
	return chip
end

-- Main panels: one at a time ------------------------------------------------------------
-- A "main" panel is a big window (menu, MDT, phone, store). Showing one hides the others. Prompts that need an
-- answer (ID request, traffic stop) are made with { prompt = true }: they never join, so they are never closed by
-- opening something else and never close anything themselves. Code that just sets frame.Visible = true on a
-- registered panel gets the same behavior, so untouched controllers follow the rule.

local mainPanels: { [GuiObject]: boolean } = InstanceMap() :: any
local panelListeners: { (GuiObject) -> () } = {}

-- Makes a frame one of the main panels (UI.panel does this for you; call it for hand-built frames)
function UI.registerPanel(frame: GuiObject)
	if mainPanels[frame] then
		return
	end
	mainPanels[frame] = true
	frame:GetPropertyChangedSignal("Visible"):Connect(function()
		if not frame.Visible then
			return
		end
		for other in mainPanels :: any do
			if other ~= frame and (other :: GuiObject).Visible then
				(other :: GuiObject).Visible = false
			end
		end
		for _, callback in panelListeners do
			task.spawn(callback, frame)
		end
	end)
end

function UI.openPanel(frame: GuiObject)
	UI.registerPanel(frame)
	frame.Visible = true
end

function UI.closePanel(frame: GuiObject)
	frame.Visible = false
end

-- True while any main panel is showing
function UI.isPanelOpen(): boolean
	for panel in mainPanels :: any do
		if (panel :: GuiObject).Visible then
			return true
		end
	end
	return false
end

-- Calls back with the panel that just opened
function UI.onPanelOpened(callback: (GuiObject) -> ())
	table.insert(panelListeners, callback)
end

-- B on a gamepad closes the open panel (Escape belongs to Roblox)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.ButtonB and not UserInputService:GetFocusedTextBox() then
		for panel in mainPanels :: any do
			(panel :: GuiObject).Visible = false
		end
	end
end)

export type PanelOptions = {
	prompt: boolean?, -- needs an answer: never closed by, and never closes, other panels
	footer: boolean?, -- adds a pinned footer under the scrolling list (the 4th return value)
}

-- A centered panel with a title and a close button. Content goes in the returned list frame,
-- which scrolls. The panel is as tall as its content up to the screen height, and never wider
-- than the screen, so it fits a phone. With opts.footer the main action goes in the returned footer
-- frame (list layout, always visible, outside the scrolling part).
function UI.panel(parent: Instance, title: string, width: number?, opts: PanelOptions?): (Frame, ScrollingFrame, TextLabel, Frame)
	local maxWidth = width or 380
	local wantsFooter = opts ~= nil and opts.footer == true
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(maxWidth, 100)
	frame.BackgroundColor3 = UI.PANEL
	frame.Visible = false
	frame.Parent = parent
	UI.corner(frame, UI.RADIUS.panel)
	local edge = Instance.new("UIStroke")
	edge.Color = UI.HAIR
	edge.Thickness = 1
	edge.Transparency = 0.8
	edge.Parent = frame
	frame.BackgroundTransparency = 0.03

	local pad = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(pad :: any)[side] = UDim.new(0, 16)
	end
	pad.Parent = frame

	local heading = Instance.new("TextLabel")
	heading.Size = UDim2.new(1, -52, 0, 40)
	heading.BackgroundTransparency = 1
	heading.Text = title
	heading.TextColor3 = UI.TEXT
	heading.Font = UI.FONT_BOLD
	heading.TextSize = UI.SIZE.title
	heading.TextXAlignment = Enum.TextXAlignment.Left
	heading.TextTruncate = Enum.TextTruncate.AtEnd
	heading.Parent = frame

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, 0)
	close.Size = UDim2.fromOffset(UI.TOUCH_MIN, 40)
	close.BackgroundColor3 = UI.QUIET
	close.Text = "X"
	close.TextColor3 = UI.TEXT
	close.Font = UI.FONT_BOLD
	close.TextSize = UI.SIZE.body
	close.Parent = frame
	UI.corner(close, UI.RADIUS.control)
	close.Activated:Connect(function()
		UI.closePanel(frame)
	end)

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(0, 48)
	list.Size = UDim2.new(1, 0, 1, -48)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.ScrollBarThickness = 4
	list.ScrollBarImageTransparency = 0.4
	list.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local footer = Instance.new("Frame")
	footer.Name = "Footer"
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, 0)
	footer.AutomaticSize = Enum.AutomaticSize.Y
	footer.BackgroundTransparency = 1
	footer.Visible = wantsFooter
	footer.Parent = frame
	local footerLayout = Instance.new("UIListLayout")
	footerLayout.Padding = UDim.new(0, 6)
	footerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	footerLayout.Parent = footer

	-- Size the panel to its content, capped to the space the screen has
	local function fit()
		local host = frame.Parent
		local space = Vector2.zero
		if host and host:IsA("GuiBase2d") then
			space = (host :: GuiBase2d).AbsoluteSize
		end
		if space.X < 100 or space.Y < 100 then
			space = viewportSize()
		end
		local footerHeight = if wantsFooter and footerLayout.AbsoluteContentSize.Y > 0 then footerLayout.AbsoluteContentSize.Y + 8 else 0
		list.Size = UDim2.new(1, 0, 1, -(48 + footerHeight))
		local w = math.max(math.min(maxWidth, space.X - 16), 200)
		local wanted = layout.AbsoluteContentSize.Y + 48 + 32 + footerHeight -- header row + padding + footer
		local h = math.min(wanted, space.Y - 16)
		frame.Size = UDim2.fromOffset(w, math.max(h, 90))
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	footerLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	frame:GetPropertyChangedSignal("Visible"):Connect(fit)
	UI.onViewportChanged(fit)
	if parent:IsA("GuiBase2d") then
		(parent :: GuiBase2d):GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	end
	fit()

	if not (opts ~= nil and opts.prompt == true) then
		UI.registerPanel(frame)
	end

	return frame, list, heading, footer
end

function UI.clear(list: Instance)
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

function UI.label(parent: Instance, text: string, size: number?, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = nextOrder()
	local textSize = math.max(size or 14, 14) -- nothing under 14 so it stays readable on a phone
	l.Size = UDim2.new(1, 0, 0, textSize + 8)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextWrapped = true
	l.TextColor3 = color or UI.MUTED
	l.Font = Enum.Font.Gotham
	l.TextSize = textSize
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

function UI.button(parent: Instance, text: string, callback: () -> (), color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.LayoutOrder = nextOrder()
	b.Size = UDim2.new(1, 0, 0, if compact then UI.TOUCH_MIN else 34)
	-- A panel-colored button would vanish on its panel, so that means "neutral": a shade lighter
	b.BackgroundColor3 = if color == UI.PANEL then UI.NEUTRAL else color or UI.DARK
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = UI.FONT_BOLD
	b.TextSize = UI.SIZE.action
	b.TextWrapped = true
	b.Parent = parent
	UI.corner(b, UI.RADIUS.control)
	local edge = Instance.new("UIStroke")
	edge.Color = UI.HAIR
	edge.Transparency = 0.85
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = b
	b.Activated:Connect(callback)
	return b
end

function UI.textbox(parent: Instance, placeholder: string): TextBox
	local box = Instance.new("TextBox")
	box.LayoutOrder = nextOrder()
	box.Size = UDim2.new(1, 0, 0, if compact then UI.TOUCH_MIN else 34)
	box.BackgroundColor3 = UI.DARK
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = UI.MUTED
	box.Text = ""
	box.TextColor3 = UI.TEXT
	box.Font = UI.FONT
	box.TextSize = UI.SIZE.action
	box.ClearTextOnFocus = false
	box.Parent = parent
	UI.corner(box, UI.RADIUS.control)
	local edge = Instance.new("UIStroke")
	edge.Color = UI.HAIR
	edge.Transparency = 0.82
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = box
	return box
end

function UI.money(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return "$" .. formatted
end

-- HUD slots --------------------------------------------------------------------------------
-- Corner widgets (the menu chip, the context stack, the driving dash, ammo / radar / taser, the radio feed, the
-- objective card and toasts) live in slots instead of at hand-picked coordinates. A slot is a Frame with its own
-- list layout, so nothing placed in one can overlap another. Parent your element to UI.slot("tool") and set its
-- Size; position and anchor are ignored. Empty or hidden slots take no room.
--
--   desktop: bottom left "cluster" (map + strip, fixed size, HUD and Minimap fill it), "radio" above it;
--            bottom right rail, bottom up: menu, dash, tool; "context" bottom center-right; "top" top center.
--   phone:   top left cluster, "radio" under it; right edge above jump: context, tool; menu top right;
--            driving: "strip" (emergency icons) and "drive" (touch buttons) as 2 x 2 blocks down the right edge from the
--            menu, the "dash" gauge left of them, and the rail moves left of the gauge. Center third stays clear.
--   "chips": vertical badge column (mic, REC, wanted) the HUD places on the map's ring.

local PHONE_JUMP_RESERVE = 172 -- bottom right px kept clear for the jump button
local PHONE_GRID = 104 -- a 2 x 2 block of 44 px touch buttons plus its gap (kept short so it ends above the jump button)
local PHONE_GAUGE = 116

local slotGui: ScreenGui? = nil
local rail: Frame? = nil
local slots: { [string]: Frame } = {}
local driveLayout = { driving = false, emergency = false }

local function makeSlotFrame(name: string): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.Size = UDim2.new()
	f.AutomaticSize = Enum.AutomaticSize.XY
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, 6)
	layout.Parent = f
	return f
end

local function layoutSlots()
	local g, r = slotGui, rail
	if not g or not r then
		return
	end
	local view = viewportSize()
	local top, radio, dash, menu = slots.top, slots.radio, slots.dash, slots.menu
	local context, cluster, strip, drive = slots.context, slots.cluster, slots.strip, slots.drive
	local clusterBox = UI.clusterSize()
	local cw, ch = clusterBox.X, clusterBox.Y
	cluster.AutomaticSize = Enum.AutomaticSize.None
	cluster.Size = UDim2.fromOffset(cw, ch)
	if compact then
		cluster.AnchorPoint = Vector2.zero
		cluster.Position = UDim2.fromOffset(8, 8)
		local columns = PHONE_GRID + (if driveLayout.emergency then PHONE_GRID else 0)
		local gaugeRight = 8 + columns + 4
		local railShift = if driveLayout.driving then gaugeRight + PHONE_GAUGE + 8 else 8
		r.AnchorPoint = Vector2.new(1, 1)
		r.Position = UDim2.new(1, -railShift, 1, -PHONE_JUMP_RESERVE)
		context.Parent = r
		context.Position = UDim2.new()
		context.AnchorPoint = Vector2.zero
		menu.Parent = g
		menu.AnchorPoint = Vector2.new(1, 0)
		menu.Position = UDim2.new(1, -8, 0, 8)
		menu.AutomaticSize = Enum.AutomaticSize.XY
		strip.AnchorPoint = Vector2.new(1, 0)
		strip.Position = UDim2.new(1, -8, 0, 64)
		drive.AnchorPoint = Vector2.new(1, 0)
		drive.Position = UDim2.new(1, -(8 + (if driveLayout.emergency then PHONE_GRID else 0)), 0, 64)
		dash.Parent = g
		dash.AnchorPoint = Vector2.new(1, 1)
		dash.Position = UDim2.new(1, -gaugeRight, 1, -PHONE_JUMP_RESERVE)
		dash.AutomaticSize = Enum.AutomaticSize.None
		dash.Size = UDim2.fromOffset(PHONE_GAUGE + 24, 210) -- fixed box, bottom right of the gauge area, bottom aligned
		radio.AnchorPoint = Vector2.zero
		radio.Position = UDim2.fromOffset(8, 8 + ch + 8)
		radio.Size = UDim2.fromOffset(cw + 80, 0)
		radio.AutomaticSize = Enum.AutomaticSize.Y
		top.AnchorPoint = Vector2.zero
		top.Position = UDim2.fromOffset(8 + cw + 8, 8)
		top.Size = UDim2.fromOffset(math.max(view.X - (8 + cw + 8) - 64, 180), 0)
		top.AutomaticSize = Enum.AutomaticSize.Y
	else
		cluster.AnchorPoint = Vector2.new(0, 1)
		cluster.Position = UDim2.new(0, 16, 1, -16)
		r.AnchorPoint = Vector2.new(1, 1)
		r.Position = UDim2.new(1, -16, 1, -16)
		menu.Parent = r
		menu.Position = UDim2.new()
		menu.AnchorPoint = Vector2.zero
		dash.Parent = r
		dash.AnchorPoint = Vector2.zero
		dash.Position = UDim2.new()
		dash.Size = UDim2.new()
		dash.AutomaticSize = Enum.AutomaticSize.XY
		context.Parent = g
		context.AnchorPoint = Vector2.new(0, 1)
		context.Position = UDim2.new(0.5, 104, 1, -20)
		radio.AnchorPoint = Vector2.new(0, 1)
		radio.Position = UDim2.new(0, 16, 1, -(16 + ch + 8))
		radio.Size = UDim2.fromOffset(300, 0)
		radio.AutomaticSize = Enum.AutomaticSize.Y
		top.AnchorPoint = Vector2.new(0.5, 0)
		top.Position = UDim2.new(0.5, 0, 0, 8)
		top.Size = UDim2.fromOffset(math.min(440, view.X - 24), 0)
		top.AutomaticSize = Enum.AutomaticSize.Y
	end
	(context:FindFirstChildOfClass("UIListLayout") :: UIListLayout).HorizontalAlignment = if compact then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
	-- Order inside the rail, top to bottom (so the menu chip is the bottom one on desktop)
	context.LayoutOrder = 1
	slots.tool.LayoutOrder = 2
	dash.LayoutOrder = 3
	menu.LayoutOrder = 4
end

local function ensureSlots()
	if slotGui then
		return
	end
	local g = UI.screen("HUDSlots", 6)
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- a child always draws above its parent (Instance.new defaults to Global)
	slotGui = g
	local r = Instance.new("Frame")
	r.Name = "Rail"
	r.BackgroundTransparency = 1
	r.Size = UDim2.new()
	r.AutomaticSize = Enum.AutomaticSize.XY
	r.Parent = g
	local railLayout = Instance.new("UIListLayout")
	railLayout.SortOrder = Enum.SortOrder.LayoutOrder
	railLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	railLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	railLayout.Padding = UDim.new(0, 8)
	railLayout.Parent = r
	rail = r
	for _, name in { "context", "tool", "dash", "menu", "radio", "top", "chips", "cluster", "strip", "drive" } do
		local f = makeSlotFrame(name)
		slots[name] = f
		local listLayout = f:FindFirstChildOfClass("UIListLayout") :: UIListLayout
		if name == "chips" then
			-- Badges on the map ring (mic, REC, wanted). The HUD parents this into the cluster and places it.
			listLayout.VerticalAlignment = Enum.VerticalAlignment.Top
			listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
			listLayout.Padding = UDim.new(0, 4)
		elseif name == "cluster" then
			listLayout:Destroy() -- its children place themselves
			f.Parent = g
		elseif name == "strip" or name == "drive" then
			listLayout.FillDirection = Enum.FillDirection.Horizontal
			listLayout.Wraps = true
			listLayout.VerticalAlignment = Enum.VerticalAlignment.Top
			listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
			listLayout.Padding = UDim.new(0, 4)
			f.AutomaticSize = Enum.AutomaticSize.Y
			f.Size = UDim2.fromOffset(PHONE_GRID - 8, 0) -- two 44 px buttons per row
			f.Parent = g
		else
			f.Parent = if name == "radio" or name == "top" then g else r
		end
	end
	-- Left and top slots stack top-down / left-aligned
	for _, name in { "radio", "top" } do
		local layout = slots[name]:FindFirstChildOfClass("UIListLayout") :: UIListLayout
		layout.HorizontalAlignment = if name == "top" then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left
		layout.VerticalAlignment = if name == "top" then Enum.VerticalAlignment.Top else Enum.VerticalAlignment.Bottom
	end
	local contextLayout = slots.context:FindFirstChildOfClass("UIListLayout") :: UIListLayout
	contextLayout.Padding = UDim.new(0, 4)
	layoutSlots()
	UI.onCompactChanged(layoutSlots)
	UI.onViewportChanged(layoutSlots)
end

-- "context", "tool", "dash", "menu", "radio", "top", "chips", "cluster", "strip" or "drive"
function UI.slot(name: string): Frame
	ensureSlots()
	local f = slots[name]
	assert(f, `UI.slot: no slot called {name}`)
	return f
end

-- The dash tells the layout when you are driving and whether the car has the emergency strip (phone columns)
function UI.setDriveLayout(driving: boolean, emergency: boolean)
	if driveLayout.driving == driving and driveLayout.emergency == emergency then
		return
	end
	driveLayout.driving = driving
	driveLayout.emergency = emergency
	ensureSlots()
	layoutSlots()
end

return UI
