--!strict
-- 911 (N) for everyone. For police / fire / EMS: the calls board (C) with a waypoint
-- to the call you're responding to. For police: MDT (J) and the panic button (P).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TeamConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TeamConfig"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local call911 = remotes:WaitForChild("Call911") :: RemoteEvent
local dispatchAction = remotes:WaitForChild("DispatchAction") :: RemoteEvent
local dispatchUpdate = remotes:WaitForChild("DispatchUpdate") :: RemoteEvent
local mdtLookup = remotes:WaitForChild("MDTLookup") :: RemoteFunction
local towRequest = remotes:WaitForChild("TowRequest") :: RemoteEvent
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))

local player = Players.LocalPlayer
local gui = UI.screen("Dispatch")

local function teamConfig(): TeamConfig.TeamConfig?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then TeamConfig.byId[id] else nil
end

local function isResponder(): boolean
	local job = player:GetAttribute("Job")
	if job == "Tow" or job == "Mechanic" or job == "PublicWorks" then
		return true -- tow, mechanic and Public Works get the calls board for their own calls
	end
	local config = teamConfig()
	return config ~= nil and (config.isLaw or config.id == "OCFD" or config.id == "OCEMS")
end

local function isLaw(): boolean
	local config = teamConfig()
	return config ~= nil and config.isLaw
end

-- 911 ----------------------------------------------------------------------------

local callMenu, callList = UI.panel(gui, "Call 911")
callMenu.Name = "Call911Menu" -- the phone's 911 app shows this panel
local service = "police"
local serviceButtons: { [string]: TextButton } = {}
local reasonBox: TextBox

local function pickService(kind: string)
	service = kind
	for k, b in serviceButtons do
		b.BackgroundColor3 = if k == kind then UI.ACCENT else UI.DARK
	end
end

UI.label(callList, "What do you need?", 14)
for _, pair in { { "police", "Police" }, { "fire", "Fire" }, { "medical", "EMS" } } do
	serviceButtons[pair[1]] = UI.button(callList, pair[2], function()
		pickService(pair[1])
	end)
end
reasonBox = UI.textbox(callList, "What's happening? (e.g. guy with a gun at Quik Mart)")
UI.button(callList, "Call", function()
	call911:FireServer(service, reasonBox.Text)
	reasonBox.Text = ""
	callMenu.Visible = false
end, UI.BAD)
pickService("police")
-- Roadside tow for your own spawned car (price is taken on delivery; the server validates everything)
UI.button(callList, `Request tow ({UI.money(Economy.TOW_REQUEST_PRICE)}, paid on delivery)`, function()
	towRequest:FireServer("request")
	callMenu.Visible = false
end, UI.PANEL)

-- Calls board ---------------------------------------------------------------------

type CallInfo = {
	id: number,
	kind: string,
	text: string,
	position: Vector3,
	caller: string,
	created: number,
	responders: { string },
	priority: boolean,
	-- Added with the incident system (may be missing from an older server)
	ref: string?,
	level: number?,
	status: string?,
	units: { { name: string, status: string } }?,
	origin: string?,
	fromPlayer: boolean?,
}

local board, boardList = UI.panel(gui, "Active Calls", 420)
local calls: { CallInfo } = {}
local respondingTo: number? = nil

-- Waypoint marker for the call you're on
local marker = Instance.new("Part")
marker.Name = "CallWaypoint"
marker.Anchored = true
marker.CanCollide = false
marker.CanQuery = false
marker.CanTouch = false
marker.Transparency = 1
marker.Size = Vector3.new(1, 1, 1)
local markerGui = Instance.new("BillboardGui")
markerGui.AlwaysOnTop = true
markerGui.Size = UDim2.fromOffset(160, 44)
markerGui.StudsOffset = Vector3.new(0, 6, 0)
markerGui.Parent = marker
local markerText = Instance.new("TextLabel")
markerText.Size = UDim2.fromScale(1, 1)
markerText.BackgroundColor3 = UI.BAD
markerText.BackgroundTransparency = 0.2
markerText.TextColor3 = UI.TEXT
markerText.Font = Enum.Font.GothamBold
markerText.TextSize = 14
markerText.Parent = markerGui
UI.corner(markerText)

-- Source chips: compact tag before each call line (rich text so it stays one line on phones)
local ORIGIN_CHIPS: { [string]: { text: string, color: string } } = {
	report = { text = "911", color = "#ff6b6b" },
	automated = { text = "AUTO", color = "#9aa4b8" },
	officer = { text = "OFFICER", color = "#5b9bff" },
	service = { text = "SERVICE", color = "#f0b440" },
}

-- P1 first, then player-made before generated within a priority, then oldest first
local function sortedCalls(): { CallInfo }
	local list = table.clone(calls)
	table.sort(list, function(a, b)
		local la = a.level or (if a.priority then 1 else 2)
		local lb = b.level or (if b.priority then 1 else 2)
		if la ~= lb then
			return la < lb
		end
		local pa = a.fromPlayer == true
		local pb = b.fromPlayer == true
		if pa ~= pb then
			return pa
		end
		if a.created ~= b.created then
			return a.created < b.created
		end
		return a.id < b.id
	end)
	return list
end

local function refreshBoard()
	UI.clear(boardList)
	if #calls == 0 then
		UI.label(boardList, "No active calls.", 14)
	end
	local now = workspace:GetServerTimeNow()
	for _, c in sortedCalls() do
		local age = math.floor((now - c.created) / 60)
		local names = {}
		if typeof(c.units) == "table" then
			local labels = { enroute = "en route", onscene = "on scene", transporting = "transporting", assigned = "assigned" }
			for _, u in c.units do
				table.insert(names, `{u.name} ({labels[u.status] or u.status})`)
			end
		else
			names = c.responders
		end
		local who = if #names > 0 then table.concat(names, ", ") else "nobody yet"
		local level = if typeof(c.level) == "number" then `P{c.level} ` else (if c.priority then "[PRIORITY] " else "")
		local chip = ORIGIN_CHIPS[c.origin or ""]
		local chipText = if chip then `<font color="{chip.color}"><b>[{chip.text}]</b></font> ` else ""
		local header = UI.label(boardList, `{chipText}{level}{c.ref or ("#" .. tostring(c.id))} {string.upper(c.kind)}  ·  {age}m ago  ·  from {c.caller}`, 12)
		header.RichText = true
		UI.label(boardList, c.text, 15, UI.TEXT)
		UI.label(boardList, `Responding: {who}`, 12)
		local mine = respondingTo == c.id
		UI.button(boardList, if mine then "Stop responding" else "Respond (set waypoint)", function()
			if mine then
				respondingTo = nil
				dispatchAction:FireServer("unrespond", c.id)
			else
				respondingTo = c.id
				dispatchAction:FireServer("respond", c.id)
			end
		end, if mine then UI.DARK else UI.ACCENT)
		if mine then
			UI.button(boardList, "On scene", function()
				dispatchAction:FireServer("status", "onscene")
			end)
			UI.button(boardList, "Clear call", function()
				respondingTo = nil
				dispatchAction:FireServer("clear", c.id)
			end)
		end
	end
end

dispatchUpdate.OnClientEvent:Connect(function(list: unknown)
	if typeof(list) ~= "table" then
		return
	end
	calls = list :: { CallInfo }
	local stillThere = false
	for _, c in calls do
		if c.id == respondingTo then
			stillThere = true
		end
	end
	if not stillThere then
		respondingTo = nil
	end
	if board.Visible then
		refreshBoard()
	end
end)

-- MDT -----------------------------------------------------------------------------

local mdt, mdtList = UI.panel(gui, "MDT", 460)
local query = UI.textbox(mdtList, "Name or plate (ABC-1234)")
local results = Instance.new("Frame")
results.LayoutOrder = 99999
results.Size = UDim2.new(1, 0, 0, 0)
results.AutomaticSize = Enum.AutomaticSize.Y
results.BackgroundTransparency = 1
results.Parent = mdtList
local resultsLayout = Instance.new("UIListLayout")
resultsLayout.SortOrder = Enum.SortOrder.LayoutOrder
resultsLayout.Parent = results

local mdtAction = remotes:WaitForChild("MDTAction") :: RemoteFunction
local drawBolos: ({ [string]: any }?) -> ()

local function callAction(...: any): { [string]: any }?
	local ok, result = pcall(function(...)
		return mdtAction:InvokeServer(...)
	end, ...)
	if ok and typeof(result) == "table" then
		return result :: { [string]: any }
	end
	return nil
end

local function runLookup()
	UI.clear(results)
	local ok, lines = pcall(function()
		return mdtLookup:InvokeServer(query.Text)
	end)
	if not ok or typeof(lines) ~= "table" then
		UI.label(results, "MDT offline. Try again.", 14)
		return
	end
	for _, line in lines :: { string } do
		local color = if string.find(line, "WARRANT") then Color3.fromRGB(255, 110, 100) else UI.TEXT
		UI.label(results, line, 14, color).Font = Enum.Font.Code
	end
	-- A plate result can lead to an impound order (the server checks the grounds and refuses without them)
	local plateLine = (lines :: { string })[1] or ""
	if string.sub(plateLine, 1, 6) == "PLATE:" then
		local plate = string.match(plateLine, "^PLATE:%s*(%S+)")
		if plate then
			UI.button(results, "Order impound", function()
				towRequest:FireServer("impound", plate)
			end, UI.DARK)
		end
	end
	-- Warrant requests only appear after a granted person lookup (first line is NAME:)
	local personLines = lines :: { string }
	if string.sub(personLines[1] or "", 1, 5) == "NAME:" then
		local lookedUp = query.Text
		local refBox = UI.textbox(results, "Incident ref (blank = your current call)")
		UI.button(results, "Request warrant", function()
			local reply = callAction("requestWarrant", lookedUp, refBox.Text)
			Toast.show(if reply and typeof(reply.text) == "string" then reply.text else "MDT offline. Try again.")
		end, UI.BAD)
	end
end
UI.button(mdtList, "Search", runLookup, UI.ACCENT)
-- BOLOs and warrant requests (all validated by the server) --------------------------


type BoloView = { id: number, kind: string, text: string, reason: string, issuer: string, minutesLeft: number, canCancel: boolean }

local boloKind = "plate"
local boloKindButtons: { [string]: TextButton } = {}
local boloValue = UI.textbox(mdtList, "BOLO: plate (ABC-1234) or description")
local boloReason = UI.textbox(mdtList, "BOLO reason")
local showBolos: () -> ()

local function pickBoloKind(kind: string)
	boloKind = kind
	for k, b in boloKindButtons do
		b.BackgroundColor3 = if k == kind then UI.ACCENT else UI.DARK
	end
end

function drawBolos(reply: { [string]: any }?)
	UI.clear(results)
	if not reply then
		UI.label(results, "MDT offline. Try again.", 14)
		return
	end
	if typeof(reply.text) == "string" and reply.text ~= "" then
		UI.label(results, reply.text, 14, UI.TEXT)
	end
	local list = reply.bolos
	if typeof(list) ~= "table" or #(list :: { any }) == 0 then
		UI.label(results, "No active BOLOs.", 14)
		return
	end
	for _, b in list :: { BoloView } do
		UI.label(results, `BOLO #{b.id}: {b.text}`, 14, Color3.fromRGB(255, 200, 90)).Font = Enum.Font.Code
		UI.label(results, `  {b.reason} ({b.issuer}, {b.minutesLeft}m left)`, 13)
		if b.canCancel then
			UI.button(results, `Cancel BOLO #{b.id}`, function()
				drawBolos(callAction("cancelBolo", b.id))
			end, UI.DARK)
		end
	end
end

function showBolos()
	drawBolos(callAction("list"))
end

local function newBolo()
	drawBolos(callAction("createBolo", boloKind, boloValue.Text, boloReason.Text))
	boloValue.Text = ""
	boloReason.Text = ""
end

-- Incident evidence (collected items only) with a BOLO button for any getaway plate
local evidenceRef = UI.textbox(mdtList, "Incident ref for evidence (blank = your call)")

local function drawEvidence(reply: { [string]: any }?)
	UI.clear(results)
	if not reply or typeof(reply.evidence) ~= "table" then
		UI.label(results, "MDT offline. Try again.", 14)
		return
	end
	for _, line in reply.evidence :: { string } do
		UI.label(results, line, 14, UI.TEXT).Font = Enum.Font.Code
	end
	local ref = reply.ref
	if typeof(reply.plates) == "table" and typeof(ref) == "string" then
		for _, plate in reply.plates :: { string } do
			UI.button(results, `BOLO this plate ({plate})`, function()
				local result = callAction("boloEvidencePlate", ref)
				Toast.show(if result and typeof(result.text) == "string" then result.text else "MDT offline. Try again.")
			end, UI.BAD)
		end
	end
end

UI.button(mdtList, "Incident evidence", function()
	drawEvidence(callAction("incidentEvidence", evidenceRef.Text))
end, UI.PANEL)
UI.button(mdtList, "BOLOs (list)", showBolos, UI.PANEL)
boloKindButtons.plate = UI.button(mdtList, "New BOLO: vehicle plate", function()
	pickBoloKind("plate")
end)
boloKindButtons.description = UI.button(mdtList, "New BOLO: description", function()
	pickBoloKind("description")
end)
UI.button(mdtList, "Issue BOLO", newBolo, UI.ACCENT)
pickBoloKind("plate")

query.FocusLost:Connect(function(enter)
	if enter then
		runLookup()
	end
end)

-- Buttons and keys -------------------------------------------------------------------

-- Other scripts parent their buttons to "ActionBar" (Radio, Academy, Stop, Tag, Cam, Home, Report...)
-- and just set Size / LayoutOrder / Visible. Here it has two looks:
--   desktop: a horizontal row along the bottom (buttons keep their own size)
--   compact (phone, or a window under 900px wide): hidden until the "Menu" button is tapped, then
--   a grid panel above that button. The grid sets every cell to the same size (at least 44px tall).
local bar = Instance.new("ScrollingFrame")
bar.Name = "ActionBar"
bar.BackgroundColor3 = UI.PANEL
bar.BackgroundTransparency = 1
bar.BorderSizePixel = 0
bar.CanvasSize = UDim2.new()
bar.ScrollBarThickness = 0
bar.Parent = gui
UI.corner(bar, 10)

local barPad = Instance.new("UIPadding")
barPad.Parent = bar

local barLayout = Instance.new("UIListLayout")
barLayout.FillDirection = Enum.FillDirection.Horizontal
barLayout.SortOrder = Enum.SortOrder.LayoutOrder
barLayout.Padding = UDim.new(0, 8)
barLayout.Parent = bar

local barGrid = Instance.new("UIGridLayout")
barGrid.SortOrder = Enum.SortOrder.LayoutOrder
barGrid.CellPadding = UDim2.fromOffset(6, 6)
barGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
-- parented only while compact

local menuButton = Instance.new("TextButton")
menuButton.Name = "MenuToggle"
menuButton.AnchorPoint = Vector2.new(0.5, 1)
menuButton.Position = UDim2.new(0.5, 0, 1, -8)
menuButton.Size = UDim2.fromOffset(104, 44)
menuButton.BackgroundColor3 = UI.ACCENT
menuButton.Text = "Menu"
menuButton.TextColor3 = UI.TEXT
menuButton.Font = Enum.Font.GothamBold
menuButton.TextSize = 16
menuButton.Visible = false
menuButton.Parent = gui
UI.corner(menuButton)

local menuOpen = false

local MENU_BUTTON_SPACE = 60 -- menu button height plus gaps

local function layoutBar()
	if not UI.isCompact() then
		bar.AnchorPoint = Vector2.new(0, 1)
		bar.Position = UDim2.new(0, 312, 1, -16)
		bar.Size = UDim2.new(1, -328, 0, 36)
		return
	end
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = (workspace.CurrentCamera :: Camera).ViewportSize
	end
	local panelWidth = math.min(space.X - 16, 520)
	local inner = panelWidth - 16
	local columns = math.clamp(math.floor((inner + 6) / 110), 2, 4)
	local cellWidth = math.floor((inner - 6 * (columns - 1)) / columns)
	barGrid.CellSize = UDim2.fromOffset(cellWidth, 44)
	local height = math.min(barGrid.AbsoluteContentSize.Y + 16, space.Y - MENU_BUTTON_SPACE - 8)
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -MENU_BUTTON_SPACE)
	bar.Size = UDim2.fromOffset(panelWidth, math.max(height, 60))
end

local function applyBarMode()
	local compact = UI.isCompact()
	if compact then
		barLayout.Parent = nil
		barGrid.Parent = bar
		bar.BackgroundTransparency = 0.05
		bar.ScrollingDirection = Enum.ScrollingDirection.Y
		bar.AutomaticCanvasSize = Enum.AutomaticSize.Y
		bar.ScrollBarThickness = 4
		bar.Visible = menuOpen
		for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
			(barPad :: any)[side] = UDim.new(0, 8)
		end
	else
		barGrid.Parent = nil
		barLayout.Parent = bar
		bar.BackgroundTransparency = 1
		bar.ScrollingDirection = Enum.ScrollingDirection.X
		bar.AutomaticCanvasSize = Enum.AutomaticSize.X
		bar.ScrollBarThickness = 0
		bar.Visible = true
		for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
			(barPad :: any)[side] = UDim.new(0, 0)
		end
	end
	menuButton.Text = if menuOpen then "Close" else "Menu"
	layoutBar()
end

local function setMenuOpen(open: boolean)
	menuOpen = open
	applyBarMode()
end

menuButton.Activated:Connect(function()
	setMenuOpen(not menuOpen)
end)

-- Buttons other scripts add: wrap long labels, and close the menu after a tap so whatever
-- the button opened isn't hidden behind the grid
local hookedButtons: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function hookBarChild(child: Instance)
	if child:IsA("TextButton") and not hookedButtons[child] then
		hookedButtons[child] = true
		child.TextWrapped = true
		child.Activated:Connect(function()
			if UI.isCompact() and menuOpen then
				setMenuOpen(false)
			end
		end)
	end
end
for _, child in bar:GetChildren() do
	hookBarChild(child)
end
bar.ChildAdded:Connect(hookBarChild)

barGrid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(layoutBar)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBar)
UI.onViewportChanged(layoutBar)
UI.onCompactChanged(applyBarMode)
applyBarMode()

local function barButton(text: string, color: Color3, order: number, callback: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = color
	b.Text = text
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = order
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(callback)
	return b
end

local function toggle(frame: Frame, onOpen: (() -> ())?)
	frame.Visible = not frame.Visible
	if frame.Visible and onOpen then
		onOpen()
	end
end

local b911 = barButton("911 (N)", UI.BAD, 1, function()
	toggle(callMenu)
end)
local bCalls = barButton("Calls (C)", UI.PANEL, 2, function()
	toggle(board, refreshBoard)
end)
local bMdt = barButton("MDT (J)", UI.PANEL, 3, function()
	toggle(mdt)
end)
local bPanic = barButton("Panic (P)", Color3.fromRGB(140, 30, 30), 4, function()
	dispatchAction:FireServer("panic")
	Toast.show("Panic button pressed. Units notified.")
end)

-- Keybinds are listed in Shared/Controls.luau. Change a key here, change it there.
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not player.Character then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.N then
		toggle(callMenu)
	elseif key == Enum.KeyCode.C and isResponder() then
		toggle(board, refreshBoard)
	elseif key == Enum.KeyCode.J and isLaw() then
		toggle(mdt)
	elseif key == Enum.KeyCode.P and isLaw() then
		dispatchAction:FireServer("panic")
		Toast.show("Panic button pressed. Units notified.")
	end
end)

-- Keep buttons and the waypoint current
task.spawn(function()
	while true do
		local alive = player.Character ~= nil
		local jailed = player:GetAttribute("InCustody") == true
		b911.Visible = alive and not jailed
		bCalls.Visible = alive and isResponder()
		bMdt.Visible = alive and isLaw()
		bPanic.Visible = alive and isLaw()
		menuButton.Visible = alive and UI.isCompact()

		local target: CallInfo? = nil
		for _, c in calls do
			if c.id == respondingTo then
				target = c
			end
		end
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if target and root and root:IsA("BasePart") then
			marker.Position = target.position
			local distance = math.floor((target.position - root.Position).Magnitude)
			markerText.Text = `#{target.id}  {distance} studs`
			marker.Parent = workspace
			if distance < 30 then
				Toast.show("You're on scene.")
				dispatchAction:FireServer("status", "onscene")
				respondingTo = nil
			end
		else
			marker.Parent = nil
		end
		task.wait(0.5)
	end
end)
