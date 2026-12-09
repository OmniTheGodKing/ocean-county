--!strict
-- The "pick your side" menu. Shows on join, and again from the Change Team button or M.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local UI = require(script.Parent:WaitForChild("UI"))
local chooseTeam = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ChooseTeam") :: RemoteFunction

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local DARK = Color3.fromRGB(18, 22, 30)
local PANEL = Color3.fromRGB(30, 36, 48)
local TEXT = Color3.fromRGB(235, 238, 245)
local MUTED = Color3.fromRGB(150, 158, 175)

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color
	l.Font = font
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.new(1, 0, 0, size + 6)
	l.Parent = parent
	return l
end

-- Root
local gui = Instance.new("ScreenGui")
gui.Name = "TeamMenu"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = DARK
backdrop.BackgroundTransparency = 0.25
backdrop.Parent = gui

-- Scrolls when there are more teams than the screen has room for (phones)
local panel = Instance.new("ScrollingFrame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.new(0, 420, 0, 400)
panel.BackgroundColor3 = PANEL
panel.BorderSizePixel = 0
panel.CanvasSize = UDim2.new()
panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
panel.ScrollingDirection = Enum.ScrollingDirection.Y
panel.ScrollBarThickness = 4
panel.Parent = backdrop
corner(panel, 12)

local padding = Instance.new("UIPadding")
padding.PaddingTop = UDim.new(0, 20)
padding.PaddingBottom = UDim.new(0, 20)
padding.PaddingLeft = UDim.new(0, 20)
padding.PaddingRight = UDim.new(0, 20)
padding.Parent = panel

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 10)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = panel

-- Height follows the content, capped to the screen; width never wider than the screen
local function fitPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = workspace.CurrentCamera.ViewportSize
	end
	local wanted = layout.AbsoluteContentSize.Y + 40
	panel.Size = UDim2.fromOffset(math.max(math.min(420, space.X - 16), 200), math.min(wanted, space.Y - 16))
end
layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitPanel)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitPanel)

local title = label(panel, "Ocean County", 28, TEXT, Enum.Font.GothamBold)
title.LayoutOrder = 1
local subtitle = label(panel, "Choose your side", 16, MUTED, Enum.Font.Gotham)
subtitle.LayoutOrder = 2

local status = label(panel, "", 14, Color3.fromRGB(255, 120, 110), Enum.Font.Gotham)
status.LayoutOrder = 1000
status.Visible = false

local closeButton = Instance.new("TextButton")
closeButton.LayoutOrder = 1001
closeButton.Size = UDim2.new(1, 0, 0, 36)
closeButton.BackgroundColor3 = DARK
closeButton.Text = "Close"
closeButton.TextColor3 = MUTED
closeButton.TextSize = 16
closeButton.Font = Enum.Font.GothamMedium
closeButton.Parent = panel
corner(closeButton, 8)

-- Change Team button, bottom left, shown while playing
local openButton = Instance.new("TextButton")
openButton.AnchorPoint = Vector2.new(0, 1)
openButton.Position = UDim2.new(0, 16, 1, -16)
openButton.Size = UDim2.new(0, 160, 0, 36)
openButton.BackgroundColor3 = PANEL
openButton.Text = "Change Team (M)"
openButton.TextColor3 = TEXT
openButton.TextSize = 14
openButton.Font = Enum.Font.GothamMedium
openButton.Parent = gui
corner(openButton, 8)
UI.dockInBar(openButton, 40) -- phones: joins the Menu grid instead of sitting under the thumbstick

local busy = false

local function setOpen(open: boolean)
	backdrop.Visible = open
	openButton.Visible = not open
	-- Close only makes sense once you have a character to go back to
	closeButton.Visible = player.Character ~= nil
	status.Visible = false
end

local function showError(message: string)
	status.Text = message
	status.Visible = true
end

for index, config in TeamConfig.list do
	if not config.enabled then
		continue
	end

	local button = Instance.new("TextButton")
	button.LayoutOrder = 10 + index
	button.Size = UDim2.new(1, 0, 0, 68)
	button.BackgroundColor3 = DARK
	button.AutoButtonColor = true
	button.Text = ""
	button.Parent = panel
	corner(button, 8)

	local stripe = Instance.new("Frame")
	stripe.Size = UDim2.new(0, 6, 1, 0)
	stripe.BackgroundColor3 = config.color.Color
	stripe.BorderSizePixel = 0
	stripe.Parent = button
	corner(stripe, 3)

	local text = Instance.new("Frame")
	text.BackgroundTransparency = 1
	text.Position = UDim2.new(0, 18, 0, 8)
	text.Size = UDim2.new(1, -28, 1, -16)
	text.Parent = button
	local textLayout = Instance.new("UIListLayout")
	textLayout.Padding = UDim.new(0, 2)
	textLayout.Parent = text

	label(text, config.name, 17, TEXT, Enum.Font.GothamBold)
	label(text, config.description, 14, MUTED, Enum.Font.Gotham)

	button.Activated:Connect(function()
		if busy then
			return
		end
		busy = true
		local ok, result, message = pcall(function()
			return chooseTeam:InvokeServer(config.id)
		end)
		busy = false
		if not ok then
			showError("Couldn't reach the server. Try again.")
		elseif result then
			setOpen(false)
		else
			showError(message or "Couldn't join that team.")
		end
	end)
end

closeButton.Activated:Connect(function()
	setOpen(false)
end)

openButton.Activated:Connect(function()
	setOpen(true)
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.M then
		return
	end
	if backdrop.Visible then
		if player.Character then
			setOpen(false)
		end
	else
		setOpen(true)
	end
end)

-- Spawning in always closes it, including when the server picks your team
-- (admin :team, respawns) instead of the buttons above
player.CharacterAdded:Connect(function()
	setOpen(false)
end)

setOpen(player.Character == nil)
