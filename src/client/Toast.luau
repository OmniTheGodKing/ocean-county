--!strict
-- Short messages under the objective card. Toast.show("Get closer.")
-- Up to 3 show at once (newest at the bottom); a fourth pushes the oldest out. They live in the HUD's "top" slot.

local TweenService = game:GetService("TweenService")

local UI = require(script.Parent:WaitForChild("UI"))

local Toast = {}

local MAX_TOASTS = 3

type Entry = { label: TextLabel, id: number }
local entries: { Entry } = {}
local nextId = 0

local function dismiss(entry: Entry)
	local at = table.find(entries, entry)
	if not at then
		return
	end
	table.remove(entries, at)
	local label = entry.label
	TweenService:Create(label, TweenInfo.new(UI.FADE * 2.5), { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
	task.delay(UI.FADE * 2.5, function()
		label:Destroy()
	end)
end

function Toast.show(text: string, duration: number?)
	nextId += 1
	local label = Instance.new("TextLabel")
	label.LayoutOrder = nextId
	label.Size = UDim2.fromOffset(0, 36)
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.TextWrapped = true
	label.BackgroundColor3 = UI.DARK
	label.BackgroundTransparency = 1
	label.TextColor3 = UI.TEXT
	label.TextTransparency = 1
	label.Font = UI.FONT
	label.TextSize = UI.SIZE.action
	label.Text = text
	label.Parent = UI.slot("top")

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 16)
	pad.PaddingRight = UDim.new(0, 16)
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = label
	UI.corner(label, UI.RADIUS.control)
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(0, 36)
	limit.MaxSize = Vector2.new(math.max(UI.viewportSize().X - 24, 200), math.huge)
	limit.Parent = label
	TweenService:Create(label, TweenInfo.new(UI.FADE), { BackgroundTransparency = 0.1, TextTransparency = 0 }):Play()

	local entry: Entry = { label = label, id = nextId }
	table.insert(entries, entry)
	while #entries > MAX_TOASTS do
		dismiss(entries[1])
	end
	task.delay(duration or 2.5, function()
		dismiss(entry)
	end)
end

return Toast
