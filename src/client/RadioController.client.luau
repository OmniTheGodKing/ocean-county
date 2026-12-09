--!strict
-- Radio for police / fire / EMS. R (or the Radio button) opens the panel: pick a channel,
-- tap a preset or type a message. The last few lines also show in a small feed on screen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Radio = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Radio"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local radioSend = remotes:WaitForChild("RadioSend") :: RemoteEvent
local radioMessage = remotes:WaitForChild("RadioMessage") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("Radio")

type Line = { channel: string, from: string, unit: string?, text: string, t: number }

local FEED_LINES = 4
local LOG_LINES = 30
local log: { Line } = {}

local function teamId(): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

local function hasRadio(): boolean
	return Radio.canUse(teamId(), "County")
end

local channel = "County"

-- Feed (bottom left above the button row, visible while you have a radio) ------------------------

local feed = Instance.new("Frame")
feed.AnchorPoint = Vector2.new(0, 1)
feed.Position = UDim2.new(0, 16, 1, -64)
feed.Size = UDim2.fromOffset(360, 0)
feed.AutomaticSize = Enum.AutomaticSize.Y
feed.BackgroundColor3 = UI.DARK
feed.BackgroundTransparency = 0.25
feed.Visible = false
feed.Parent = gui
UI.corner(feed)
local feedPad = Instance.new("UIPadding")
feedPad.PaddingTop = UDim.new(0, 6)
feedPad.PaddingBottom = UDim.new(0, 6)
feedPad.PaddingLeft = UDim.new(0, 10)
feedPad.PaddingRight = UDim.new(0, 10)
feedPad.Parent = feed
local feedLayout = Instance.new("UIListLayout")
feedLayout.SortOrder = Enum.SortOrder.LayoutOrder
feedLayout.Parent = feed

-- Bottom left is the thumbstick on a phone, so the feed moves to the top left (under the REC badge)
local function layoutFeed()
	if UI.isCompact() then
		feed.AnchorPoint = Vector2.new(0, 0)
		feed.Position = UDim2.new(0, 8, 0, 64)
		feed.Size = UDim2.fromOffset(280, 0)
	else
		feed.AnchorPoint = Vector2.new(0, 1)
		feed.Position = UDim2.new(0, 16, 1, -64)
		feed.Size = UDim2.fromOffset(360, 0)
	end
end
layoutFeed()
UI.onCompactChanged(layoutFeed)

local function lineText(line: Line): string
	local c = Radio.channelById[line.channel]
	local tag = if c then c.name else line.channel
	return `[{tag}] {line.from}: {line.text}`
end

local function lineColor(line: Line): Color3
	local c = Radio.channelById[line.channel]
	return if c then c.color else UI.TEXT
end

local function renderFeed()
	UI.clear(feed)
	local start = math.max(1, #log - FEED_LINES + 1)
	for i = start, #log do
		local l = UI.label(feed, lineText(log[i]), 13, lineColor(log[i]))
		l.LayoutOrder = i
	end
	feed.Visible = hasRadio() and #log > 0
end

-- Panel ----------------------------------------------------------------------------

local panel, list, heading = UI.panel(gui, "Radio", 420)
local logBox: Frame
local channelButtons: { [string]: TextButton } = {}
local messageBox: TextBox

local function renderLog()
	UI.clear(logBox)
	for i, line in log do
		if line.channel == channel then
			local l = UI.label(logBox, lineText(line), 13, lineColor(line))
			l.LayoutOrder = i
		end
	end
end

local function pickChannel(id: string)
	channel = id
	for cid, b in channelButtons do
		b.BackgroundColor3 = if cid == id then UI.ACCENT else UI.DARK
	end
	local c = Radio.channelById[id]
	heading.Text = `Radio: {if c then c.name else id}`
	renderLog()
end

local function buildPanel()
	UI.clear(list)
	channelButtons = {}
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 0)
	row.AutomaticSize = Enum.AutomaticSize.Y
	row.BackgroundTransparency = 1
	row.LayoutOrder = 1
	row.Parent = list
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(124, 36)
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.Parent = row
	for _, c in Radio.channels do
		if Radio.canUse(teamId(), c.id) then
			local b = Instance.new("TextButton")
			b.BackgroundColor3 = UI.DARK
			b.Text = c.name
			b.TextColor3 = UI.TEXT
			b.Font = Enum.Font.GothamMedium
			b.TextSize = 14
			b.Parent = row
			UI.corner(b, 6)
			b.Activated:Connect(function()
				pickChannel(c.id)
			end)
			channelButtons[c.id] = b
		end
	end

	logBox = Instance.new("Frame")
	logBox.Size = UDim2.new(1, 0, 0, 0)
	logBox.AutomaticSize = Enum.AutomaticSize.Y
	logBox.BackgroundTransparency = 1
	logBox.LayoutOrder = 2
	logBox.Parent = list
	local logLayout = Instance.new("UIListLayout")
	logLayout.SortOrder = Enum.SortOrder.LayoutOrder
	logLayout.Parent = logBox

	local presetRow = Instance.new("Frame")
	presetRow.Size = UDim2.new(1, 0, 0, 0)
	presetRow.AutomaticSize = Enum.AutomaticSize.Y
	presetRow.BackgroundTransparency = 1
	presetRow.LayoutOrder = 3
	presetRow.Parent = list
	local presetGrid = Instance.new("UIGridLayout")
	presetGrid.CellSize = UDim2.fromOffset(124, 36)
	presetGrid.CellPadding = UDim2.fromOffset(6, 6)
	presetGrid.Parent = presetRow
	for _, p in Radio.presets do
		local b = Instance.new("TextButton")
		b.BackgroundColor3 = UI.PANEL
		b.BorderSizePixel = 0
		b.Text = p.label
		b.TextColor3 = UI.TEXT
		b.Font = Enum.Font.Gotham
		b.TextSize = 14
		b.Parent = presetRow
		UI.corner(b, 6)
		local stroke = Instance.new("UIStroke")
		stroke.Color = UI.MUTED
		stroke.Transparency = 0.6
		stroke.Parent = b
		b.Activated:Connect(function()
			radioSend:FireServer(channel, "preset", p.id)
		end)
	end

	messageBox = UI.textbox(list, "Type a message, Enter to send")
	messageBox.LayoutOrder = 4
	messageBox.FocusLost:Connect(function(enter)
		if enter and #messageBox.Text > 0 then
			radioSend:FireServer(channel, "text", messageBox.Text)
			messageBox.Text = ""
		end
	end)

	local home = Radio.homeChannel(teamId())
	pickChannel(if channelButtons[channel] then channel else home)
end

local function toggle()
	if not hasRadio() then
		return
	end
	panel.Visible = not panel.Visible
	if panel.Visible then
		buildPanel()
	end
end

-- Incoming ---------------------------------------------------------------------------

radioMessage.OnClientEvent:Connect(function(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local p = payload :: any
	if typeof(p.channel) ~= "string" or typeof(p.text) ~= "string" or typeof(p.from) ~= "string" then
		return
	end
	table.insert(log, { channel = p.channel, from = p.from, unit = p.unit, text = p.text, t = p.t or 0 })
	while #log > LOG_LINES do
		table.remove(log, 1)
	end
	renderFeed()
	if panel.Visible and p.channel == channel then
		renderLog()
	end
end)

-- Button on the shared action bar (DispatchController makes it) and the R key ---------

local button: TextButton? = nil
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Radio (R)"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 10
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(toggle)
	button = b
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not player.Character then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		toggle()
	end
end)

-- Team changes: hide everything if you no longer have a radio, clear the old agency's log
player:GetPropertyChangedSignal("Team"):Connect(function()
	log = {}
	panel.Visible = false
	renderFeed()
end)

task.spawn(function()
	while true do
		local b = button
		if b then
			b.Visible = player.Character ~= nil and hasRadio()
		end
		task.wait(0.5)
	end
end)
