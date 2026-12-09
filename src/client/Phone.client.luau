--!strict
-- Keybinds are listed in Shared/Controls.luau; keep it in sync.
-- Civilian phone (O, or the Phone button). One panel with apps: Bank, Mail, Fines, Vehicles, Jobs, 911, Status.
-- Everything here reuses existing remotes (VehicleAction, PayFines, TowRequest, JobAction, Call911 menu) plus the
-- Phone RemoteFunction for the inbox and recent money. The server decides every outcome; this only shows
-- the player's own private data (PrivateStatus) and sends requests.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))
local Jobs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Jobs"))
local UI = require(script.Parent:WaitForChild("UI"))
local KeysUI = require(script.Parent:WaitForChild("KeysUI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local phone = remotes:WaitForChild("Phone") :: RemoteFunction
local privateStatus = remotes:WaitForChild("PrivateStatus") :: RemoteEvent
local vehicleAction = remotes:WaitForChild("VehicleAction") :: RemoteEvent
local payFines = remotes:WaitForChild("PayFines") :: RemoteEvent
local towRequest = remotes:WaitForChild("TowRequest") :: RemoteEvent
local jobAction = remotes:WaitForChild("JobAction") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("Phone")
local panel, list, heading = UI.panel(gui, "Phone", 420)

-- Private status (sent only to me) ---------------------------------------------------
local myVehicles: { any } = {}
local towOpen = false
local mailUnread = 0
local myWanted: { untilTime: number, level: number, reason: string }? = nil
local myJail: { untilTime: number, reason: string }? = nil

local refreshBadge: () -> ()
local render: () -> ()

privateStatus.OnClientEvent:Connect(function(status: unknown)
	myWanted = nil
	myJail = nil
	myVehicles = {}
	towOpen = false
	mailUnread = 0
	if typeof(status) ~= "table" then
		refreshBadge()
		return
	end
	local s = status :: { [string]: unknown }
	if typeof(s.vehicles) == "table" then
		myVehicles = s.vehicles :: { any }
	end
	if typeof(s.tow) == "table" then
		towOpen = (s.tow :: { [string]: unknown }).open == true
	end
	if typeof(s.mailUnread) == "number" then
		mailUnread = s.mailUnread
	end
	if typeof(s.wanted) == "table" then
		local w = s.wanted :: { [string]: unknown }
		if typeof(w.untilTime) == "number" and typeof(w.level) == "number" then
			myWanted = { untilTime = w.untilTime, level = w.level, reason = if typeof(w.reason) == "string" then w.reason else "" }
		end
	end
	if typeof(s.jail) == "table" then
		local j = s.jail :: { [string]: unknown }
		if typeof(j.untilTime) == "number" then
			myJail = { untilTime = j.untilTime, reason = if typeof(j.reason) == "string" then j.reason else "" }
		end
	end
	refreshBadge()
	if panel.Visible then
		render()
	end
end)

-- Helpers -------------------------------------------------------------------------------

local function invoke(action: string, arg: string?): { [string]: any }?
	local ok, result = pcall(function()
		return phone:InvokeServer(action, arg)
	end)
	if ok and typeof(result) == "table" and (result :: any).ok == true then
		return result :: { [string]: any }
	end
	return nil
end

local function stamp(t: number): string
	return tostring(os.date("%m/%d %H:%M", t))
end

local function clock(untilTime: number): string
	local left = math.max(0, math.ceil(untilTime - workspace:GetServerTimeNow()))
	return `{left // 60}:{string.format("%02d", left % 60)}`
end

-- Views -----------------------------------------------------------------------------------

local view = "home"
local openMailId: string? = nil

local function go(name: string)
	view = name
	openMailId = nil
	render()
end

local function back()
	UI.button(list, "Back", function()
		go("home")
	end, UI.PANEL)
end

local function homeView()
	heading.Text = "Phone"
	UI.label(list, UI.money((player:GetAttribute("Cash") :: number?) or 0), 22, Color3.fromRGB(120, 220, 130)).Font = Enum.Font.GothamBold
	local mailText = if mailUnread > 0 then `Mail ({mailUnread} new)` else "Mail"
	local owed = 0
	for _, v in myVehicles do
		owed += tonumber(v.owed) or 0
	end
	UI.button(list, "Bank", function()
		go("bank")
	end)
	UI.button(list, mailText, function()
		go("mail")
	end, if mailUnread > 0 then UI.ACCENT else UI.DARK)
	UI.button(list, if owed > 0 then `Fines ({UI.money(owed)} owed)` else "Fines", function()
		go("fines")
	end, if owed > 0 then UI.BAD else UI.DARK)
	UI.button(list, "Vehicles", function()
		go("vehicles")
	end)
	UI.button(list, "Jobs", function()
		go("jobs")
	end)
	UI.button(list, "Help", function()
		local help = player:WaitForChild("PlayerGui"):FindFirstChild("Help")
		local ev = help and help:FindFirstChild("Open")
		panel.Visible = false
		if ev and ev:IsA("BindableEvent") then
			ev:Fire()
		end
	end)
	UI.button(list, "911", function()
		local menu = player:WaitForChild("PlayerGui"):FindFirstChild("Dispatch")
		local callMenu = if menu then menu:FindFirstChild("Call911Menu") else nil
		panel.Visible = false
		if callMenu and callMenu:IsA("GuiObject") then
			callMenu.Visible = true
		end
	end, UI.BAD)
	UI.button(list, "Status", function()
		go("status")
	end)
end

local function bankView()
	heading.Text = "Bank"
	local data = invoke("bank")
	if not data then
		UI.label(list, "Bank offline. Try again.", 14)
		back()
		return
	end
	UI.label(list, `Balance: {UI.money(tonumber(data.cash) or 0)}`, 20, UI.TEXT)
	UI.label(list, "Last 10 changes (this session)", 13)
	local entries = data.entries
	if typeof(entries) ~= "table" or #(entries :: { any }) == 0 then
		UI.label(list, "Nothing yet.", 14)
	else
		for _, e in entries :: { any } do
			local delta = tonumber(e.delta) or 0
			local reason = tostring(e.reason)
			if reason == "" then
				reason = "other"
			end
			local sign = if delta >= 0 then "+" else "-"
			UI.label(
				list,
				`{sign}{UI.money(math.abs(delta))}  {reason}  ·  {UI.money(tonumber(e.balance) or 0)}`,
				14,
				if delta >= 0 then Color3.fromRGB(120, 220, 130) else Color3.fromRGB(240, 130, 120)
			)
		end
	end
	back()
end

local function mailView()
	heading.Text = "Mail"
	local data = invoke(if openMailId then "read" else "mail", openMailId)
	if not data then
		UI.label(list, "Mail offline. Try again.", 14)
		back()
		return
	end
	local inbox: { any } = {}
	if typeof(data.mail) == "table" then
		inbox = data.mail :: { any }
	end
	mailUnread = tonumber(data.unread) or 0
	refreshBadge()
	if openMailId then
		for _, m in inbox do
			if m.id == openMailId then
				UI.label(list, tostring(m.subject), 17, UI.TEXT).Font = Enum.Font.GothamBold
				UI.label(list, `From {tostring(m.from)}  ·  {stamp(tonumber(m.t) or 0)}`, 13)
				UI.label(list, tostring(m.body), 15, UI.TEXT)
				UI.button(list, "Delete", function()
					invoke("delete", openMailId)
					openMailId = nil
					render()
				end, UI.BAD)
				break
			end
		end
		UI.button(list, "Inbox", function()
			openMailId = nil
			render()
		end, UI.PANEL)
		return
	end
	if #inbox == 0 then
		UI.label(list, "No mail.", 14)
	end
	for _, m in inbox do
		local id = tostring(m.id)
		UI.button(list, `{if m.read == true then "" else "● "}{tostring(m.subject)}  ·  {tostring(m.from)}  ·  {stamp(tonumber(m.t) or 0)}`, function()
			openMailId = id
			render()
		end, if m.read == true then UI.DARK else UI.ACCENT)
	end
	if mailUnread > 0 then
		UI.button(list, "Mark all read", function()
			invoke("readAll")
			render()
		end, UI.PANEL)
	end
	back()
end

local function finesView()
	heading.Text = "Fines"
	local owed = 0
	local any = false
	for _, v in myVehicles do
		local vOwed = tonumber(v.owed) or 0
		owed += vOwed
		if vOwed > 0 then
			any = true
			local unpaid = tonumber(v.unpaid) or 0
			local line = `{tostring(v.name)}  {tostring(v.plate)}  ·  {UI.money(vOwed)}`
			if unpaid > 0 then
				line ..= `  ·  {unpaid} camera fine(s)`
			end
			if vOwed > 0 and unpaid == 0 then
				line ..= "  ·  tow bill"
			end
			UI.label(list, line, 14, UI.BAD)
		end
	end
	if not any then
		UI.label(list, "No unpaid fines or bills.", 14)
	else
		UI.button(list, `Pay all ({UI.money(owed)})`, function()
			payFines:FireServer()
			panel.Visible = false
		end, UI.GOOD)
	end
	back()
end

local function vehiclesView()
	heading.Text = "Vehicles"
	if #myVehicles == 0 then
		UI.label(list, "No vehicles yet.", 14)
	end
	for _, v in myVehicles do
		local line = `{tostring(v.name)}  ·  {tostring(v.plate)}  ·  {string.upper(tostring(v.registration))}`
		local flagged = v.registration ~= "valid"
		if v.impounded == true then
			line ..= `  ·  IMPOUNDED ({UI.money(Economy.IMPOUND_FEE)} to release at the Impound Lot)`
			flagged = true
		elseif v.towedTo == "repair" then
			line ..= "  ·  at Greenville Auto Repair"
		end
		UI.label(list, line, 14, if flagged then UI.BAD else UI.TEXT)
		if typeof(v.type) == "string" and v.impounded ~= true then
			local vehicleType = v.type :: string
			UI.button(list, `Spawn {tostring(v.name)} (at a vehicle pad)`, function()
				vehicleAction:FireServer("spawn", vehicleType)
				panel.Visible = false
			end, UI.ACCENT)
		end
	end
	KeysUI.render(list, render)
	UI.button(list, "Despawn my vehicle", function()
		vehicleAction:FireServer("despawn")
		panel.Visible = false
	end, UI.BAD)
	if towOpen then
		UI.button(list, "Cancel tow request", function()
			towRequest:FireServer("cancel")
			panel.Visible = false
		end)
	else
		UI.button(list, `Request tow ({UI.money(Economy.TOW_REQUEST_PRICE)}, paid on delivery)`, function()
			towRequest:FireServer("request")
			panel.Visible = false
		end)
	end
	back()
end

local function jobsView()
	heading.Text = "Jobs"
	local current = player:GetAttribute("Job")
	local currentJob = if typeof(current) == "string" then Jobs.byId[current] else nil
	UI.label(list, if currentJob then `Current job: {currentJob.name}` else "No job right now.", 15, UI.TEXT)
	for _, job in Jobs.list do
		local per = if job.kind == "route" then "per stop" elseif job.kind == "tow" then "per tow" else "per task"
		UI.label(list, `{job.description}  ({UI.money(job.pay)} {per})`, 13)
		UI.button(list, if current == job.id then `{job.name} (current)` else job.name, function()
			jobAction:FireServer("take", job.id)
			go("home")
		end, if current == job.id then UI.GOOD else UI.DARK)
	end
	if currentJob then
		UI.button(list, "Quit job", function()
			jobAction:FireServer("quit")
			go("home")
		end, UI.BAD)
	end
	back()
end

local function statusView()
	heading.Text = "Status"
	local wanted = myWanted
	local jail = myJail
	local any = false
	if wanted and wanted.untilTime > workspace:GetServerTimeNow() then
		any = true
		UI.label(list, `WANTED {string.rep("★", math.max(1, wanted.level))}  ·  {clock(wanted.untilTime)} left`, 16, UI.BAD).Font = Enum.Font.GothamBold
		if wanted.reason ~= "" then
			UI.label(list, wanted.reason, 14)
		end
	end
	if jail and jail.untilTime > workspace:GetServerTimeNow() then
		any = true
		UI.label(list, `In custody  ·  {clock(jail.untilTime)} left`, 16, UI.TEXT).Font = Enum.Font.GothamBold
		if jail.reason ~= "" then
			UI.label(list, jail.reason, 14)
		end
	end
	if not any then
		UI.label(list, "You're in the clear: not wanted, not in jail.", 15, UI.TEXT)
	end
	back()
end

local views: { [string]: () -> () } = {
	home = homeView,
	bank = bankView,
	mail = mailView,
	fines = finesView,
	vehicles = vehiclesView,
	jobs = jobsView,
	status = statusView,
}

KeysUI.onChange(function()
	if panel.Visible and view == "vehicles" then
		render()
	end
end)

function render()
	UI.clear(list)
	local fn = views[view] or homeView
	fn()
end

-- Open / close ----------------------------------------------------------------------------

local function toggle()
	if panel.Visible then
		panel.Visible = false
		return
	end
	if not player.Character or player:GetAttribute("InCustody") == true then
		return
	end
	view = "home"
	openMailId = nil
	render()
	panel.Visible = true
end

-- Phone button lives in the Dispatch ActionBar (desktop row / phone Menu grid)
local button = Instance.new("TextButton")
button.Size = UDim2.fromOffset(100, 36)
button.BackgroundColor3 = UI.PANEL
button.Text = "Phone (O)"
button.TextColor3 = UI.TEXT
button.Font = Enum.Font.GothamMedium
button.TextSize = 14
button.LayoutOrder = 9
button.Visible = false
button.Parent = gui
UI.corner(button)
button.Activated:Connect(toggle)

function refreshBadge()
	button.Text = if mailUnread > 0 then `Phone ({mailUnread})` else "Phone (O)"
	button.BackgroundColor3 = if mailUnread > 0 then UI.ACCENT else UI.PANEL
end

task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if bar then
		button.Parent = bar
	end
	while true do
		button.Visible = player.Character ~= nil and player:GetAttribute("InCustody") ~= true
		task.wait(0.5)
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.O then
		toggle()
	end
end)

refreshBadge()
