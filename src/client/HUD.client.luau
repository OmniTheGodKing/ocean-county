--!strict
-- The gameplay HUD (docs/UI_SPEC.md): status plate beside the map, a context stack of the actions that apply right
-- now, the Menu chip (M) and hub, the objective card, the Job Center menu, the job waypoint, and hiding work
-- prompts that aren't for your job. Everything that can be done is registered with Actions; this only draws it.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Jobs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Jobs"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local HudHub = require(script.Parent:WaitForChild("HudHub"))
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

local MAX_CONTEXT = 4
local MAX_CONTEXT_PHONE = 3

local UNIT_STATUS_TEXT: { [string]: string } = {
	available = "Available",
	enroute = "En route",
	onscene = "On scene",
	transporting = "Transporting",
	assigned = "Assigned",
}

-- Status plate -----------------------------------------------------------------------------

local plate = Instance.new("Frame")
plate.Name = "StatusPlate"
plate.AutomaticSize = Enum.AutomaticSize.Y
plate.BackgroundColor3 = UI.DARK
plate.BackgroundTransparency = 0.15
plate.Parent = gui
UI.corner(plate, UI.RADIUS.panel)
local plateStroke = Instance.new("UIStroke")
plateStroke.Color = UI.EDGE
plateStroke.Thickness = 1
plateStroke.Transparency = 0.5
plateStroke.Parent = plate
local platePad = Instance.new("UIPadding")
platePad.PaddingTop = UDim.new(0, 8)
platePad.PaddingBottom = UDim.new(0, 8)
platePad.PaddingLeft = UDim.new(0, 12)
platePad.PaddingRight = UDim.new(0, 12)
platePad.Parent = plate
local plateLayout = Instance.new("UIListLayout")
plateLayout.SortOrder = Enum.SortOrder.LayoutOrder
plateLayout.Padding = UDim.new(0, 2)
plateLayout.Parent = plate

local function plateLabel(order: number, size: number, color: Color3, bold: boolean): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.Size = UDim2.new(1, 0, 0, size + 4)
	l.BackgroundTransparency = 1
	l.Text = ""
	l.TextColor3 = color
	l.Font = if bold then UI.FONT_BOLD else UI.FONT
	l.TextSize = size
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = plate
	return l
end

local roleLabel = plateLabel(1, UI.SIZE.body, UI.TEXT, true)
local statusLabel = plateLabel(2, UI.SIZE.body, UI.MUTED, false)
local cashLabel = plateLabel(3, UI.SIZE.action, UI.SAND, true)
local wantedLabel = plateLabel(4, UI.SIZE.body, UI.BAD, true)

local chips = UI.slot("chips")
chips.LayoutOrder = 5
chips.Size = UDim2.new(1, 0, 0, 0)
chips.AutomaticSize = Enum.AutomaticSize.Y
chips.Parent = plate

-- Body cam REC chip: text plus a dot, so it doesn't rely on color
local recChip = Instance.new("TextLabel")
recChip.Name = "RecChip"
recChip.AutomaticSize = Enum.AutomaticSize.X
recChip.Size = UDim2.fromOffset(0, 24)
recChip.BackgroundColor3 = UI.DARK
recChip.BackgroundTransparency = 0.2
recChip.RichText = true
recChip.Text = '<font color="#ff5a5a">●</font> REC'
recChip.TextColor3 = UI.TEXT
recChip.Font = UI.FONT_BOLD
recChip.TextSize = UI.SIZE.body
recChip.Visible = false
recChip.Parent = chips
UI.corner(recChip, 4)
local recPad = Instance.new("UIPadding")
recPad.PaddingLeft = UDim.new(0, 6)
recPad.PaddingRight = UDim.new(0, 6)
recPad.Parent = recChip

local function layoutPlate()
	local mapPx = UI.mapSize()
	if UI.isCompact() then
		plate.AnchorPoint = Vector2.new(0, 0)
		plate.Position = UDim2.fromOffset(8 + mapPx + 8, 8)
		plate.Size = UDim2.fromOffset(200, 0)
	else
		plate.AnchorPoint = Vector2.new(0, 1)
		plate.Position = UDim2.new(0, 16 + mapPx + 8, 1, -16)
		plate.Size = UDim2.fromOffset(268, 0)
	end
end
layoutPlate()
UI.onCompactChanged(layoutPlate)

-- Menu hub and chip ------------------------------------------------------------------------

local hub = HudHub.new(gui)

local menuChip = Instance.new("TextButton")
menuChip.Name = "MenuChip"
menuChip.BackgroundColor3 = UI.QUIET
menuChip.Text = "Menu"
menuChip.TextColor3 = UI.TEXT
menuChip.Font = UI.FONT_BOLD
menuChip.TextSize = UI.SIZE.action
menuChip.Visible = false
menuChip.Parent = UI.slot("menu")
UI.corner(menuChip, UI.RADIUS.control)
local menuStroke = Instance.new("UIStroke")
menuStroke.Color = UI.EDGE
menuStroke.Thickness = 1
menuStroke.Parent = menuChip
local menuKey = UI.keyChip(menuChip, "M")
menuKey.AnchorPoint = Vector2.new(1, 0.5)
menuKey.Position = UDim2.new(1, -8, 0.5, 0)
menuChip.Activated:Connect(hub.toggle)

local function layoutMenuChip()
	if UI.isCompact() then
		menuChip.Size = UDim2.fromOffset(64, 48)
		menuChip.TextXAlignment = Enum.TextXAlignment.Center
	else
		menuChip.Size = UDim2.fromOffset(132, UI.TOUCH_MIN)
		menuChip.TextXAlignment = Enum.TextXAlignment.Left
	end
end
local menuPad = Instance.new("UIPadding")
menuPad.PaddingLeft = UDim.new(0, 12)
menuPad.Parent = menuChip
layoutMenuChip()
UI.onCompactChanged(layoutMenuChip)

-- Context stack ------------------------------------------------------------------------------

type ContextButton = { button: TextButton, chip: TextLabel, stroke: UIStroke, action: Actions.Action?, holding: boolean }
local contextButtons: { ContextButton } = {}
local contextSlot = UI.slot("context")

for i = 1, MAX_CONTEXT do
	local b = Instance.new("TextButton")
	b.Name = `Context{i}`
	b.BackgroundColor3 = UI.QUIET
	b.TextColor3 = UI.TEXT
	b.Font = UI.FONT
	b.TextSize = UI.SIZE.action
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.TextTruncate = Enum.TextTruncate.AtEnd
	b.Visible = false
	b.Parent = contextSlot
	UI.corner(b, UI.RADIUS.control)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 44)
	pad.Parent = b
	local stroke = Instance.new("UIStroke")
	stroke.Color = UI.EDGE
	stroke.Thickness = 2
	stroke.Enabled = false
	stroke.Parent = b
	local chip = UI.keyChip(b, "")
	chip.AnchorPoint = Vector2.new(1, 0.5)
	chip.Position = UDim2.new(1, -8, 0.5, 0)
	local entry: ContextButton = { button = b, chip = chip, stroke = stroke, action = nil, holding = false }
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

local function layoutContext()
	local compact = UI.isCompact()
	for _, entry in contextButtons do
		entry.button.Size = if compact then UDim2.fromOffset(168, 48) else UDim2.fromOffset(224, 40)
	end
end
layoutContext()
UI.onCompactChanged(layoutContext)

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
	local limit = if UI.isCompact() then MAX_CONTEXT_PHONE else MAX_CONTEXT
	local keyboard = UI.inputMode() == "keyboard"
	for i, entry in contextButtons do
		local item = if i <= limit then picked[i] else nil
		if item then
			local action = item.action
			if entry.holding and entry.action ~= action then
				entry.holding = false
				if entry.action then
					Actions.hold(entry.action, false)
				end
			end
			entry.action = action
			entry.button.Text = Actions.labelOf(action)
			entry.button.LayoutOrder = 10 - i -- the most useful sits nearest the Menu chip
			local active = Actions.isActive(action)
			entry.button.BackgroundColor3 = if action.danger then UI.BAD elseif active then UI.QUIET_ON else UI.QUIET
			entry.stroke.Enabled = active
			local key = action.key
			entry.chip.Text = key or ""
			entry.chip.Visible = keyboard and key ~= nil
			entry.button.Visible = true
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
card.Size = UDim2.fromOffset(0, 36)
card.BackgroundColor3 = UI.DARK
card.BackgroundTransparency = 0.15
card.TextColor3 = UI.TEXT
card.Font = UI.FONT
card.TextSize = UI.SIZE.body
card.TextTruncate = Enum.TextTruncate.AtEnd
card.Visible = false
card.Parent = UI.slot("top")
UI.corner(card, UI.RADIUS.control)
local cardStroke = Instance.new("UIStroke")
cardStroke.Color = UI.SAND
cardStroke.Thickness = 1
cardStroke.Transparency = 0.4
cardStroke.Parent = card
local cardPad = Instance.new("UIPadding")
cardPad.PaddingLeft = UDim.new(0, 14)
cardPad.PaddingRight = UDim.new(0, 14)
cardPad.Parent = card
local cardLimit = Instance.new("UISizeConstraint")
cardLimit.Parent = card

local function myRoot(): BasePart?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function objectiveText(): string?
	local root = myRoot()
	local call = Objective.getCall()
	if call then
		local far = if root then ` · {math.floor((call.position - root.Position).Magnitude)} studs` else ""
		return `Call {call.ref}: {call.text}{far}`
	end
	local target = player:GetAttribute("JobTarget")
	if typeof(target) == "Vector3" then
		local name = player:GetAttribute("JobTargetName")
		local far = if root then ` · {math.floor((target - root.Position).Magnitude)} studs` else ""
		return `{if typeof(name) == "string" then name else "Next stop"}{far}`
	end
	local step = OnboardingState.nextLine()
	return if step then `Next: {step}` else nil
end

local function updateCard(alive: boolean)
	local text = if alive and not UI.isPanelOpen() then objectiveText() else nil
	if text then
		card.Text = text
		cardLimit.MaxSize = Vector2.new(math.max(UI.viewportSize().X - (if UI.isCompact() then 260 else 24), 180), math.huge)
	end
	card.Visible = text ~= nil
end

-- Plate refresh --------------------------------------------------------------------------------

local function updatePlate()
	local jobId = player:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	local team = player.Team
	local who = if job then job.name elseif team then team.Name else "Choosing a side"
	local callsign = player:GetAttribute("Callsign")
	roleLabel.Text = if typeof(callsign) == "string" and callsign ~= "" then `{who}  ·  {callsign}` else who
	local unit = player:GetAttribute("UnitStatus")
	statusLabel.Text = if typeof(unit) == "string" then (UNIT_STATUS_TEXT[unit] or unit) else ""
	statusLabel.Visible = statusLabel.Text ~= ""
	cashLabel.Text = UI.money(Money.getMoney())

	local wanted = PrivateState.wanted()
	local now = workspace:GetServerTimeNow()
	if wanted and wanted.untilTime > now then
		local left = math.ceil(wanted.untilTime - now)
		wantedLabel.Text = `WANTED {string.rep("★", math.max(1, wanted.level))}  {left // 60}:{string.format("%02d", left % 60)}`
		wantedLabel.Visible = true
	else
		wantedLabel.Visible = false
	end
	recChip.Visible = player:GetAttribute("BodyCam") == true
end

-- Main loop --------------------------------------------------------------------------------------

local function update()
	local alive = player.Character ~= nil and player:GetAttribute("InCustody") ~= true
	local shown = player.Character ~= nil
	plate.Visible = shown
	menuChip.Visible = shown and player.Team ~= nil
	updatePlate()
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
		local name = player:GetAttribute("JobTargetName") or "Stop"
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
