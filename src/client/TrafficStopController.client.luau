--!strict
-- Traffic stops (blueprint 10.1). Law players get a "Stop" row in the Menu (K).
-- While you have a stop open, a small panel lets you close it. Drivers see a banner.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Actions = require(script.Parent:WaitForChild("Actions"))
local UI = require(script.Parent:WaitForChild("UI"))
local VehicleAhead = require(script.Parent:WaitForChild("VehicleAhead"))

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

local panel, list, heading = UI.panel(gui, "Traffic stop", 280, { prompt = true })
panel.AnchorPoint = Vector2.new(1, 0)
panel.Position = UDim2.new(1, -8, 0, 64)

local function resolveButton(text: string, kind: string, color: Color3?)
	UI.button(list, text, function()
		trafficStop:FireServer("resolve", kind)
	end, color)
end

-- Driver banner ---------------------------------------------------------------------

local banner = Instance.new("TextLabel")
banner.LayoutOrder = -1 -- above the objective card and toasts
banner.AutomaticSize = Enum.AutomaticSize.X
banner.Size = UDim2.fromOffset(0, 36)
banner.BackgroundColor3 = UI.EDGE
banner.TextColor3 = UI.TEXT
banner.Font = UI.FONT_BOLD
banner.TextSize = UI.SIZE.body
banner.TextTruncate = Enum.TextTruncate.AtEnd
banner.Visible = false
banner.Parent = UI.slot("top")
UI.corner(banner, UI.RADIUS.control)
local bannerPad = Instance.new("UIPadding")
bannerPad.PaddingLeft = UDim.new(0, 14)
bannerPad.PaddingRight = UDim.new(0, 14)
bannerPad.Parent = banner
UI.fitWidth(banner)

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
		trafficStop:FireServer("start")
	end
end

-- True while sitting in a patrol car's seat
local function inPatrolCar(): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local model = if seat then seat:FindFirstAncestorWhichIsA("Model") else nil
	while model and model:GetAttribute("Police") ~= true do
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return model ~= nil
end

-- Always usable by key (K). Menu row for police; on the HUD only while a car is ahead of your patrol car.
Actions.register({
	id = "traffic_stop",
	label = "Stop",
	key = "K",
	section = "role",
	order = 70,
	run = startStop,
	available = function()
		return isLaw() and player.Character ~= nil
	end,
	context = function()
		-- Only when a car is ahead of yours (cone check, 4 Hz); the K key and the Menu row always work
		return if isLaw() and inPatrolCar() and VehicleAhead.check() then 32 else nil
	end,
})

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.K then
		startStop()
	end
end)

-- Changing team drops any open UI (the server closes the stop when needed)
player:GetPropertyChangedSignal("Team"):Connect(function()
	if not isLaw() then
		panel.Visible = false
	end
end)
