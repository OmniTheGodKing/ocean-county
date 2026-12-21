--!strict
-- Radio panel (\ or the Menu) and mic state chip (N). Channels, mic, deafen and the rest are
-- decided by the server (RadioService); this file only asks and shows what the server says.
-- Voice routing itself is on the server (VoiceService). Speech bubbles are in VoiceIndicator.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Radio = require(Shared:WaitForChild("Radio"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local Icons = require(script.Parent:WaitForChild("Icons"))
local UI = require(script.Parent:WaitForChild("UI"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local radioSend = remotes:WaitForChild("RadioSend") :: RemoteEvent
local radioMessage = remotes:WaitForChild("RadioMessage") :: RemoteEvent
local voiceMode = remotes:WaitForChild("VoiceMode") :: RemoteEvent
local dispatchAction = remotes:WaitForChild("DispatchAction") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("Radio")

type Line = {
	channel: string,
	system: boolean,
	from: string,
	callsign: string?,
	text: string,
	p1: boolean,
}

type State = {
	channel: string?,
	mic: boolean,
	deaf: boolean,
	vcRadio: boolean,
	voice: boolean,
	locked: boolean,
	radio: boolean,
}

local LOG_KEEP = 40
local PANEL_LINES = 12
local FEED_LINES = 3
local PANIC_HOLD = 1
local WAYPOINT_SECONDS = 60
local P1_COLOR = Color3.fromRGB(255, 110, 100)
local SYSTEM_COLOR = Color3.fromRGB(240, 205, 120)

local log: { Line } = {}
local state: State = { channel = nil, mic = false, deaf = false, vcRadio = true, voice = false, locked = false, radio = false }

local function teamId(): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

local function isLaw(): boolean
	local id = teamId()
	local config = if id then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

local function canPanic(): boolean
	local id = teamId()
	return isLaw() or id == "OCFD" or id == "OCEMS"
end

local function lineText(line: Line): string
	if line.system then
		return `[DISPATCH] {line.text}`
	end
	return `[{line.callsign or "----"}] ({line.from}): {line.text}`
end

local function lineColor(line: Line): Color3
	if line.p1 then
		return P1_COLOR
	elseif line.system then
		return SYSTEM_COLOR
	end
	local c = Radio.channelById[line.channel]
	return if c then c.color else UI.TEXT
end

-- Does this line belong in what you are looking at? P1 lines show everywhere.
local function visibleNow(line: Line): boolean
	return line.p1 or (state.channel ~= nil and line.channel == state.channel)
end

local function channelLabel(): string
	local c = if state.channel then Radio.channelById[state.channel] else nil
	return if c then c.name else "No Channel"
end

-- Radio feed (left, above the map; see layoutStack) and the mic badge ---

local stack = Instance.new("Frame")
stack.Name = "MicStack"
stack.BackgroundTransparency = 1

stack.Size = UDim2.fromOffset(300, 0)
stack.AutomaticSize = Enum.AutomaticSize.Y
stack.Visible = false
stack.Parent = UI.slot("radio")
local stackLayout = Instance.new("UIListLayout")
stackLayout.SortOrder = Enum.SortOrder.LayoutOrder
stackLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
stackLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
stackLayout.Padding = UDim.new(0, 4)
stackLayout.Parent = stack

local feed = Instance.new("Frame")
feed.Name = "Feed"
feed.LayoutOrder = 1
feed.Size = UDim2.new(1, 0, 0, 0)
feed.AutomaticSize = Enum.AutomaticSize.Y
feed.Visible = false
feed.Parent = stack
UI.glass(feed, UI.RADIUS.control, 0.3)
local feedPad = Instance.new("UIPadding")
feedPad.PaddingTop = UDim.new(0, 5)
feedPad.PaddingBottom = UDim.new(0, 5)
feedPad.PaddingLeft = UDim.new(0, 8)
feedPad.PaddingRight = UDim.new(0, 8)
feedPad.Parent = feed
local feedLayout = Instance.new("UIListLayout")
feedLayout.SortOrder = Enum.SortOrder.LayoutOrder
feedLayout.Parent = feed

-- The mic is a small badge on the map ring (HUD "chips" slot): a mic icon, slashed when it's off, and the channel
-- beside it on desktop. On a phone it is a 44 px icon button.
local chip = Instance.new("TextButton")
chip.Name = "MicChip"
chip.LayoutOrder = 3
chip.AutomaticSize = Enum.AutomaticSize.X
chip.Size = UDim2.fromOffset(0, 24)
chip.Text = ""
chip.AutoButtonColor = false
chip.Parent = UI.slot("chips")
local chipStroke = UI.glass(chip, UI.RADIUS.pill, 0.1)
local chipPad = Instance.new("UIPadding")
chipPad.PaddingLeft = UDim.new(0, 8)
chipPad.PaddingRight = UDim.new(0, 10)
chipPad.Parent = chip
local chipLayout = Instance.new("UIListLayout")
chipLayout.FillDirection = Enum.FillDirection.Horizontal
chipLayout.VerticalAlignment = Enum.VerticalAlignment.Center
chipLayout.Padding = UDim.new(0, 6)
chipLayout.SortOrder = Enum.SortOrder.LayoutOrder
chipLayout.Parent = chip
local micIcon = Icons.make("mic", chip, 16, UI.MUTED)
micIcon.holder.LayoutOrder = 1
local chipLabel = Instance.new("TextLabel")
chipLabel.LayoutOrder = 2
chipLabel.AutomaticSize = Enum.AutomaticSize.X
chipLabel.Size = UDim2.fromOffset(0, 20)
chipLabel.BackgroundTransparency = 1
chipLabel.Text = "MIC OFF"
chipLabel.TextColor3 = UI.TEXT
chipLabel.Font = UI.FONT_BOLD
chipLabel.TextSize = UI.SIZE.body
chipLabel.Parent = chip

-- The feed sits in the HUD's "radio" slot (left, above the map; phone: under it). The mic badge stays on the ring.
local function layoutStack()
	local compact = UI.isCompact()
	chip.AutomaticSize = if compact then Enum.AutomaticSize.None else Enum.AutomaticSize.X
	chip.Size = if compact then UDim2.fromOffset(UI.TOUCH_MIN, UI.TOUCH_MIN) else UDim2.fromOffset(0, 24)
	chipLabel.Visible = not compact
	micIcon.holder.Size = if compact then UDim2.fromOffset(24, 24) else UDim2.fromOffset(16, 16)
	chipLayout.HorizontalAlignment = if compact then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left
	chipPad.PaddingLeft = UDim.new(0, if compact then 0 else 8)
	chipPad.PaddingRight = UDim.new(0, if compact then 0 else 10)
	feed.Parent = stack
	stack.Parent = UI.slot("radio")
end
layoutStack()
UI.onCompactChanged(layoutStack)

-- Panel -------------------------------------------------------------------------------------

local panel, list, heading = UI.panel(gui, "Radio", 440)
heading.Text = "Radio"

local tabRow = Instance.new("Frame")
tabRow.LayoutOrder = 1
tabRow.Size = UDim2.new(1, 0, 0, 0)
tabRow.AutomaticSize = Enum.AutomaticSize.Y
tabRow.BackgroundTransparency = 1
tabRow.Parent = list
local tabGrid = Instance.new("UIGridLayout")
tabGrid.CellSize = UDim2.new(0.25, -5, 0, if UI.isCompact() then 42 else 36)
tabGrid.CellPadding = UDim2.fromOffset(6, 6)
tabGrid.SortOrder = Enum.SortOrder.LayoutOrder
tabGrid.Parent = tabRow

local tabButtons: { [string]: TextButton } = {}
for i, c in Radio.channels do
	local b = Instance.new("TextButton")
	b.LayoutOrder = i
	b.BackgroundColor3 = UI.DARK
	b.Text = c.name
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.TextScaled = false
	b.Parent = tabRow
	UI.corner(b, 6)
	b.Activated:Connect(function()
		voiceMode:FireServer("channel", c.id)
	end)
	tabButtons[c.id] = b
end

local promptLabel = UI.label(list, Radio.NO_CHANNEL_PROMPT, 15, UI.MUTED)
promptLabel.LayoutOrder = 2

local logBox = Instance.new("Frame")
logBox.LayoutOrder = 3
logBox.Size = UDim2.new(1, 0, 0, 0)
logBox.AutomaticSize = Enum.AutomaticSize.Y
logBox.BackgroundTransparency = 1
logBox.Parent = list
local logLayout = Instance.new("UIListLayout")
logLayout.SortOrder = Enum.SortOrder.LayoutOrder
logLayout.Parent = logBox

local presetRow = Instance.new("Frame")
presetRow.LayoutOrder = 4
presetRow.Size = UDim2.new(1, 0, 0, 0)
presetRow.AutomaticSize = Enum.AutomaticSize.Y
presetRow.BackgroundTransparency = 1
presetRow.Parent = list
local presetGrid = Instance.new("UIGridLayout")
presetGrid.CellSize = UDim2.new(0.333, -5, 0, if UI.isCompact() then 42 else 34)
presetGrid.CellPadding = UDim2.fromOffset(6, 6)
presetGrid.SortOrder = Enum.SortOrder.LayoutOrder
presetGrid.Parent = presetRow
for i, p in Radio.presets do
	local b = Instance.new("TextButton")
	b.LayoutOrder = i
	b.BackgroundColor3 = UI.DARK
	b.Text = p.label
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.Gotham
	b.TextSize = 14
	b.TextWrapped = true
	b.Parent = presetRow
	UI.corner(b, 6)
	b.Activated:Connect(function()
		if state.channel then
			radioSend:FireServer(state.channel, "preset", p.id)
		else
			Toast.show(Radio.NO_CHANNEL_PROMPT)
		end
	end)
end

local messageBox = UI.textbox(list, "Type a message, Enter to send")
messageBox.LayoutOrder = 5
messageBox.FocusLost:Connect(function(enter)
	if enter and #messageBox.Text > 0 then
		if state.channel then
			radioSend:FireServer(state.channel, "text", messageBox.Text)
		else
			Toast.show(Radio.NO_CHANNEL_PROMPT)
		end
		messageBox.Text = ""
	end
end)

-- Controls: Mic [N], Send Location, VC Radio, Deafen, Panic (hold)
local controls = Instance.new("Frame")
controls.LayoutOrder = 6
controls.Size = UDim2.new(1, 0, 0, 0)
controls.AutomaticSize = Enum.AutomaticSize.Y
controls.BackgroundTransparency = 1
controls.Parent = list
local controlGrid = Instance.new("UIGridLayout")
controlGrid.CellSize = UDim2.new(0.5, -3, 0, if UI.isCompact() then 44 else 36)
controlGrid.CellPadding = UDim2.fromOffset(6, 6)
controlGrid.SortOrder = Enum.SortOrder.LayoutOrder
controlGrid.Parent = controls

local function controlButton(order: number, text: string): TextButton
	local b = Instance.new("TextButton")
	b.LayoutOrder = order
	b.BackgroundColor3 = UI.DARK
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.TextWrapped = true
	b.Parent = controls
	UI.corner(b, 6)
	return b
end

local micButton = controlButton(1, "Mic Off [N]")
local locationButton = controlButton(2, "Send Location")
local vcButton = controlButton(3, "VC Radio: On")
local deafButton = controlButton(4, "Deafen: Off")
local panicButton = controlButton(5, "Panic (hold 1s)")
panicButton.BackgroundColor3 = Color3.fromRGB(120, 30, 30)
panicButton.ClipsDescendants = true
local panicFill = Instance.new("Frame")
panicFill.Size = UDim2.fromScale(0, 1)
panicFill.BackgroundColor3 = Color3.fromRGB(220, 60, 50)
panicFill.BackgroundTransparency = 0.3
panicFill.BorderSizePixel = 0
panicFill.ZIndex = 1
panicFill.Parent = panicButton
panicButton.ZIndex = 2
local panicText = Instance.new("TextLabel")
panicText.BackgroundTransparency = 1
panicText.Size = UDim2.fromScale(1, 1)
panicText.Text = panicButton.Text
panicText.TextColor3 = UI.TEXT
panicText.Font = Enum.Font.GothamMedium
panicText.TextSize = 14
panicText.ZIndex = 3
panicText.Parent = panicButton
panicButton.Text = ""

local voiceLabel = UI.label(list, "", 14, UI.MUTED)
voiceLabel.LayoutOrder = 7

local tipsLabel = UI.label(
	list,
	"Tip: press N to quickly toggle your microphone. Radio on, only your channel hears you. Radio off, only people near you do.\nCommunicate with other emergency services to help keep the city and county safe and running smoothly!",
	14,
	UI.MUTED
)
tipsLabel.LayoutOrder = 8
local warnLabel = UI.label(
	list,
	"Misusing the radio (spam, harassment, scams, advertising) results in moderation action.",
	14,
	P1_COLOR
)
warnLabel.LayoutOrder = 9

-- Drawing ------------------------------------------------------------------------------------

local function renderFeed()
	UI.clear(feed)
	local shown: { Line } = {}
	for _, line in log do
		if visibleNow(line) then
			table.insert(shown, line)
		end
	end
	local start = math.max(1, #shown - FEED_LINES + 1)
	for i = start, #shown do
		local l = UI.label(feed, lineText(shown[i]), 14, lineColor(shown[i]))
		l.LayoutOrder = i
	end
	feed.Visible = state.radio and #shown > 0
end

local function renderLog()
	UI.clear(logBox)
	local shown: { Line } = {}
	for _, line in log do
		if visibleNow(line) then
			table.insert(shown, line)
		end
	end
	local start = math.max(1, #shown - PANEL_LINES + 1)
	for i = start, #shown do
		local l = UI.label(logBox, lineText(shown[i]), 14, lineColor(shown[i]))
		l.LayoutOrder = i
	end
end

local function styleToggle(b: TextButton, on: boolean)
	b.BackgroundColor3 = if on then UI.GOOD else UI.DARK
end

local function draw()
	local id = teamId()
	local job = player:GetAttribute("Job")
	local jobId = if typeof(job) == "string" then job else nil

	-- Chip
	stack.Visible = state.radio and player.Character ~= nil
	chip.Visible = stack.Visible
	local micLive = state.mic and state.channel ~= nil
	local chipText: string
	local chipColor = UI.MUTED
	if micLive then
		chipText = if state.voice then `RADIO: {channelLabel()}` else `TEXT ONLY: {channelLabel()}`
		chipColor = if state.voice then UI.LIVE else UI.MUTED
	elseif state.locked then
		chipText = "MIC OFF (locked)"
	elseif state.voice then
		chipText = "MIC OFF"
	else
		chipText = "MIC OFF (text only)"
	end
	chipLabel.Text = chipText
	chipLabel.TextColor3 = if micLive and state.voice then UI.LIVE else UI.TEXT
	chipStroke.Color = chipColor
	chipStroke.Transparency = if micLive and state.voice then 0.1 else UI.HAIR_T
	micIcon.setColor(chipColor)
	micIcon.setSlash(not micLive)

	-- Tabs
	for cid, b in tabButtons do
		local allowed = Radio.canUse(id, cid, jobId)
		b.Visible = allowed
		local c = Radio.channelById[cid]
		b.BackgroundColor3 = if state.channel == cid then c.color else UI.DARK
		b.TextColor3 = if state.channel == cid then UI.DARK else UI.TEXT
	end
	heading.Text = `Radio: {channelLabel()}`
	promptLabel.Visible = state.channel == nil

	-- Controls
	local micOn = state.mic and state.channel ~= nil
	if not state.voice then
		micButton.Text = "Mic: voice unavailable (text only)"
	else
		micButton.Text = if micOn then "Mic On [N]" else "Mic Off [N]"
	end
	styleToggle(micButton, micOn and state.voice)
	vcButton.Text = if state.vcRadio then "VC Radio: On" else "VC Radio: Off"
	styleToggle(vcButton, state.vcRadio)
	deafButton.Text = if state.deaf then "Deafen: On" else "Deafen: Off"
	deafButton.BackgroundColor3 = if state.deaf then UI.BAD else UI.DARK
	panicButton.Visible = canPanic()

	if not state.voice then
		voiceLabel.Text = "Voice isn't available for you (age or ID check, or voice chat is off). The radio still works as text."
	elseif state.locked then
		voiceLabel.Text = "You can't transmit right now. Your voice only reaches people near you."
	elseif not state.vcRadio then
		voiceLabel.Text = "VC Radio is off: radio voice is muted for you, text still shows."
	else
		voiceLabel.Text = ""
	end
	voiceLabel.Visible = voiceLabel.Text ~= ""

	renderLog()
	renderFeed()
end

-- Deafen also quiets the people next to you: put the camera's listener in a group no voice emitter is in
local function applyDeafen()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	for _, child in camera:GetChildren() do
		if child:IsA("AudioListener") then
			pcall(function()
				child.AudioInteractionGroup = if state.deaf then "Deafened" else ""
			end)
		end
	end
end

-- Waypoints from Send Location -----------------------------------------------------------------

local waypointFolder = Instance.new("Folder")
waypointFolder.Name = "RadioWaypoints"
waypointFolder.Parent = workspace

local function addWaypoint(position: Vector3, label: string)
	local children = waypointFolder:GetChildren()
	if #children >= 4 then
		children[1]:Destroy()
	end
	local part = Instance.new("Part")
	part.Name = "Waypoint"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.Position = position + Vector3.new(0, 6, 0)
	part.Parent = waypointFolder
	local board = Instance.new("BillboardGui")
	board.AlwaysOnTop = true
	board.Size = UDim2.fromOffset(150, 34)
	board.MaxDistance = 3000
	board.Parent = part
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = UI.DARK
	text.BackgroundTransparency = 0.2
	text.TextColor3 = UI.TEXT
	text.Font = Enum.Font.GothamBold
	text.TextSize = 14
	text.TextTruncate = Enum.TextTruncate.AtEnd
	text.Text = label
	text.Parent = board
	UI.corner(text, 6)
	task.delay(WAYPOINT_SECONDS, function()
		part:Destroy()
	end)
end

-- Incoming ----------------------------------------------------------------------------------

radioMessage.OnClientEvent:Connect(function(payload: unknown)
	if typeof(payload) ~= "table" then
		return
	end
	local p = payload :: any
	if typeof(p.channel) ~= "string" or typeof(p.text) ~= "string" or typeof(p.from) ~= "string" then
		return
	end
	table.insert(log, {
		channel = p.channel,
		system = p.system == true,
		from = p.from,
		callsign = if typeof(p.callsign) == "string" then p.callsign else nil,
		text = p.text,
		p1 = p.p1 == true,
	})
	while #log > LOG_KEEP do
		table.remove(log, 1)
	end
	if typeof(p.waypoint) == "Vector3" then
		addWaypoint(p.waypoint, `{if typeof(p.callsign) == "string" then p.callsign else p.from}: location`)
	end
	draw()
end)

voiceMode.OnClientEvent:Connect(function(action: unknown, data: unknown)
	if action ~= "state" or typeof(data) ~= "table" then
		return
	end
	local d = data :: any
	state = {
		channel = if typeof(d.channel) == "string" then d.channel else nil,
		mic = d.mic == true,
		deaf = d.deaf == true,
		vcRadio = d.vcRadio ~= false,
		voice = d.voice == true,
		locked = d.locked == true,
		radio = d.radio == true,
	}
	if not state.radio then
		panel.Visible = false
	end
	applyDeafen()
	draw()
end)

-- Button handlers -----------------------------------------------------------------------------

local function toggleMic()
	if not state.radio then
		return
	end
	voiceMode:FireServer("mic", not state.mic)
end

micButton.Activated:Connect(toggleMic)
chip.Activated:Connect(toggleMic)
locationButton.Activated:Connect(function()
	if state.channel then
		voiceMode:FireServer("location")
	else
		Toast.show(Radio.NO_CHANNEL_PROMPT)
	end
end)
vcButton.Activated:Connect(function()
	voiceMode:FireServer("vcradio", not state.vcRadio)
end)
deafButton.Activated:Connect(function()
	voiceMode:FireServer("deaf", not state.deaf)
end)

-- Panic: hold for a second (mouse or touch). Everyone's opens a police call; fire and EMS also tell
-- their own people on the radio, since they can't see police calls.
local holdId = 0
local function cancelHold()
	holdId += 1
	panicFill.Size = UDim2.fromScale(0, 1)
	panicText.Text = "Panic (hold 1s)"
end

local function startHold()
	holdId += 1
	local mine = holdId
	task.spawn(function()
		local started = os.clock()
		while holdId == mine do
			local progress = (os.clock() - started) / PANIC_HOLD
			if progress >= 1 then
				holdId += 1
				panicFill.Size = UDim2.fromScale(0, 1)
				panicText.Text = "Panic sent"
				dispatchAction:FireServer("panic")
				if not isLaw() then
					voiceMode:FireServer("panic")
				end
				Toast.show("Panic button pressed. Units notified.")
				task.delay(1.5, function()
					if holdId == mine + 1 then
						panicText.Text = "Panic (hold 1s)"
					end
				end)
				return
			end
			panicFill.Size = UDim2.fromScale(progress, 1)
			task.wait()
		end
	end)
end

panicButton.InputBegan:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		startHold()
	end
end)
panicButton.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		cancelHold()
	end
end)
panicButton.MouseLeave:Connect(cancelHold)

-- Open / close ---------------------------------------------------------------------------------

local function toggle()
	if not state.radio then
		return
	end
	panel.Visible = not panel.Visible
	if panel.Visible then
		voiceMode:FireServer("sync")
		draw()
	else
		cancelHold()
	end
end

-- Menu: Role section. The panel key is \ (R is reload / rotate for a gun or placeable in hand).
Actions.register({
	id = "radio",
	label = "Radio",
	key = "\\",
	section = "role",
	order = 30,
	run = toggle,
	available = function()
		return player.Character ~= nil and state.radio
	end,
	active = function()
		return panel.Visible
	end,
})
Actions.register({
	id = "mic",
	icon = "mic",
	label = function()
		return if state.mic then "Mic: on" else "Mic: off"
	end,
	key = "N",
	section = "role",
	order = 31,
	run = function()
		toggleMic()
	end,
	available = function()
		return player.Character ~= nil and state.radio
	end,
	active = function()
		return state.mic
	end,
})

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not player.Character or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.BackSlash then
		toggle()
	elseif input.KeyCode == Enum.KeyCode.N then
		toggleMic()
	end
end)

-- Team changes: the server resets your channel; clear the old agency's log
player:GetPropertyChangedSignal("Team"):Connect(function()
	log = {}
	panel.Visible = false
	draw()
end)

-- Respawn: the server keeps the state, ask for it again
player.CharacterAdded:Connect(function()
	voiceMode:FireServer("sync")
	task.defer(applyDeafen)
	draw()
end)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	task.defer(applyDeafen)
end)

task.spawn(function()
	while true do
		stack.Visible = state.radio and player.Character ~= nil
		chip.Visible = stack.Visible
		applyDeafen()
		task.wait(1)
	end
end)

voiceMode:FireServer("sync")
draw()
