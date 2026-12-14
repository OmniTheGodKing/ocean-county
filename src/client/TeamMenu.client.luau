--!strict
-- The Jobs menu: every agency, unit and civilian job on the left, the selected one on the right with its
-- callsign and the Choose button. Shows on join, and again from the Jobs button or M.
-- The server decides everything (TeamService). Slot counts here are just for show.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local JobList = require(Shared:WaitForChild("JobList"))
local UI = require(script.Parent:WaitForChild("UI"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local chooseTeam = remotes:WaitForChild("ChooseTeam") :: RemoteFunction
local jobMenu = remotes:WaitForChild("JobMenu") :: RemoteFunction

local player = Players.LocalPlayer

type Lock = { met: boolean, list: { { text: string, met: boolean } } }

local ERROR = Color3.fromRGB(255, 120, 110)
local DONE = Color3.fromRGB(120, 220, 130)
local LOCKED = Color3.fromRGB(100, 106, 120)

local locks: { [string]: Lock } = {}
local selected: JobList.Entry = JobList.list[1]
local busy = false

-- Frame --------------------------------------------------------------------------------

local gui = UI.screen("TeamMenu", 30)
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = UI.DARK
backdrop.BackgroundTransparency = 0.25
backdrop.Active = true -- clicks don't reach the world behind it
backdrop.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = UI.PANEL
panel.Parent = backdrop
UI.corner(panel, 12)
local padding = Instance.new("UIPadding")
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(padding :: any)[side] = UDim.new(0, 16)
end
padding.Parent = panel

local title = UI.label(panel, "JOBS", 24, UI.TEXT)
title.Font = Enum.Font.GothamBold
title.Size = UDim2.new(1, -48, 0, 28)
local subtitle = UI.label(panel, "Choose a team to play as.", 15)
subtitle.Position = UDim2.fromOffset(0, 28)
subtitle.Size = UDim2.new(1, -48, 0, 20)

local closeButton = UI.button(panel, "X", function() end)
closeButton.Name = "Close"
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.fromScale(1, 0)
closeButton.Size = UDim2.fromOffset(36, 36)
closeButton.TextColor3 = UI.MUTED

local function column(name: string): ScrollingFrame
	local frame = Instance.new("ScrollingFrame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.CanvasSize = UDim2.new()
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ScrollBarThickness = 4
	frame.ScrollBarImageTransparency = 0.4
	frame.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, 8) -- room for the scroll bar
	pad.PaddingLeft = UDim.new(0, 2) -- and for the outline on the selected row
	pad.Parent = frame
	return frame
end

local left = column("List")
local right = column("Selected")

local HEADER = 60

-- Side by side normally, list on top of details when the window is tall and narrow
local function layoutPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = workspace.CurrentCamera.ViewportSize
	end
	local narrow = space.X < 560
	panel.Size = UDim2.fromOffset(math.min(800, space.X - 16), math.min(if narrow then 720 else 560, space.Y - 16))
	if narrow then
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(1, 0, 0.5, -HEADER / 2 - 6)
		right.Position = UDim2.new(0, 0, 0.5, HEADER / 2 + 6)
		right.Size = UDim2.new(1, 0, 0.5, -HEADER / 2 - 6)
	else
		left.Position = UDim2.fromOffset(0, HEADER)
		left.Size = UDim2.new(0.5, -8, 1, -HEADER)
		right.Position = UDim2.new(0.5, 8, 0, HEADER)
		right.Size = UDim2.new(0.5, -8, 1, -HEADER)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
layoutPanel()

-- Selected job ---------------------------------------------------------------------------

local nameLabel = UI.label(right, "", 20, UI.TEXT)
nameLabel.Font = Enum.Font.GothamBold
local slotsLabel = UI.label(right, "", 15)
local descriptionLabel = UI.label(right, "", 15, UI.TEXT)
local requirementsLabel = UI.label(right, "", 15)
requirementsLabel.RichText = true
local callsignLabel = UI.label(right, "Callsign (4 digits, yours alone on this server)", 14)
local callsignBox = UI.textbox(right, "1234")
callsignBox.Name = "Callsign"
callsignBox.TextSize = 20
callsignBox.Font = Enum.Font.GothamBold
local statusLabel = UI.label(right, "", 14, ERROR)
statusLabel.Name = "Status"
statusLabel.Visible = false
statusLabel:GetPropertyChangedSignal("Text"):Connect(function()
	statusLabel.Visible = statusLabel.Text ~= "" -- no gap above the button while there is nothing to say
end)
local chooseButton = UI.button(right, "Choose This Job", function() end, UI.GOOD)
chooseButton.Name = "Choose"
chooseButton.Size = UDim2.new(1, 0, 0, 44)
chooseButton.Font = Enum.Font.GothamBold

-- Digits only, four at most
callsignBox:GetPropertyChangedSignal("Text"):Connect(function()
	local clean = string.sub((string.gsub(callsignBox.Text, "%D", "")), 1, 4)
	if clean ~= callsignBox.Text then
		callsignBox.Text = clean
	end
end)

-- List -----------------------------------------------------------------------------------

type Row = { button: TextButton, info: TextLabel, name: TextLabel, stroke: UIStroke }
local rows: { [string]: Row } = {}
local selectEntry: (JobList.Entry) -> ()

local function heading(text: string)
	local l = UI.label(left, text, 14)
	l.Font = Enum.Font.GothamBold
end

local function addRow(entry: JobList.Entry)
	local button = UI.button(left, "", function()
		selectEntry(entry)
	end)
	button.Name = entry.id
	button.Size = UDim2.new(1, 0, 0, 52)

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = UI.ACCENT
	stroke.Thickness = 2
	stroke.Enabled = false
	stroke.Parent = button

	local stripe = Instance.new("Frame")
	stripe.Position = UDim2.fromOffset(6, 8)
	stripe.Size = UDim2.new(0, 5, 1, -16)
	stripe.BackgroundColor3 = entry.color
	stripe.BorderSizePixel = 0
	stripe.Parent = button
	UI.corner(stripe, 3)

	local name = UI.label(button, entry.name, 15, UI.TEXT)
	name.AutomaticSize = Enum.AutomaticSize.None
	name.Position = UDim2.fromOffset(20, 6)
	name.Size = UDim2.new(1, -28, 0, 20)
	name.Font = Enum.Font.GothamMedium
	name.TextWrapped = false
	name.TextTruncate = Enum.TextTruncate.AtEnd
	local info = UI.label(button, "", 14)
	info.AutomaticSize = Enum.AutomaticSize.None
	info.Position = UDim2.fromOffset(20, 26)
	info.Size = UDim2.new(1, -28, 0, 18)
	info.TextWrapped = false

	rows[entry.id] = { button = button, info = info, name = name, stroke = stroke }
end

heading("EMERGENCY SERVICES")
for _, entry in JobList.list do
	if entry.emergency then
		addRow(entry)
	end
end
heading("CIVILIAN")
for _, entry in JobList.list do
	if not entry.emergency then
		addRow(entry)
	end
end

-- Drawing ----------------------------------------------------------------------------------

local function slotText(entry: JobList.Entry, counts: { [string]: number }): string
	local n = counts[entry.id] or 0
	if entry.slots then
		return `{n}/{entry.slots} players`
	end
	return if n == 1 then "1 player" else `{n} players`
end

-- Locked until the server says otherwise
local function isLocked(entry: JobList.Entry): boolean
	local lock = locks[entry.id]
	return entry.requires ~= nil and (lock == nil or not lock.met)
end

local function draw()
	local counts = JobList.counts()
	local current = JobList.entryOf(player)
	for _, entry in JobList.list do
		local row = rows[entry.id]
		local locked = isLocked(entry)
		row.info.Text = if locked then `{slotText(entry, counts)} · Requirements not met` else slotText(entry, counts)
		row.name.TextColor3 = if locked then LOCKED else UI.TEXT
		row.info.TextColor3 = if locked then LOCKED else UI.MUTED
		row.stroke.Enabled = entry == selected
	end

	nameLabel.Text = selected.name
	slotsLabel.Text = slotText(selected, counts)
	descriptionLabel.Text = selected.description
	callsignLabel.Visible = selected.emergency
	callsignBox.Visible = selected.emergency

	local lock = locks[selected.id]
	requirementsLabel.Visible = lock ~= nil
	if lock then
		local lines = {}
		for _, item in lock.list do
			local color = if item.met then DONE else ERROR
			table.insert(lines, `<font color="#{color:ToHex()}">{if item.met then "Done" else "Needed"}: {item.text}</font>`)
		end
		requirementsLabel.Text = table.concat(lines, "\n")
	end

	local playing = current == selected and player.Character ~= nil
	local text = "Choose This Job"
	local open = true
	if isLocked(selected) then
		text, open = "Requirements not met", false
	elseif playing and selected.emergency then
		text = "Change Callsign"
		open = player:GetAttribute("Callsign") ~= callsignBox.Text
		if not open then
			text = "Your current job"
		end
	elseif playing then
		text, open = "Your current job", false
	elseif current ~= selected and selected.slots and (counts[selected.id] or 0) >= selected.slots then
		text, open = "Full", false
	end
	chooseButton.Text = if busy then "Joining..." else text
	chooseButton.Active = open
	chooseButton.AutoButtonColor = open
	chooseButton.BackgroundColor3 = if open then UI.GOOD else UI.DARK
	chooseButton.TextColor3 = if open then UI.TEXT else UI.MUTED
	-- Close only makes sense once you have a character to go back to
	closeButton.Visible = player.Character ~= nil
end

selectEntry = function(entry: JobList.Entry)
	selected = entry
	statusLabel.Text = ""
	right.CanvasPosition = Vector2.zero
	draw()
end

callsignBox:GetPropertyChangedSignal("Text"):Connect(draw)

-- Asks the server for a free callsign and which requirements are met
local function refresh(newCallsign: boolean)
	local ok, info = pcall(function()
		return jobMenu:InvokeServer()
	end)
	if ok and typeof(info) == "table" then
		locks = info.locks
		if newCallsign and not callsignBox:IsFocused() then
			callsignBox.Text = info.callsign
		end
		draw()
	end
end

-- Open and close -----------------------------------------------------------------------------

local openButton = UI.button(gui, "Jobs (M)", function() end, UI.PANEL)
openButton.Name = "OpenJobs"
openButton.AnchorPoint = Vector2.new(0, 1)
openButton.Position = UDim2.new(0, 16, 1, -16)
openButton.Size = UDim2.fromOffset(160, 36)
openButton.TextSize = 14
UI.dockInBar(openButton, 40) -- phones: joins the Menu grid instead of sitting under the thumbstick

local function setOpen(open: boolean)
	local was = backdrop.Visible
	backdrop.Visible = open
	openButton.Visible = not open
	if open and not was then
		selectEntry(JobList.entryOf(player) or selected)
		task.spawn(refresh, true)
	end
end

chooseButton.Activated:Connect(function()
	if busy or not chooseButton.Active then
		return
	end
	busy = true
	statusLabel.Text = ""
	draw()
	local ok, joined, message = pcall(function()
		return chooseTeam:InvokeServer(selected.id, if selected.emergency then callsignBox.Text else nil)
	end)
	busy = false
	if ok and joined then
		setOpen(false)
		return
	end
	draw()
	statusLabel.Text = if ok then (message or "Couldn't join that job.") else "Couldn't reach the server. Try again."
end)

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
	if not backdrop.Visible then
		setOpen(true)
	elseif player.Character then
		setOpen(false)
	end
end)

-- Spawning in always closes it, including when the server picks your team (admin :team, respawns)
player.CharacterAdded:Connect(function()
	setOpen(false)
end)

-- Slot counts stay live while it's open. Locks are re-checked now and then, since the first ask can
-- land before the save has loaded.
task.spawn(function()
	local ticks = 0
	while true do
		task.wait(0.5)
		if backdrop.Visible then
			draw()
			ticks += 1
			if ticks % 10 == 0 then
				refresh(false)
			end
		end
	end
end)

backdrop.Visible = false
setOpen(player.Character == nil)
