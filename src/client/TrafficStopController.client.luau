--!strict
-- Traffic stops (blueprint 10.1). Law players get a "Stop (K)" button on the action bar.
-- While you have a stop open, a small panel lets you close it. Drivers see a banner.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local UI = require(script.Parent:WaitForChild("UI"))

local trafficStop = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TrafficStop") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("TrafficStop", 15)

local function isLaw(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

-- Officer panel ---------------------------------------------------------------------

local panel, list, heading = UI.panel(gui, "Traffic stop", 280)
panel.AnchorPoint = Vector2.new(1, 0.5)
panel.Position = UDim2.new(1, -16, 0.5, 0)

local function resolveButton(text: string, kind: string, color: Color3?)
	UI.button(list, text, function()
		trafficStop:FireServer("resolve", kind)
	end, color)
end

-- Driver banner ---------------------------------------------------------------------

local banner = Instance.new("TextLabel")
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0, 12)
banner.Size = UDim2.fromOffset(420, 36)
banner.BackgroundColor3 = UI.BAD
banner.TextColor3 = UI.TEXT
banner.Font = Enum.Font.GothamBold
banner.TextSize = 15
banner.Visible = false
banner.Parent = gui
UI.corner(banner)
UI.fitWidth(banner)
banner.TextTruncate = Enum.TextTruncate.AtEnd

local function applyState(state: unknown)
	panel.Visible = false
	banner.Visible = false
	if typeof(state) ~= "table" then
		return
	end
	local s = state :: { [string]: any }
	if s.role == "officer" then
		heading.Text = `Stop {tostring(s.ref)}`
		UI.clear(list)
		UI.label(list, `Driver: {tostring(s.other)}`, 15, UI.TEXT)
		UI.label(list, `Plate: {tostring(s.plate)}`, 15, UI.TEXT)
		UI.label(list, `Reason: {tostring(s.reason)}`, 14)
		UI.label(list, if UI.isCompact() then "Write tickets from the Menu." else "Write tickets with T.", 14)
		resolveButton("Warning", "warning")
		resolveButton("Citation", "citation", UI.ACCENT)
		resolveButton("Assist", "assist", UI.GOOD)
		resolveButton("Order impound", "impound", UI.DARK)
		resolveButton("End", "close", UI.BAD)
		panel.Visible = true
	elseif s.role == "driver" then
		banner.Text = `Traffic stop {tostring(s.ref)}: pull over for {tostring(s.other)}`
		banner.Visible = true
	end
end

trafficStop.OnClientEvent:Connect(function(kind: unknown, state: unknown)
	if kind == "state" then
		applyState(state)
	end
end)

-- Start button + key ------------------------------------------------------------------

local function startStop()
	if isLaw() and player.Character then
		trafficStop:FireServer("start", "Traffic violation")
	end
end

local button: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.ACCENT
	b.Text = "Stop (K)"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 21
	b.Visible = false
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(startStop)
	button = b
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.K then
		startStop()
	end
end)

task.spawn(function()
	while true do
		local b = button
		if b then
			b.Visible = player.Character ~= nil and isLaw()
		end
		task.wait(0.5)
	end
end)

-- Changing team drops any open UI (the server closes the stop when needed)
player:GetPropertyChangedSignal("Team"):Connect(function()
	if not isLaw() then
		panel.Visible = false
	end
end)
