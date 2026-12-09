--!strict
-- Player reports (blueprint 13). Everyone gets a "Report" button on the Dispatch action bar. The
-- panel picks a player, a category and optional text, then sends it to the server. The server's
-- Notify toast says whether it went through.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = require(script.Parent:WaitForChild("UI"))

local report = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Report") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("Report", 16)

local CATEGORIES = { "RDM", "VDM", "Fail-RP", "Harassment", "Exploiting", "Combat logging", "Agency abuse", "Reward farming", "Other" }
local TEXT_MAX = 200

local selectedUser: number? = nil
local selectedCategory: string? = nil

local panel, list = UI.panel(gui, "Report a player", 360)

UI.label(list, "Player", 13)
local playerBox = Instance.new("ScrollingFrame")
playerBox.LayoutOrder = 1000
playerBox.Size = UDim2.new(1, 0, 0, 120)
playerBox.BackgroundColor3 = UI.DARK
playerBox.BorderSizePixel = 0
playerBox.CanvasSize = UDim2.new()
playerBox.AutomaticCanvasSize = Enum.AutomaticSize.Y
playerBox.ScrollBarThickness = 4
playerBox.Parent = list
UI.corner(playerBox, 6)
local playerLayout = Instance.new("UIListLayout")
playerLayout.Padding = UDim.new(0, 2)
playerLayout.Parent = playerBox

UI.label(list, "What happened", 13).LayoutOrder = 1001
local categoryBox = Instance.new("Frame")
categoryBox.LayoutOrder = 1002
categoryBox.Size = UDim2.new(1, 0, 0, 0)
categoryBox.AutomaticSize = Enum.AutomaticSize.Y
categoryBox.BackgroundTransparency = 1
categoryBox.Parent = list
local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.new(0.333, -4, 0, 40)
grid.CellPadding = UDim2.fromOffset(4, 4)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = categoryBox

local textBox = UI.textbox(list, "Details (optional, 200 characters)")
textBox.LayoutOrder = 1003

local playerButtons: { [number]: TextButton } = {}
local categoryButtons: { [string]: TextButton } = {}

local function refreshColors()
	for userId, b in playerButtons do
		b.BackgroundColor3 = if userId == selectedUser then UI.ACCENT else UI.PANEL
	end
	for name, b in categoryButtons do
		b.BackgroundColor3 = if name == selectedCategory then UI.ACCENT else UI.DARK
	end
end

for i, name in CATEGORIES do
	local b = Instance.new("TextButton")
	b.LayoutOrder = i
	b.BackgroundColor3 = UI.DARK
	b.Text = name
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.TextWrapped = true
	b.Parent = categoryBox
	UI.corner(b, 6)
	b.Activated:Connect(function()
		selectedCategory = name
		refreshColors()
	end)
	categoryButtons[name] = b
end

local function rebuildPlayers()
	for _, child in playerBox:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	table.clear(playerButtons)
	local others = {}
	for _, p in Players:GetPlayers() do
		if p ~= player then
			table.insert(others, p)
		end
	end
	table.sort(others, function(a, b)
		return string.lower(a.Name) < string.lower(b.Name)
	end)
	if selectedUser and not Players:GetPlayerByUserId(selectedUser) then
		selectedUser = nil
	end
	for i, p in others do
		local b = Instance.new("TextButton")
		b.LayoutOrder = i
		b.Size = UDim2.new(1, -6, 0, 28)
		b.BackgroundColor3 = UI.PANEL
		b.Text = if p.DisplayName == p.Name then p.Name else `{p.DisplayName} (@{p.Name})`
		b.TextColor3 = UI.TEXT
		b.Font = Enum.Font.Gotham
		b.TextSize = 14
		b.Parent = playerBox
		UI.corner(b, 6)
		local userId = p.UserId
		b.Activated:Connect(function()
			selectedUser = userId
			refreshColors()
		end)
		playerButtons[userId] = b
	end
	refreshColors()
end

local send: TextButton
send = UI.button(list, "Send report", function()
	local target, category = selectedUser, selectedCategory
	if not target or not category then
		send.Text = "Pick a player and a category first"
		task.delay(2, function()
			send.Text = "Send report"
		end)
		return
	end
	local text = string.gsub(textBox.Text, "%c", " ")
	if utf8.len(text) == nil then
		text = ""
	elseif (utf8.len(text) :: number) > TEXT_MAX then
		text = string.sub(text, 1, (utf8.offset(text, TEXT_MAX + 1) :: number) - 1)
	end
	report:FireServer("report", target, category, text)
	textBox.Text = ""
	selectedCategory = nil
	panel.Visible = false
end, UI.GOOD)
send.LayoutOrder = 1004

local function toggle()
	if panel.Visible then
		panel.Visible = false
	else
		rebuildPlayers()
		panel.Visible = true
	end
end

Players.PlayerAdded:Connect(function()
	if panel.Visible then
		rebuildPlayers()
	end
end)
Players.PlayerRemoving:Connect(function()
	if panel.Visible then
		task.defer(rebuildPlayers)
	end
end)

task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Report"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 30
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(toggle)
end)
