--!strict
-- Small helpers so every menu looks the same.

local Players = game:GetService("Players")

local UI = {}

UI.DARK = Color3.fromRGB(18, 22, 30)
UI.PANEL = Color3.fromRGB(30, 36, 48)
UI.TEXT = Color3.fromRGB(235, 238, 245)
UI.MUTED = Color3.fromRGB(150, 158, 175)
UI.ACCENT = Color3.fromRGB(60, 120, 255)
UI.GOOD = Color3.fromRGB(40, 150, 80)
UI.BAD = Color3.fromRGB(180, 50, 50)

local order = 0
local function nextOrder(): number
	order += 1
	return order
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

-- A centered panel with a title and a close button. Content goes in the returned list frame.
function UI.panel(parent: Instance, title: string, width: number?): (Frame, Frame, TextLabel)
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(width or 380, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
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
	heading.Size = UDim2.new(1, -40, 0, 28)
	heading.BackgroundTransparency = 1
	heading.Text = title
	heading.TextColor3 = UI.TEXT
	heading.Font = Enum.Font.GothamBold
	heading.TextSize = 20
	heading.TextXAlignment = Enum.TextXAlignment.Left
	heading.Parent = frame

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, 0)
	close.Size = UDim2.fromOffset(28, 28)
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

	local list = Instance.new("Frame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(0, 36)
	list.Size = UDim2.new(1, 0, 0, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.BackgroundTransparency = 1
	list.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	-- AutomaticSize ignores the list's offset, so pad the bottom to make room
	local spacer = Instance.new("UIPadding")
	spacer.PaddingBottom = UDim.new(0, 36)
	spacer.Parent = list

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
	l.Size = UDim2.new(1, 0, 0, (size or 14) + 8)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextWrapped = true
	l.TextColor3 = color or UI.MUTED
	l.Font = Enum.Font.Gotham
	l.TextSize = size or 14
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

function UI.button(parent: Instance, text: string, callback: () -> (), color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.LayoutOrder = nextOrder()
	b.Size = UDim2.new(1, 0, 0, 34)
	b.BackgroundColor3 = color or UI.DARK
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 15
	b.Parent = parent
	UI.corner(b, 6)
	b.Activated:Connect(callback)
	return b
end

function UI.textbox(parent: Instance, placeholder: string): TextBox
	local box = Instance.new("TextBox")
	box.LayoutOrder = nextOrder()
	box.Size = UDim2.new(1, 0, 0, 34)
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
