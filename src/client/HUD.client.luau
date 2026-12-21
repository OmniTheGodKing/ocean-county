--!strict
-- The gameplay HUD (docs/UI_SPEC.md, "Visual pass v2"): the slim status strip under the map (callsign and unit status,
-- cash) with the wanted, REC and mic badges on the map's ring, the context stack of the actions that apply right now,
-- the Menu key, the objective card, the Job Center menu, the job waypoint, and hiding work prompts that aren't for your
-- job. Everything that can be done is registered with Actions; this only draws it. The map itself is Minimap.client, the
-- driving dash is VehicleDash.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Jobs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Jobs"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local HudHub = require(script.Parent:WaitForChild("HudHub"))
local Icons = require(script.Parent:WaitForChild("Icons"))
local Money = require(script.Parent:WaitForChild("Money"))
local Objective = require(script.Parent:WaitForChild("Objective"))
local OnboardingState = require(script.Parent:WaitForChild("OnboardingState"))
local PrivateState = require(script.Parent:WaitForChild("PrivateState"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local jobAction = remotes:WaitForChild("JobAction") :: RemoteEvent
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("HUD", 5)
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local MAX_CONTEXT = 3

local UNIT_STATUS_TEXT: { [string]: string } = {
	available = "Available",
	enroute = "En route",
	onscene = "On scene",
	transporting = "Transporting",
	assigned = "Assigned",
}
local UNIT_STATUS_COLOR: { [string]: Color3 } = {
	available = UI.LIVE,
	enroute = UI.AMBER,
	onscene = UI.AMBER,
	transporting = UI.AMBER,
	assigned = UI.AMBER,
}

local function hex(c: Color3): string
	return string.format("#%02x%02x%02x", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

-- Status strip: under the map, one slim glass bar ------------------------------------------------------

local cluster = UI.slot("cluster")

local strip = Instance.new("Frame")
strip.Name = "StatusStrip"
strip.ZIndex = 5
strip.Parent = cluster
UI.glass(strip, UI.RADIUS.pill, 0.08)

local statusDot = Instance.new("Frame")
statusDot.Name = "StatusDot"
statusDot.AnchorPoint = Vector2.new(0, 0.5)
statusDot.Position = UDim2.new(0, 12, 0.5, 0)
statusDot.Size = UDim2.fromOffset(8, 8)
statusDot.BackgroundColor3 = UI.MUTED
statusDot.BorderSizePixel = 0
statusDot.ZIndex = 6 -- HUDSlots uses Global ZIndex: children must sit above the strip
statusDot.Parent = strip
UI.corner(statusDot, 4)

local roleLabel = Instance.new("TextLabel")
roleLabel.Name = "Role"
roleLabel.AnchorPoint = Vector2.new(0, 0.5)
roleLabel.Position = UDim2.new(0, 28, 0.5, 0)
roleLabel.BackgroundTransparency = 1
roleLabel.RichText = true
roleLabel.Text = ""
roleLabel.TextColor3 = UI.TEXT
roleLabel.Font = UI.FONT_BOLD
roleLabel.TextSize = UI.SIZE.body
roleLabel.TextXAlignment = Enum.TextXAlignment.Left
roleLabel.TextTruncate = Enum.TextTruncate.AtEnd
roleLabel.ZIndex = 6 -- HUDSlots uses Global ZIndex: children must sit above the strip
roleLabel.Parent = strip

local cashLabel = Instance.new("TextLabel")
cashLabel.Name = "Cash"
cashLabel.AnchorPoint = Vector2.new(1, 0.5)
cashLabel.Position = UDim2.new(1, -12, 0.5, 0)
cashLabel.BackgroundTransparency = 1
cashLabel.Text = ""
cashLabel.TextColor3 = Color3.fromRGB(246, 214, 150)
cashLabel.Font = UI.FONT_BOLD
cashLabel.TextSize = UI.SIZE.body
cashLabel.TextXAlignment = Enum.TextXAlignment.Right
cashLabel.ZIndex = 6 -- HUDSlots uses Global ZIndex: children must sit above the strip
cashLabel.Parent = strip

-- Badges on the map ring: wanted (yourself), body cam REC, and the radio mic (RadioController parents its chip here).
local chips = UI.slot("chips")
chips.ZIndex = 10
chips.Parent = cluster

local function badge(order: number, name: string): TextLabel
	local b = Instance.new("TextLabel")
	b.Name = name
	b.LayoutOrder = order
	b.AutomaticSize = Enum.AutomaticSize.X
	b.Size = UDim2.fromOffset(0, 24)
	b.RichText = true
	b.Text = ""
	b.TextColor3 = UI.TEXT
	b.Font = UI.FONT_BOLD
	b.TextSize = UI.SIZE.body
	b.Visible = false
	b.Parent = chips
	UI.glass(b, UI.RADIUS.pill, 0.1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 9)
	pad.PaddingRight = UDim.new(0, 9)
	pad.Parent = b
	return b
end

local wantedBadge = badge(1, "WantedBadge")
local wantedStroke = wantedBadge:FindFirstChild("Hairline") :: UIStroke
wantedBadge.BackgroundColor3 = UI.BAD
wantedBadge.BackgroundTransparency = 0.12
wantedStroke.Color = Color3.fromRGB(255, 160, 160)
wantedStroke.Transparency = 0.4
-- Body cam REC: a dot plus text, so it doesn't rely on color
local recBadge = badge(2, "RecBadge")
recBadge.Text = `<font color="#ff5a5a">●</font> REC`

local function layoutCluster()
	local compact = UI.isCompact()
	local map = UI.mapSize()
	local box = UI.clusterSize()
	strip.Position = UDim2.fromOffset(0, map + 6)
	local stripWidth = if compact then box.X + 56 else box.X -- phones: room for a job name plus cash
	strip.Size = UDim2.fromOffset(stripWidth, UI.STRIP_HEIGHT)
	roleLabel.Size = UDim2.fromOffset(stripWidth - 28 - (if compact then 74 else 84), UI.STRIP_HEIGHT)
	cashLabel.Size = UDim2.fromOffset(if compact then 62 else 76, UI.STRIP_HEIGHT)
	local h = if compact then 26 else 24
	wantedBadge.Size = UDim2.fromOffset(0, h)
	recBadge.Size = UDim2.fromOffset(0, h)
	chips.Position = if compact then UDim2.fromOffset(map + 4, 0) else UDim2.fromOffset(map - 10, 8) -- on the square's right edge
end
layoutCluster()
UI.onCompactChanged(layoutCluster)

-- Menu hub and key -------------------------------------------------------------------------------------

local hub = HudHub.new(gui)

local menuChip = Instance.new("TextButton")
menuChip.Name = "MenuChip"
menuChip.Text = ""
menuChip.AutoButtonColor = false
menuChip.Visible = false
menuChip.Parent = UI.slot("menu")
UI.glass(menuChip, UI.RADIUS.control)
local menuIcon = Icons.make("menu", menuChip, 22, UI.TEXT)
menuIcon.holder.AnchorPoint = Vector2.new(0, 0.5)
menuIcon.holder.Position = UDim2.new(0, 11, 0.5, 0)
local menuKey = UI.keyChip(menuChip, "M")
menuKey.AnchorPoint = Vector2.new(1, 0.5)
menuKey.Position = UDim2.new(1, -9, 0.5, 0)
menuChip.Activated:Connect(hub.toggle)

local function layoutMenuChip()
	if UI.isCompact() then
		menuChip.Size = UDim2.fromOffset(48, 48)
		menuIcon.holder.Position = UDim2.new(0.5, 0, 0.5, 0)
		menuIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	else
		menuChip.Size = UDim2.fromOffset(78, 40)
		menuIcon.holder.Position = UDim2.new(0, 11, 0.5, 0)
		menuIcon.holder.AnchorPoint = Vector2.new(0, 0.5)
	end
end
layoutMenuChip()
UI.onCompactChanged(layoutMenuChip)

-- Context stack ------------------------------------------------------------------------------------------
-- At most 3 small rows, bottom center-right (phone: right edge above jump). An icon tile, the label, a key chip.

type ContextButton = {
	button: TextButton,
	label: TextLabel,
	tile: Frame,
	tileText: TextLabel,
	chip: TextLabel,
	stroke: UIStroke,
	action: Actions.Action?,
	holding: boolean,
	iconName: string?,
	icon: Icons.Icon?,
}
local contextButtons: { ContextButton } = {}
local contextSlot = UI.slot("context")

local function makeRow(i: number)
	local b = Instance.new("TextButton")
	b.Name = `Context{i}`
	b.Text = ""
	b.AutoButtonColor = false
	b.Visible = false
	b.Parent = contextSlot
	local stroke = UI.glass(b, UI.RADIUS.control, 0.18)

	local tile = Instance.new("Frame")
	tile.Name = "Tile"
	tile.AnchorPoint = Vector2.new(0, 0.5)
	tile.Position = UDim2.new(0, 6, 0.5, 0)
	tile.Size = UDim2.fromOffset(26, 26)
	tile.BackgroundColor3 = UI.EDGE
	tile.BackgroundTransparency = 0.25
	tile.BorderSizePixel = 0
	tile.Parent = b
	UI.corner(tile, UI.RADIUS.control)
	local tileText = Instance.new("TextLabel")
	tileText.Size = UDim2.fromScale(1, 1)
	tileText.BackgroundTransparency = 1
	tileText.Text = ""
	tileText.TextColor3 = UI.TEXT
	tileText.Font = UI.FONT_BOLD
	tileText.TextSize = UI.SIZE.body
	tileText.Parent = tile

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.new(0, 40, 0.5, 0)
	label.BackgroundTransparency = 1
	label.Text = ""
	label.TextColor3 = UI.TEXT
	label.Font = UI.FONT_BOLD
	label.TextSize = UI.SIZE.body
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = b

	local chip = UI.keyChip(b, "", UI.SIZE.caption)
	chip.AnchorPoint = Vector2.new(1, 0.5)
	chip.Position = UDim2.new(1, -8, 0.5, 0)
	chip.Size = UDim2.fromOffset(0, 20)

	local entry: ContextButton = {
		button = b,
		label = label,
		tile = tile,
		tileText = tileText,
		chip = chip,
		stroke = stroke,
		action = nil,
		holding = false,
		iconName = nil,
		icon = nil,
	}
	table.insert(contextButtons, entry)

	b.InputBegan:Connect(function(input)
		local action = entry.action
		if action and action.holdBegin and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			entry.holding = true
			Actions.hold(action, true)
		end
	end)
	b.InputEnded:Connect(function(input)
		local action = entry.action
		if entry.holding and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			entry.holding = false
			if action then
				Actions.hold(action, false)
			end
		end
	end)
	b.Activated:Connect(function()
		local action = entry.action
		if action and not action.holdBegin then
			Actions.run(action)
		end
	end)
end
for i = 1, MAX_CONTEXT do
	makeRow(i)
end

local function layoutContext()
	local compact = UI.isCompact()
	for _, entry in contextButtons do
		entry.button.Size = if compact then UDim2.fromOffset(176, UI.TOUCH_MIN) else UDim2.fromOffset(206, 36)
		entry.label.Size = UDim2.new(1, -(if compact then 52 else 92), 1, 0)
		entry.tile.Size = if compact then UDim2.fromOffset(32, 32) else UDim2.fromOffset(26, 26)
		entry.label.Position = UDim2.new(0, if compact then 46 else 40, 0.5, 0)
	end
end
layoutContext()
UI.onCompactChanged(layoutContext)

-- Draws the row's tile: a drawn icon when the action names one, else its first letter
local function setTile(entry: ContextButton, action: Actions.Action, text: string)
	local name = action.icon
	if name ~= entry.iconName then
		entry.iconName = name
		if entry.icon then
			entry.icon.holder:Destroy()
			entry.icon = nil
		end
		if name then
			local made = Icons.make(name, entry.tile, 18, UI.TEXT)
			made.holder.AnchorPoint = Vector2.new(0.5, 0.5)
			made.holder.Position = UDim2.fromScale(0.5, 0.5)
			entry.icon = made
		end
	end
	entry.tileText.Text = if entry.icon then "" else string.upper(string.sub(text, 1, 1))
end

local function updateContext(alive: boolean)
	local picked: { { action: Actions.Action, score: number } } = {}
	if alive then
		for _, action in Actions.list() do
			if Actions.isAvailable(action) then
				local score = Actions.contextScore(action)
				if score ~= nil and Actions.blockedReason(action) == nil then
					table.insert(picked, { action = action, score = score })
				end
			end
		end
		table.sort(picked, function(a, b)
			if a.score ~= b.score then
				return a.score > b.score
			end
			return a.action.id < b.action.id
		end)
	end
	local keyboard = UI.inputMode() == "keyboard"
	for i, entry in contextButtons do
		local item = picked[i]
		if item then
			local action = item.action
			if entry.holding and entry.action ~= action then
				entry.holding = false
				if entry.action then
					Actions.hold(entry.action, false)
				end
			end
			entry.action = action
			local text = Actions.labelOf(action)
			entry.label.Text = text
			setTile(entry, action, text)
			entry.button.LayoutOrder = 10 - i -- the most useful sits at the bottom of the stack
			local active = Actions.isActive(action)
			local button = entry.button
			if action.danger then
				button.BackgroundColor3 = UI.BAD
				button.BackgroundTransparency = 0.1
			else
				button.BackgroundColor3 = UI.GLASS
				button.BackgroundTransparency = if active then 0.05 else 0.18
			end
			entry.stroke.Color = if active then UI.EDGE else UI.HAIR
			entry.stroke.Transparency = if active then 0 else UI.HAIR_T
			entry.stroke.Thickness = if active then 2 else 1
			local key = action.key
			entry.chip.Text = key or ""
			entry.chip.Visible = keyboard and key ~= nil
			button.Visible = true
		else
			if entry.holding and entry.action then
				entry.holding = false
				Actions.hold(entry.action, false)
			end
			entry.action = nil
			entry.button.Visible = false
		end
	end
end

-- Objective card ---------------------------------------------------------------------------------

local card = Instance.new("TextLabel")
card.Name = "ObjectiveCard"
card.LayoutOrder = 0
card.AutomaticSize = Enum.AutomaticSize.X
card.Size = UDim2.fromOffset(0, 34)
card.RichText = true
card.TextColor3 = UI.TEXT
card.Font = UI.FONT_BOLD
card.TextSize = UI.SIZE.body
card.TextTruncate = Enum.TextTruncate.AtEnd
card.Visible = false
card.Parent = UI.slot("top")
local cardStroke = UI.glass(card, UI.RADIUS.pill, 0.2)
cardStroke.Color = UI.SAND
cardStroke.Transparency = 0.55
local cardPad = Instance.new("UIPadding")
cardPad.PaddingLeft = UDim.new(0, 14)
cardPad.PaddingRight = UDim.new(0, 16)
cardPad.Parent = card
local cardLimit = Instance.new("UISizeConstraint")
cardLimit.Parent = card

-- Internal stop names from the server, shown as readable text ("BusStop" -> "Bus stop")
local STOP_NAMES: { [string]: string } = { DropPoint = "Drop-off", BusStop = "Bus stop" }
local function prettyStop(name: string): string
	local known = STOP_NAMES[name]
	if known then
		return known
	end
	if string.find(name, "%s") then
		return name
	end
	local spaced = string.gsub(name, "(%l)(%u)", "%1 %2")
	local words = string.split(spaced, " ")
	for i = 2, #words do
		words[i] = string.lower(words[i])
	end
	return table.concat(words, " ")
end

local function myRoot(): BasePart?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function objectiveText(): string?
	local root = myRoot()
	local call = Objective.getCall()
	if call then
		local far = if root then ` <font color="#96a2b6">· {math.floor((call.position - root.Position).Magnitude)} studs</font>` else ""
		return `Call {call.ref}: {call.text}{far}`
	end
	local target = player:GetAttribute("JobTarget")
	if typeof(target) == "Vector3" then
		local name = player:GetAttribute("JobTargetName")
		local far = if root then ` <font color="#96a2b6">· {math.floor((target - root.Position).Magnitude)} studs</font>` else ""
		return `{if typeof(name) == "string" then prettyStop(name) else "Next stop"}{far}`
	end
	local step = OnboardingState.nextLine()
	return if step then `Next: {step}` else nil
end

local function updateCard(alive: boolean)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = hum and hum.SeatPart
	local hidePhoneDriving = UI.isCompact() and seat ~= nil and seat:IsA("VehicleSeat") -- the dial sits where the card would
	local text = if alive and not UI.isPanelOpen() and not hidePhoneDriving then objectiveText() else nil
	if text then
		local full = `<font color="{hex(UI.SAND)}">◆</font>  {text}`
		if card.Text ~= full then
			card.Text = full
		end
		cardLimit.MaxSize = Vector2.new(math.max(UI.viewportSize().X - (if UI.isCompact() then 260 else 24), 180), math.huge)
	end
	card.Visible = text ~= nil
end

-- Strip and badges refresh ---------------------------------------------------------------------------

local function updateStrip()
	local jobId = player:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	local team = player.Team
	local who = if job then job.name elseif team then team.Name else "Choosing a side"
	local callsign = player:GetAttribute("Callsign")
	local name = if typeof(callsign) == "string" and callsign ~= "" then callsign else who
	local unit = player:GetAttribute("UnitStatus")
	local text = name
	local dot = UI.MUTED
	if typeof(unit) == "string" then
		local word = UNIT_STATUS_TEXT[unit] or unit
		-- Phones show the dot and the name only; the word is in the Menu
		text = if UI.isCompact() then name else `{name}  <font size="{UI.caption()}" color="#c8d2e2">{word}</font>`
		dot = UNIT_STATUS_COLOR[unit] or UI.MUTED
	end
	if roleLabel.Text ~= text then
		roleLabel.Text = text
	end
	statusDot.BackgroundColor3 = dot
	cashLabel.Text = UI.money(Money.getMoney())

	local wanted = PrivateState.wanted()
	local now = workspace:GetServerTimeNow()
	if wanted and wanted.untilTime > now then
		local left = math.ceil(wanted.untilTime - now)
		local stars = string.rep("★", math.max(1, wanted.level))
		local clock = `{left // 60}:{string.format("%02d", left % 60)}`
		wantedBadge.Text = if UI.isCompact() then `{stars} {clock}` else `WANTED {stars}  {clock}`
		wantedBadge.Visible = true
	else
		wantedBadge.Visible = false
	end
	recBadge.Visible = player:GetAttribute("BodyCam") == true
end

-- Main loop --------------------------------------------------------------------------------------

local function update()
	local alive = player.Character ~= nil and player:GetAttribute("InCustody") ~= true
	local shown = player.Character ~= nil
	strip.Visible = shown
	menuChip.Visible = shown and player.Team ~= nil
	updateStrip()
	updateContext(alive)
	updateCard(shown)
	hub.refresh()
end

local dirty = false
Actions.changed:Connect(function()
	if not dirty then
		dirty = true
		task.defer(function()
			dirty = false
			update()
		end)
	end
end)
UI.onInputModeChanged(function()
	update()
end)

-- M opens the Menu. Before you have a team the job picker is already open on its own, so M does nothing there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.M or UserInputService:GetFocusedTextBox() then
		return
	end
	if player.Character == nil or player.Team == nil then
		return
	end
	hub.toggle()
end)

-- Job menu ------------------------------------------------------------------------

local jobMenu, jobList = UI.panel(gui, "Job Center", 420)

local function openJobs()
	UI.clear(jobList)
	local current = player:GetAttribute("Job")
	for _, job in Jobs.list do
		local per = if job.kind == "route" then "per stop" elseif job.kind == "tow" then "per tow" elseif job.kind == "mechanic" then "per repair, typical" elseif job.kind == "publicworks" then "per task, typical" else "per task"
		UI.label(jobList, `{job.description}  ({UI.money(job.pay)} {per})`, 14)
		UI.button(jobList, if current == job.id then `{job.name} (current)` else job.name, function()
			jobAction:FireServer("take", job.id)
			UI.closePanel(jobMenu)
		end, if current == job.id then UI.QUIET_ON else UI.QUIET)
	end
	if current then
		UI.button(jobList, "Quit my job", function()
			jobAction:FireServer("quit")
			UI.closePanel(jobMenu)
		end, UI.QUIET)
	end
	UI.openPanel(jobMenu)
end

openMenu.OnClientEvent:Connect(function(name: unknown)
	if name == "Jobs" then
		openJobs()
	end
end)

-- Only show work prompts for your job
ProximityPromptService.PromptShown:Connect(function(prompt)
	local jobId = prompt:GetAttribute("Job")
	if jobId and jobId ~= player:GetAttribute("Job") then
		prompt.Enabled = false -- local only; re-enabled below when your job changes
	end
end)
player:GetAttributeChangedSignal("Job"):Connect(function()
	for _, prompt in workspace:GetDescendants() do
		if prompt:IsA("ProximityPrompt") and prompt:GetAttribute("Job") then
			prompt.Enabled = prompt:GetAttribute("Job") == player:GetAttribute("Job")
		end
	end
end)

-- Job waypoint ---------------------------------------------------------------------

local marker = Instance.new("Part")
marker.Name = "JobWaypoint"
marker.Anchored = true
marker.CanCollide = false
marker.CanQuery = false
marker.CanTouch = false
marker.Size = Vector3.new(6, 60, 6)
marker.Material = Enum.Material.Neon
marker.Color = Color3.fromRGB(255, 160, 30)
marker.Transparency = 0.6
local markerGui = Instance.new("BillboardGui")
markerGui.AlwaysOnTop = true
markerGui.Size = UDim2.fromOffset(180, 40)
markerGui.Parent = marker
local markerText = Instance.new("TextLabel")
markerText.Size = UDim2.fromScale(1, 1)
markerText.BackgroundColor3 = Color3.fromRGB(150, 80, 10) -- about 5:1 with UI.TEXT (the old orange was under 3:1)
markerText.BackgroundTransparency = 0.2
markerText.TextColor3 = UI.TEXT
markerText.Font = Enum.Font.GothamBold
markerText.TextSize = 14
markerText.Parent = markerGui
UI.corner(markerText)

local function updateWaypoint()
	local target = player:GetAttribute("JobTarget")
	local root = myRoot()
	if typeof(target) == "Vector3" and root then
		marker.Position = target + Vector3.new(0, 30, 0)
		markerGui.StudsOffsetWorldSpace = Vector3.new(0, -24, 0)
		local rawName = player:GetAttribute("JobTargetName")
		local name = if typeof(rawName) == "string" then prettyStop(rawName) else "Stop"
		markerText.Text = `{name}  ·  {math.floor((target - root.Position).Magnitude)} studs`
		marker.Parent = workspace
	else
		marker.Parent = nil
	end
end

while true do
	update()
	updateWaypoint()
	task.wait(0.25)
end
