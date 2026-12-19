--!strict
-- Small helpers so every menu looks the same.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local UI = {}

UI.DARK = Color3.fromRGB(18, 22, 30)
UI.PANEL = Color3.fromRGB(30, 36, 48)
UI.NEUTRAL = Color3.fromRGB(52, 61, 78)
UI.TEXT = Color3.fromRGB(235, 238, 245)
UI.MUTED = Color3.fromRGB(150, 158, 175)
UI.ACCENT = Color3.fromRGB(60, 120, 255)
UI.GOOD = Color3.fromRGB(40, 150, 80)
UI.BAD = Color3.fromRGB(180, 50, 50)

-- Quiet palette (opt-in: nothing above changed, so existing screens keep their colors).
-- Most buttons sit on QUIET, a lit/active one on QUIET_ON, red stays for Panic and 911 (UI.BAD),
-- and ACCENT_QUIET marks the one most useful next action. UI.TEXT on each is at least 4.5:1.
UI.QUIET = Color3.fromRGB(40, 47, 62)
UI.QUIET_ON = Color3.fromRGB(72, 84, 108)
UI.ACCENT_QUIET = Color3.fromRGB(36, 92, 210)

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
local function hookCamera()
	local camera = workspace.CurrentCamera :: Camera?
	if camera and camera ~= hookedCamera then
		hookedCamera = camera
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(recheck)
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

function UI.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
end

function UI.screen(name: string, displayOrder: number?): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder or 10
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

-- Moves a button that lives in its own ScreenGui into the Dispatch ActionBar while compact
-- (so it joins the Menu grid instead of sitting under the thumbstick), and back on desktop.
function UI.dockInBar(button: TextButton, barOrder: number)
	local homeParent = button.Parent
	local homeOrder = button.LayoutOrder
	task.spawn(function()
		local dispatchGui = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
		local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
		if not bar or not homeParent then
			return
		end
		local function apply(isCompact: boolean)
			if isCompact then
				button.LayoutOrder = barOrder
				button.Parent = bar
			else
				button.LayoutOrder = homeOrder
				button.Parent = homeParent
			end
		end
		apply(compact)
		UI.onCompactChanged(apply)
	end)
end

-- A centered panel with a title and a close button. Content goes in the returned list frame,
-- which scrolls. The panel is as tall as its content up to the screen height, and never wider
-- than the screen, so it fits a phone.
function UI.panel(parent: Instance, title: string, width: number?): (Frame, ScrollingFrame, TextLabel)
	local maxWidth = width or 380
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(maxWidth, 100)
	frame.BackgroundColor3 = UI.PANEL
	frame.Visible = false
	frame.Parent = parent
	UI.corner(frame, 12)

	local pad = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(pad :: any)[side] = UDim.new(0, 16)
	end
	pad.Parent = frame

	local heading = Instance.new("TextLabel")
	heading.Size = UDim2.new(1, -44, 0, 32)
	heading.BackgroundTransparency = 1
	heading.Text = title
	heading.TextColor3 = UI.TEXT
	heading.Font = Enum.Font.GothamBold
	heading.TextSize = 20
	heading.TextXAlignment = Enum.TextXAlignment.Left
	heading.TextTruncate = Enum.TextTruncate.AtEnd
	heading.Parent = frame

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, 0)
	close.Size = UDim2.fromOffset(36, 32)
	close.BackgroundColor3 = UI.DARK
	close.Text = "X"
	close.TextColor3 = UI.MUTED
	close.Font = Enum.Font.GothamBold
	close.TextSize = 14
	close.Parent = frame
	UI.corner(close, 6)
	close.Activated:Connect(function()
		frame.Visible = false
	end)

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(0, 40)
	list.Size = UDim2.new(1, 0, 1, -40)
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
		local w = math.max(math.min(maxWidth, space.X - 16), 200)
		local wanted = layout.AbsoluteContentSize.Y + 40 + 32 -- header row + padding
		local h = math.min(wanted, space.Y - 16)
		frame.Size = UDim2.fromOffset(w, math.max(h, 90))
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	frame:GetPropertyChangedSignal("Visible"):Connect(fit)
	UI.onViewportChanged(fit)
	if parent:IsA("GuiBase2d") then
		(parent :: GuiBase2d):GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	end
	fit()

	return frame, list, heading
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
	b.Size = UDim2.new(1, 0, 0, if compact then 40 else 34)
	-- A panel-colored button would vanish on its panel, so that means "neutral": a shade lighter
	b.BackgroundColor3 = if color == UI.PANEL then UI.NEUTRAL else color or UI.DARK
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 15
	b.TextWrapped = true
	b.Parent = parent
	UI.corner(b, 6)
	b.Activated:Connect(callback)
	return b
end

function UI.textbox(parent: Instance, placeholder: string): TextBox
	local box = Instance.new("TextBox")
	box.LayoutOrder = nextOrder()
	box.Size = UDim2.new(1, 0, 0, if compact then 40 else 34)
	box.BackgroundColor3 = UI.DARK
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = UI.MUTED
	box.Text = ""
	box.TextColor3 = UI.TEXT
	box.Font = Enum.Font.Gotham
	box.TextSize = 15
	box.ClearTextOnFocus = false
	box.Parent = parent
	UI.corner(box, 6)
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

return UI
