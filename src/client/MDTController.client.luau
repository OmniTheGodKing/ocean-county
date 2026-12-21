--!strict
-- The MDT for law (J, or C): Queries, Map, Bolos, Active Units. The server decides everything; this only draws.
--   Queries: Records on the left (search name, username, plate or callsign), Dispatch on the right (active 911 calls with a
--   live age, attach / red Detach, call details, units on call, Request Units). On a phone the two stack into sub-tabs.
--   Map: the streets with calls and units. Bolos: BOLOs, warrants' evidence view. Active Units: law, fire and EMS.
-- Nothing here is told about wanted, warrants or suspects except what a granted person lookup returns (existing rule).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapConfig = require(Shared:WaitForChild("MapConfig"))
local MapData = require(Shared:WaitForChild("MapData"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local dispatchAction = remotes:WaitForChild("DispatchAction") :: RemoteEvent
local dispatchUpdate = remotes:WaitForChild("DispatchUpdate") :: RemoteEvent
local mdtQuery = remotes:WaitForChild("MDTQuery") :: RemoteFunction
local mdtAction = remotes:WaitForChild("MDTAction") :: RemoteFunction
local towRequest = remotes:WaitForChild("TowRequest") :: RemoteEvent

local player = Players.LocalPlayer

local WARN = Color3.fromRGB(255, 200, 90)

local function isLaw(): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

local function query(action: string, a: any?, b: any?): { [string]: any }?
	local ok, result = pcall(function()
		return mdtQuery:InvokeServer(action, a, b)
	end)
	if ok and typeof(result) == "table" then
		return result :: { [string]: any }
	end
	return nil
end

local function boloCall(...: any): { [string]: any }?
	local args = { ... }
	local ok, result = pcall(function()
		return mdtAction:InvokeServer(table.unpack(args))
	end)
	if ok and typeof(result) == "table" then
		return result :: { [string]: any }
	end
	return nil
end

-- Frame ---------------------------------------------------------------------------------

local gui = UI.screen("MDT", 12)
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local panel = Instance.new("Frame")
panel.Name = "MDTPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = UI.PANEL
panel.Active = true -- clicks don't fall through to the world
panel.Visible = false
panel.Parent = gui
UI.registerPanel(panel)
UI.skinPanel(panel)
local pad = Instance.new("UIPadding")
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(pad :: any)[side] = UDim.new(0, 12)
end
pad.Parent = panel

local title = UI.label(panel, "MDT", 20, UI.TEXT)
title.Font = Enum.Font.GothamBold
title.Size = UDim2.new(1, -48, 0, 24)
title.AutomaticSize = Enum.AutomaticSize.None
local subtitle = UI.label(panel, "Records Search & Incident Viewer", 14)
subtitle.Position = UDim2.fromOffset(0, 24)
subtitle.Size = UDim2.new(1, -48, 0, 18)
subtitle.AutomaticSize = Enum.AutomaticSize.None

local closeButton = UI.button(panel, "X", function()
	UI.closePanel(panel)
end)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.fromScale(1, 0)
closeButton.Size = UDim2.fromOffset(UI.TOUCH_MIN, UI.TOUCH_MIN)
closeButton.TextColor3 = UI.MUTED

local TAB_Y = 46
local BODY_Y = 90
local FOOT = 26

local tabBar = Instance.new("Frame")
tabBar.BackgroundTransparency = 1
tabBar.Position = UDim2.fromOffset(0, TAB_Y)
tabBar.Size = UDim2.new(1, 0, 0, 36)
tabBar.Parent = panel
local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 4)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabBar

local body = Instance.new("Frame")
body.BackgroundTransparency = 1
body.Position = UDim2.fromOffset(0, BODY_Y)
body.Size = UDim2.new(1, 0, 1, -BODY_Y - FOOT)
body.Parent = panel

local statusLabel = UI.label(panel, "Not attached to a call", 14)
statusLabel.Name = "Status"
statusLabel.AnchorPoint = Vector2.new(1, 1)
statusLabel.Position = UDim2.fromScale(1, 1)
statusLabel.Size = UDim2.new(1, 0, 0, 22)
statusLabel.AutomaticSize = Enum.AutomaticSize.None
statusLabel.TextXAlignment = Enum.TextXAlignment.Right
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd

local function column(parent: Instance): ScrollingFrame
	local f = Instance.new("ScrollingFrame")
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.CanvasSize = UDim2.new()
	f.AutomaticCanvasSize = Enum.AutomaticSize.Y
	f.ScrollingDirection = Enum.ScrollingDirection.Y
	f.ScrollBarThickness = 4
	f.ScrollBarImageTransparency = 0.4
	f.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = f
	local p = Instance.new("UIPadding")
	p.PaddingRight = UDim.new(0, 8)
	p.PaddingLeft = UDim.new(0, 2)
	p.Parent = f
	return f
end

-- A plain vertical box that grows with its rows (used for lists that get cleared and redrawn)
local function box(parent: Instance): Frame
	local f = Instance.new("Frame")
	f.LayoutOrder = 1_000_000 -- bigger than any UI.* helper's counter would reach here, so boxes stay where they were created
	f.BackgroundTransparency = 1
	f.Size = UDim2.new(1, 0, 0, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = f
	return f
end

-- Place a box right after the last element made before it (UI.* helpers number their rows as they are made)
local function boxAfter(parent: Instance, last: GuiObject): Frame
	local f = box(parent)
	f.LayoutOrder = last.LayoutOrder + 1
	return f
end

local function line(parent: Instance, text: string, color: Color3?, mono: boolean?): TextLabel
	local l = UI.label(parent, text, 14, color or UI.TEXT)
	if mono then
		l.Font = Enum.Font.Code
	end
	return l
end

-- Tabs ----------------------------------------------------------------------------------------

local TABS = { "Queries", "Map", "Bolos", "Active Units" }
local tabFrames: { [string]: Frame } = {}
local tabButtons: { [string]: TextButton } = {}
local currentTab = "Queries"
local onTabShown: { [string]: () -> () } = {}

local function showTab(name: string)
	currentTab = name
	for tabName, f in tabFrames do
		f.Visible = tabName == name
		tabButtons[tabName].BackgroundColor3 = if tabName == name then UI.ACCENT else UI.DARK
	end
	local shown = onTabShown[name]
	if shown then
		task.spawn(shown)
	end
end

for i, name in TABS do
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.Visible = false
	f.Parent = body
	tabFrames[name] = f
	local b = UI.button(tabBar, name, function()
		showTab(name)
	end)
	b.LayoutOrder = i
	b.Size = UDim2.new(0.25, -3, 1, 0)
	b.TextSize = 14
	tabButtons[name] = b
end

-- Server state -------------------------------------------------------------------------------

type CallInfo = {
	id: number,
	ref: string?,
	title: string?,
	text: string,
	created: number,
	level: number?,
	unitCount: number?,
	maxUnits: number?,
	unlimited: boolean?,
	attached: boolean?,
	full: boolean?,
	position: Vector3,
	kind: string,
}

local calls: { CallInfo } = {}
local attachedCall: CallInfo? = nil
local redrawDispatch: () -> () = function() end
local refreshMap: () -> () = function() end
local refreshDetails: () -> () = function() end

local function updateStatus()
	local c = attachedCall
	statusLabel.Text = if c then `Attached to: {c.title or c.text} ({c.ref or c.id})` else "Not attached to a call"
end

-- Queries tab --------------------------------------------------------------------------------------

local queries = tabFrames.Queries
local recordsCol = column(queries)
local dispatchCol = column(queries)
local subBar = Instance.new("Frame")
subBar.BackgroundTransparency = 1
subBar.Size = UDim2.new(1, 0, 0, 36)
subBar.Visible = false
subBar.Parent = queries
local subLayout = Instance.new("UIListLayout")
subLayout.FillDirection = Enum.FillDirection.Horizontal
subLayout.Padding = UDim.new(0, 4)
subLayout.Parent = subBar
local subShown = "Records"
local layoutQueries: () -> ()

local subButtons: { [string]: TextButton } = {}
for _, name in { "Records", "Dispatch" } do
	local b = UI.button(subBar, name, function()
		subShown = name
		layoutQueries()
	end)
	b.Size = UDim2.new(0.5, -2, 1, 0)
	subButtons[name] = b
end

function layoutQueries()
	local wide = panel.AbsoluteSize.X >= 640 and not UI.isCompact()
	subBar.Visible = not wide
	if wide then
		recordsCol.Position = UDim2.fromOffset(0, 0)
		recordsCol.Size = UDim2.new(0.5, -6, 1, 0)
		dispatchCol.Position = UDim2.new(0.5, 6, 0, 0)
		dispatchCol.Size = UDim2.new(0.5, -6, 1, 0)
		recordsCol.Visible = true
		dispatchCol.Visible = true
	else
		for name, b in subButtons do
			b.BackgroundColor3 = if name == subShown then UI.ACCENT else UI.DARK
		end
		recordsCol.Position = UDim2.fromOffset(0, 42)
		recordsCol.Size = UDim2.new(1, 0, 1, -42)
		dispatchCol.Position = UDim2.fromOffset(0, 42)
		dispatchCol.Size = UDim2.new(1, 0, 1, -42)
		recordsCol.Visible = subShown == "Records"
		dispatchCol.Visible = subShown == "Dispatch"
	end
end

-- Records (left) ---------------------------------------------------------------------------------------

local recordsTitle = UI.label(recordsCol, "Records", 16, UI.TEXT)
recordsTitle.Font = Enum.Font.GothamBold
local searchBox = UI.textbox(recordsCol, "Name, username, plate or callsign")
local searchButton: TextButton
local resultsBox: Frame
local detailBox: Frame

local function clearBox(f: Frame)
	for _, child in f:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function showLines(lines: { string }, plateLine: string?)
	clearBox(detailBox)
	for _, text in lines do
		local color = if string.find(text, "WARRANT") then Color3.fromRGB(255, 110, 100) else UI.TEXT
		line(detailBox, text, color, true)
	end
	local first = lines[1] or ""
	-- A plate result can lead to an impound order (the server checks the grounds and refuses without them)
	if string.sub(first, 1, 6) == "PLATE:" then
		local plate = string.match(first, "^PLATE:%s*(%S+)")
		if plate then
			UI.button(detailBox, "Order impound", function()
				towRequest:FireServer("impound", plate)
			end, UI.DARK)
		end
	end
	-- Warrant requests only appear after a granted person lookup (first line is NAME:)
	if string.sub(first, 1, 5) == "NAME:" and plateLine then
		local username = plateLine
		local refBox = UI.textbox(detailBox, "Incident ref (blank = your current call)")
		UI.button(detailBox, "Request warrant", function()
			local reply = boloCall("requestWarrant", username, refBox.Text)
			Toast.show(if reply and typeof(reply.text) == "string" then reply.text else "MDT offline. Try again.")
		end, UI.BAD)
	end
end

local function openResult(result: { [string]: any })
	local reply = if result.kind == "plate" then query("plate", result.key) else query("person", result.key)
	if not reply or typeof(reply.lines) ~= "table" then
		clearBox(detailBox)
		line(detailBox, "MDT offline. Try again.")
		return
	end
	local username = if typeof(result.label) == "string" then string.match(result.label, "%(@(.-)%)") else nil
	showLines(reply.lines :: { string }, username)
end

local function runSearch()
	clearBox(resultsBox)
	clearBox(detailBox)
	local reply = query("search", searchBox.Text)
	if not reply then
		line(resultsBox, "MDT offline. Try again.")
		return
	end
	if typeof(reply.text) == "string" and reply.text ~= "" then
		line(resultsBox, reply.text, UI.MUTED)
	end
	if typeof(reply.results) == "table" then
		for _, r in reply.results :: { any } do
			local b = UI.button(resultsBox, `{r.label}  ·  {r.sub}`, function()
				openResult(r)
			end, UI.DARK)
			b.TextXAlignment = Enum.TextXAlignment.Left
		end
	end
end

searchButton = UI.button(recordsCol, "Search", runSearch, UI.ACCENT)
resultsBox = boxAfter(recordsCol, searchButton)
detailBox = box(recordsCol)
detailBox.LayoutOrder = searchButton.LayoutOrder + 2
searchBox.FocusLost:Connect(function(enter)
	if enter then
		runSearch()
	end
end)

-- Dispatch (right) ---------------------------------------------------------------------------------------

local dispatchTitle = UI.label(dispatchCol, "Active 911 Calls", 16, UI.TEXT)
dispatchTitle.Font = Enum.Font.GothamBold
local callsBox = boxAfter(dispatchCol, dispatchTitle)
local detailsTitle = UI.label(dispatchCol, "Call Details", 16, UI.TEXT)
detailsTitle.Font = Enum.Font.GothamBold
detailsTitle.LayoutOrder = 100
local detailsBox = box(dispatchCol)
detailsBox.LayoutOrder = 101

local function ageText(created: number): string
	local seconds = math.max(0, math.floor(workspace:GetServerTimeNow() - created))
	return if seconds < 60 then `{seconds}s ago` else `{math.floor(seconds / 60)}m ago`
end

local ageLabels: { { label: TextLabel, call: CallInfo } } = {}

local function metaText(c: CallInfo): string
	local count = c.unitCount or 0
	local units = if c.unlimited then `{count} Units` else `{count}/{c.maxUnits or 6} Units`
	return `{units}  ·  {ageText(c.created)}`
end

local function sortedCalls(): { CallInfo }
	local list = table.clone(calls)
	table.sort(list, function(a, b)
		local la, lb = a.level or 2, b.level or 2
		if la ~= lb then
			return la < lb
		end
		return a.created > b.created -- newest first
	end)
	return list
end

function redrawDispatch()
	clearBox(callsBox)
	table.clear(ageLabels)
	local list = sortedCalls()
	if #list == 0 then
		line(callsBox, "No active calls.", UI.MUTED)
	end
	for _, c in list do
		local row = Instance.new("Frame")
		row.BackgroundColor3 = UI.DARK
		row.Size = UDim2.new(1, 0, 0, 0)
		row.AutomaticSize = Enum.AutomaticSize.Y
		row.Parent = callsBox
		UI.corner(row, 8)
		local rowPad = Instance.new("UIPadding")
		for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
			(rowPad :: any)[side] = UDim.new(0, 8)
		end
		rowPad.Parent = row
		local rowLayout = Instance.new("UIListLayout")
		rowLayout.Padding = UDim.new(0, 4)
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.Parent = row
		local head = UI.label(row, `{if (c.level or 2) == 1 then "P1 " else ""}{c.title or c.text}`, 15, UI.TEXT)
		head.Font = Enum.Font.GothamBold
		local meta = UI.label(row, metaText(c), 14)
		table.insert(ageLabels, { label = meta, call = c })
		if c.attached then
			UI.button(row, "Detach", function()
				dispatchAction:FireServer("unrespond", c.id)
			end, UI.BAD)
		elseif c.full then
			UI.button(row, "Full", function()
				Toast.show("That call is full.")
			end, UI.DARK)
		else
			UI.button(row, "Attach", function()
				dispatchAction:FireServer("respond", c.id)
			end, UI.ACCENT)
		end
	end
end

-- Details of the call I'm attached to (server sends them to attached units only)
local detailsKey = ""
local detailsData: { [string]: any }? = nil

local SERVICES = {
	{ "police", "Law Enforcement" },
	{ "fire", "Fire Department" },
	{ "medical", "Medical Service" },
	{ "tow", "Tow" }, -- law only; the server picks a wrecked or suspended-registration car near the call
}

local function drawDetails()
	clearBox(detailsBox)
	local c = attachedCall
	if not c then
		line(detailsBox, "Select a call to attach to it.", UI.MUTED)
		return
	end
	local d = detailsData
	if not d or d.id ~= c.id then
		line(detailsBox, "Loading...", UI.MUTED)
		return
	end
	line(detailsBox, `Initiator: {d.initiator}`)
	line(detailsBox, `Title: {d.title}`)
	line(detailsBox, `Information: {d.info}`)
	line(detailsBox, `Approximate location: {d.approxLocation}`)
	local header = UI.label(detailsBox, "Units on Call", 15, UI.TEXT)
	header.Font = Enum.Font.GothamBold
	for _, u in d.units :: { any } do
		line(detailsBox, `{u.callsign}  {u.name}`, UI.TEXT, true)
	end
	local reqHeader = UI.label(detailsBox, "Request Units", 15, UI.TEXT)
	reqHeader.Font = Enum.Font.GothamBold
	local requested = d.requested :: { [string]: boolean }
	for _, s in SERVICES do
		if s[1] == "tow" and not isLaw() then
			continue
		end
		local done = requested[s[1]] == true
		UI.button(detailsBox, if done then `{s[2]} (requested)` else s[2], function()
			if done then
				return
			end
			local reply = query("requestUnits", c.id, s[1])
			Toast.show(if reply and typeof(reply.text) == "string" then reply.text else "MDT offline. Try again.")
			detailsKey = ""
			refreshDetails()
		end, if done then UI.DARK else UI.PANEL)
	end
	UI.button(detailsBox, "On scene", function()
		dispatchAction:FireServer("status", "onscene")
	end)
	UI.button(detailsBox, "Clear call", function()
		dispatchAction:FireServer("clear", c.id)
	end)
end

function refreshDetails()
	local c = attachedCall
	local key = if c then `{c.id}:{c.unitCount or 0}` else ""
	if key == detailsKey and detailsKey ~= "" then
		return
	end
	detailsKey = key
	if not c then
		detailsData = nil
		drawDetails()
		return
	end
	if not detailsData or detailsData.id ~= c.id then
		detailsData = nil
		drawDetails()
	end
	local id = c.id
	task.spawn(function()
		local reply = query("details", id)
		if reply and reply.ok == true and attachedCall and attachedCall.id == id then
			detailsData = reply
			drawDetails()
		end
	end)
end

dispatchUpdate.OnClientEvent:Connect(function(list: unknown)
	if typeof(list) ~= "table" then
		return
	end
	calls = list :: { CallInfo }
	attachedCall = nil
	for _, c in calls do
		if c.attached == true then
			attachedCall = c
		end
	end
	updateStatus()
	if panel.Visible then
		redrawDispatch()
		refreshDetails()
		refreshMap()
	end
end)

-- Map tab ------------------------------------------------------------------------------------------------------

local mapTab = tabFrames.Map
local mapHolder = Instance.new("Frame")
mapHolder.AnchorPoint = Vector2.new(0.5, 0.5)
mapHolder.Position = UDim2.fromScale(0.5, 0.5)
mapHolder.BackgroundColor3 = Color3.fromRGB(70, 96, 58)
mapHolder.ClipsDescendants = true
mapHolder.Parent = mapTab
UI.corner(mapHolder, 8)
local mapStatic = Instance.new("Frame")
mapStatic.BackgroundTransparency = 1
mapStatic.Size = UDim2.fromScale(1, 1)
mapStatic.Parent = mapHolder
local mapMarkers = Instance.new("Frame")
mapMarkers.BackgroundTransparency = 1
mapMarkers.Size = UDim2.fromScale(1, 1)
mapMarkers.ZIndex = 10
mapMarkers.Parent = mapHolder
local mapNote = UI.label(mapTab, "The map is only drawn for the downtown map.", 14)
mapNote.Visible = false
local mapScale = 0
local drawnSize = Vector2.zero
local unitsCache: { any } = {}

local function mapFrame(parent: Instance, color: Color3, z: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Parent = parent
	return f
end

local function drawMapStatic()
	local space = mapTab.AbsoluteSize
	if space.X < 50 or space.Y < 50 or MapConfig.ACTIVE ~= "downtown" then
		return
	end
	local b = MapData.bounds
	local w, h = b.maxX - b.minX, b.maxZ - b.minZ
	local s = math.min(space.X / w, space.Y / h)
	if drawnSize == space then
		return
	end
	drawnSize = space
	mapScale = s
	mapHolder.Size = UDim2.fromOffset(w * s, h * s)
	clearBox(mapStatic)
	local function px(x: number, z: number): Vector2
		return Vector2.new((x - b.minX) * s, (z - b.minZ) * s)
	end
	local river = mapFrame(mapStatic, Color3.fromRGB(52, 96, 150), 1)
	local mid = px(0, (MapData.river.z0 + MapData.river.z1) / 2)
	river.Position = UDim2.fromOffset(mid.X, mid.Y)
	river.Size = UDim2.fromOffset(w * s, (MapData.river.z1 - MapData.river.z0) * s)
	for _, street in MapData.streets do
		local pts = street.pts
		for i = 1, #pts / 2 - 1 do
			local ax, az, bx, bz = pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
			local c = px((ax + bx) / 2, (az + bz) / 2)
			local seg = mapFrame(mapStatic, Color3.fromRGB(96, 100, 108), 2)
			seg.Position = UDim2.fromOffset(c.X, c.Y)
			seg.Size = UDim2.fromOffset(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) * s + 1, math.max(street.w * s, 2))
			seg.Rotation = math.deg(math.atan2(bz - az, bx - ax))
		end
	end
	for _, bd in MapData.buildings do
		if bd.floors > 0 then
			local c = px(bd.x, bd.z)
			local f = mapFrame(mapStatic, Color3.fromRGB(150, 140, 126), 3)
			f.Position = UDim2.fromOffset(c.X, c.Y)
			f.Size = UDim2.fromOffset(math.max(bd.w * s, 2), math.max(bd.d * s, 2))
		end
	end
end

function refreshMap()
	if currentTab ~= "Map" or MapConfig.ACTIVE ~= "downtown" then
		return
	end
	drawMapStatic()
	clearBox(mapMarkers)
	local b = MapData.bounds
	local function place(position: Vector3, color: Color3, size: number)
		local f = mapFrame(mapMarkers, color, 10)
		f.Position = UDim2.fromOffset((position.X - b.minX) * mapScale, (position.Z - b.minZ) * mapScale)
		f.Size = UDim2.fromOffset(size, size)
		UI.corner(f, size / 2)
	end
	for _, u in unitsCache do
		if typeof(u) == "table" and typeof(u.position) == "Vector3" then
			place(u.position, UI.ACCENT, 7)
		end
	end
	for _, c in calls do
		place(c.position, if c.attached then UI.GOOD else UI.BAD, 11)
	end
end
onTabShown.Map = function()
	mapNote.Visible = MapConfig.ACTIVE ~= "downtown"
	mapHolder.Visible = MapConfig.ACTIVE == "downtown"
	drawnSize = Vector2.zero
	local reply = query("units")
	unitsCache = if reply and typeof(reply.units) == "table" then reply.units :: { any } else {}
	refreshMap()
end
mapTab:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	if currentTab == "Map" and panel.Visible then
		refreshMap()
	end
end)

-- Bolos tab ---------------------------------------------------------------------------------------------------------

type BoloView = { id: number, kind: string, text: string, reason: string, issuer: string, minutesLeft: number, canCancel: boolean }

local boloTab = column(tabFrames.Bolos)
boloTab.Size = UDim2.fromScale(1, 1)
local boloOut: Frame
local boloKind = "plate"
local boloKindButtons: { [string]: TextButton } = {}

local function drawBolos(reply: { [string]: any }?)
	clearBox(boloOut)
	if not reply then
		line(boloOut, "MDT offline. Try again.")
		return
	end
	if typeof(reply.text) == "string" and reply.text ~= "" then
		line(boloOut, reply.text)
	end
	local list = reply.bolos
	if typeof(list) ~= "table" or #(list :: { any }) == 0 then
		line(boloOut, "No active BOLOs.", UI.MUTED)
		return
	end
	for _, bolo in list :: { BoloView } do
		line(boloOut, `BOLO #{bolo.id}: {bolo.text}`, WARN, true)
		line(boloOut, `  {bolo.reason} ({bolo.issuer}, {bolo.minutesLeft}m left)`, UI.MUTED)
		if bolo.canCancel then
			UI.button(boloOut, `Cancel BOLO #{bolo.id}`, function()
				drawBolos(boloCall("cancelBolo", bolo.id))
			end, UI.DARK)
		end
	end
end

local function pickBoloKind(kind: string)
	boloKind = kind
	for k, b in boloKindButtons do
		b.BackgroundColor3 = if k == kind then UI.ACCENT else UI.DARK
	end
end

local boloHeading = UI.label(boloTab, "BOLOs", 16, UI.TEXT)
boloHeading.Font = Enum.Font.GothamBold
local boloValue = UI.textbox(boloTab, "BOLO: plate (ABC-1234) or description")
local boloReason = UI.textbox(boloTab, "BOLO reason")
boloKindButtons.plate = UI.button(boloTab, "New BOLO: vehicle plate", function()
	pickBoloKind("plate")
end)
boloKindButtons.description = UI.button(boloTab, "New BOLO: description", function()
	pickBoloKind("description")
end)
local issueButton = UI.button(boloTab, "Issue BOLO", function()
	drawBolos(boloCall("createBolo", boloKind, boloValue.Text, boloReason.Text))
	boloValue.Text = ""
	boloReason.Text = ""
end, UI.ACCENT)
UI.button(boloTab, "BOLOs (list)", function()
	drawBolos(boloCall("list"))
end, UI.PANEL)
boloOut = boxAfter(boloTab, issueButton)
boloOut.LayoutOrder = 100000
pickBoloKind("plate")

-- Incident evidence (collected items only) with a BOLO button for any getaway plate
local evidenceHeading = UI.label(boloTab, "Incident evidence", 16, UI.TEXT)
evidenceHeading.Font = Enum.Font.GothamBold
evidenceHeading.LayoutOrder = 100001
local evidenceRef = UI.textbox(boloTab, "Incident ref for evidence (blank = your call)")
evidenceRef.LayoutOrder = 100002
local evidenceOut = box(boloTab)
evidenceOut.LayoutOrder = 100004
local evidenceButton = UI.button(boloTab, "Show evidence", function()
	clearBox(evidenceOut)
	local reply = boloCall("incidentEvidence", evidenceRef.Text)
	if not reply or typeof(reply.evidence) ~= "table" then
		line(evidenceOut, "MDT offline. Try again.")
		return
	end
	for _, text in reply.evidence :: { string } do
		line(evidenceOut, text, UI.TEXT, true)
	end
	local ref = reply.ref
	if typeof(reply.plates) == "table" and typeof(ref) == "string" then
		for _, plate in reply.plates :: { string } do
			UI.button(evidenceOut, `BOLO this plate ({plate})`, function()
				local result = boloCall("boloEvidencePlate", ref)
				Toast.show(if result and typeof(result.text) == "string" then result.text else "MDT offline. Try again.")
			end, UI.BAD)
		end
	end
end, UI.PANEL)
evidenceButton.LayoutOrder = 100003

onTabShown.Bolos = function()
	drawBolos(boloCall("list"))
end

-- Active Units tab ---------------------------------------------------------------------------------------------------------

local unitsCol = column(tabFrames["Active Units"])
unitsCol.Size = UDim2.fromScale(1, 1)
local unitsHeading = UI.label(unitsCol, "Active Units", 16, UI.TEXT)
unitsHeading.Font = Enum.Font.GothamBold
local unitsBox = boxAfter(unitsCol, unitsHeading)

local function refreshUnits()
	local reply = query("units")
	clearBox(unitsBox)
	if not reply or typeof(reply.units) ~= "table" then
		line(unitsBox, "MDT offline. Try again.")
		return
	end
	unitsCache = reply.units :: { any }
	if #unitsCache == 0 then
		line(unitsBox, "No units on duty.", UI.MUTED)
	end
	for _, u in unitsCache do
		local call = if u.call then ` · {u.call}` else ""
		line(unitsBox, `{u.callsign}  {u.name}  ({u.agency})  {u.status}{call}`, UI.TEXT, true)
	end
end
onTabShown["Active Units"] = refreshUnits

-- Open / close ------------------------------------------------------------------------------------------------------------------

local function layoutPanel()
	local space = gui.AbsoluteSize
	if space.X < 100 or space.Y < 100 then
		space = (workspace.CurrentCamera :: Camera).ViewportSize
	end
	panel.Size = UDim2.fromOffset(math.min(900, space.X - 16), math.min(600, space.Y - 16))
	layoutQueries()
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPanel)
UI.onCompactChanged(layoutPanel)
panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutQueries)
layoutPanel()

local function open(tab: string)
	panel.Visible = true
	layoutPanel()
	showTab(tab)
	redrawDispatch()
	detailsKey = ""
	refreshDetails()
	updateStatus()
end

local function toggle(tab: string)
	if panel.Visible and currentTab == tab then
		UI.closePanel(panel)
	else
		open(tab)
	end
end

-- C: the MDT on its dispatch / calls view (Queries tab; on a phone that is the Dispatch sub-tab)
local function toggleCalls()
	if panel.Visible and currentTab == "Queries" and (subShown == "Dispatch" or not subBar.Visible) then
		UI.closePanel(panel)
	else
		subShown = "Dispatch"
		open("Queries")
	end
end

local function lawOnFoot(): boolean
	return isLaw() and player.Character ~= nil
end

-- Menu: Role section. It also shows on the HUD while you have no call but there are open ones.
Actions.register({
	id = "mdt",
	label = function()
		if attachedCall == nil and #calls > 0 then
			return `MDT: {#calls} open`
		end
		return "MDT"
	end,
	key = "J",
	section = "role",
	order = 20,
	run = function()
		toggle(currentTab)
	end,
	available = lawOnFoot,
	context = function()
		if attachedCall == nil and #calls > 0 and not panel.Visible then
			return 30
		end
		return nil
	end,
})

-- Keybinds are listed in Shared/Controls.luau. J opens the MDT; C opens it on the dispatch view for law (others get the calls board).
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not player.Character or not isLaw() or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.J then
		toggle(currentTab)
	elseif input.KeyCode == Enum.KeyCode.C then
		toggleCalls()
	end
end)

-- Live ages, button visibility, and keeping lists current while open
task.spawn(function()
	local tick = 0
	while true do
		task.wait(1)
		tick += 1
		local law = isLaw()

		if not law and panel.Visible then
			panel.Visible = false
		end
		if panel.Visible then
			for _, entry in ageLabels do
				entry.label.Text = metaText(entry.call)
			end
			if tick % 5 == 0 then
				if currentTab == "Active Units" then
					task.spawn(refreshUnits)
				elseif currentTab == "Map" then
					task.spawn(onTabShown.Map)
				end
			end
		end
	end
end)
