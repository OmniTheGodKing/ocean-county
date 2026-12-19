--!strict
-- Top-right status card (cash, team, job, wanted), the Job Center menu,
-- the job waypoint, and hiding work prompts that aren't for your job.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))
local Jobs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Jobs"))
local UI = require(script.Parent:WaitForChild("UI"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local jobAction = remotes:WaitForChild("JobAction") :: RemoteEvent
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent
local privateStatus = remotes:WaitForChild("PrivateStatus") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("HUD", 5)

-- Status card ----------------------------------------------------------------------

local card = Instance.new("Frame")
card.AnchorPoint = Vector2.new(1, 0)
card.Position = UDim2.new(1, -16, 0.4, 0)
card.Size = UDim2.fromOffset(220, 0)
card.AutomaticSize = Enum.AutomaticSize.Y
card.BackgroundColor3 = UI.DARK
card.BackgroundTransparency = 0.2
card.Parent = gui
UI.corner(card)
local cardPad = Instance.new("UIPadding")
cardPad.PaddingTop = UDim.new(0, 10)
cardPad.PaddingBottom = UDim.new(0, 10)
cardPad.PaddingLeft = UDim.new(0, 12)
cardPad.PaddingRight = UDim.new(0, 12)
cardPad.Parent = card
local cardLayout = Instance.new("UIListLayout")
cardLayout.SortOrder = Enum.SortOrder.LayoutOrder
cardLayout.Parent = card

local cashLabel = UI.label(card, "$0", 22, Color3.fromRGB(120, 220, 130))
cashLabel.Font = Enum.Font.GothamBold
local teamLabel = UI.label(card, "", 13, UI.TEXT)
local rankLabel = UI.label(card, "", 13)
local trainingLabel = UI.label(card, "", 14, UI.MUTED)
local jobLabel = UI.label(card, "", 13)
local wantedLabel = UI.label(card, "", 14, Color3.fromRGB(255, 100, 90))
wantedLabel.Font = Enum.Font.GothamBold

-- On a phone the status card moves to the top right corner so it stays out of the way of
-- the vehicle HUD and the thumbstick / jump button areas
local function layoutCard()
	if UI.isCompact() then
		card.Position = UDim2.new(1, -8, 0, 4)
		card.Size = UDim2.fromOffset(180, 0)
	else
		card.Position = UDim2.new(1, -16, 0.4, 0)
		card.Size = UDim2.fromOffset(220, 0)
	end
end
layoutCard()
UI.onCompactChanged(layoutCard)

-- Job menu ------------------------------------------------------------------------

local jobMenu, jobList = UI.panel(gui, "Job Center", 420)

local function openJobs()
	UI.clear(jobList)
	local current = player:GetAttribute("Job")
	for _, job in Jobs.list do
		local per = if job.kind == "route" then "per stop" elseif job.kind == "tow" then "per tow" elseif job.kind == "mechanic" then "per repair, typical" elseif job.kind == "publicworks" then "per task, typical" else "per task"
		UI.label(jobList, `{job.description}  ({UI.money(job.pay)} {per})`, 12)
		UI.button(jobList, if current == job.id then `{job.name} (current)` else job.name, function()
			jobAction:FireServer("take", job.id)
			jobMenu.Visible = false
		end, if current == job.id then UI.QUIET_ON else UI.QUIET)
	end
	if current then
		UI.button(jobList, "Quit my job", function()
			jobAction:FireServer("quit")
			jobMenu.Visible = false
		end, UI.QUIET)
	end
	jobMenu.Visible = true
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

-- Quiet action bar -----------------------------------------------------------------------
-- The Dispatch bar's buttons are made by many scripts in red, blue and green. This recolours them from here
-- (labels, positions, keys and callbacks untouched): neutral dark, "on" states a lighter neutral, red kept for
-- 911 and Panic, and the accent only on the first visible button that asked for it. If the owning script sets a
-- new color later, that is read as its new request and re-mapped.

task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local requested: { [Instance]: Color3 } = InstanceMap() :: any
	local applied: { [Instance]: Color3 } = InstanceMap() :: any
	local hooked: { [Instance]: boolean } = InstanceMap() :: any
	local connections: { RBXScriptConnection } = {}

	local function keepsRed(b: TextButton): boolean
		return string.find(b.Text, "911", 1, true) ~= nil or string.find(b.Text, "Panic", 1, true) ~= nil
	end

	local function apply()
		local accentButton: TextButton? = nil
		for _, child in bar:GetChildren() do
			if child:IsA("TextButton") and child.Visible and requested[child] == UI.ACCENT then
				if not accentButton or child.LayoutOrder < accentButton.LayoutOrder then
					accentButton = child
				end
			end
		end
		for _, child in bar:GetChildren() do
			local ask = requested[child]
			if child:IsA("TextButton") and ask and not keepsRed(child) then
				local want = UI.quietColor(ask, child == accentButton)
				if child.BackgroundColor3 ~= want then
					applied[child] = want
					child.BackgroundColor3 = want
				end
			end
		end
	end

	local function hook(child: Instance)
		if not child:IsA("TextButton") or hooked[child] then
			return
		end
		hooked[child] = true
		requested[child] = child.BackgroundColor3
		table.insert(connections, child:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
			if child.BackgroundColor3 ~= applied[child] then
				requested[child] = child.BackgroundColor3
				apply()
			end
		end))
		table.insert(connections, child:GetPropertyChangedSignal("Visible"):Connect(apply))
		apply()
	end

	for _, child in bar:GetChildren() do
		hook(child)
	end
	table.insert(connections, bar.ChildAdded:Connect(hook))
	bar.Destroying:Once(function()
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
	end)
end)

-- Private status: only the server tells me if I'm wanted (nothing about it is replicated to others)
local myWanted: { untilTime: number, level: number, reason: string }? = nil
type Progress = {
	dutyHours: number?,
	nextRankHours: number?,
	nextRankAppointed: boolean,
	needsAcademy: boolean,
	needsFieldTraining: boolean,
	fieldTrainingInfo: string?,
}
local myProgress: Progress? = nil
privateStatus.OnClientEvent:Connect(function(status: unknown)
	myWanted = nil
	myProgress = nil
	if typeof(status) ~= "table" then
		return
	end
	local pr = (status :: { [string]: unknown }).progress
	if typeof(pr) == "table" then
		local p = pr :: { [string]: unknown }
		myProgress = {
			dutyHours = if typeof(p.dutyHours) == "number" then p.dutyHours else nil,
			nextRankHours = if typeof(p.nextRankHours) == "number" then p.nextRankHours else nil,
			nextRankAppointed = p.nextRankAppointed == true,
			needsAcademy = p.needsAcademy == true,
			needsFieldTraining = p.needsFieldTraining == true,
			fieldTrainingInfo = if typeof(p.fieldTrainingInfo) == "string" then p.fieldTrainingInfo else nil,
		}
	end
	local w = (status :: { [string]: unknown }).wanted
	if typeof(w) == "table" then
		local info = w :: { [string]: unknown }
		if typeof(info.untilTime) == "number" and typeof(info.level) == "number" then
			myWanted = {
				untilTime = info.untilTime,
				level = info.level,
				reason = if typeof(info.reason) == "string" then info.reason else "",
			}
		end
	end
end)

-- Refresh loop ------------------------------------------------------------------------

while true do
	local cash = (player:GetAttribute("Cash") :: number?) or 0
	cashLabel.Text = UI.money(cash)
	teamLabel.Text = if player.Team then player.Team.Name else "Choosing a side"

	local rank = player:GetAttribute("Rank")
	local progress = myProgress
	local duty = if progress then progress.dutyHours else nil
	local nextHours = if progress then progress.nextRankHours else nil
	if typeof(rank) == "string" and duty ~= nil then
		if nextHours == nil then
			rankLabel.Text = `{rank}  ·  {duty}h`
		elseif duty >= nextHours and progress and progress.nextRankAppointed then
			rankLabel.Text = `{rank}  ·  {duty}h  ·  next rank by appointment`
		else
			rankLabel.Text = `{rank}  ·  {duty}h / {nextHours}h`
		end
	else
		rankLabel.Text = ""
	end
	rankLabel.Visible = rankLabel.Text ~= ""
	local info = if progress then progress.fieldTrainingInfo else nil
	if progress and progress.needsAcademy then
		trainingLabel.Text = "Academy needed"
	elseif progress and progress.needsFieldTraining then
		trainingLabel.Text = if info ~= nil then `Field training: {info}` else "Field training"
	else
		trainingLabel.Text = ""
	end
	trainingLabel.Visible = trainingLabel.Text ~= ""
	local jobId = player:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	jobLabel.Text = if job then `Job: {job.name}` else ""
	jobLabel.Visible = job ~= nil

	local now = workspace:GetServerTimeNow()
	local wantedInfo = myWanted
	if wantedInfo and wantedInfo.untilTime > now then
		local left = math.ceil(wantedInfo.untilTime - now)
		local stars = string.rep("★", math.max(1, wantedInfo.level))
		wantedLabel.Text = `WANTED {stars}  {left // 60}:{string.format("%02d", left % 60)}`
		wantedLabel.Visible = true
	else
		wantedLabel.Visible = false
	end

	local target = player:GetAttribute("JobTarget")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if typeof(target) == "Vector3" and root and root:IsA("BasePart") then
		marker.Position = target + Vector3.new(0, 30, 0)
		markerGui.StudsOffsetWorldSpace = Vector3.new(0, -24, 0)
		local name = player:GetAttribute("JobTargetName") or "Stop"
		markerText.Text = `{name}  ·  {math.floor((target - root.Position).Magnitude)} studs`
		marker.Parent = workspace
	else
		marker.Parent = nil
	end

	card.Visible = player.Character ~= nil
	task.wait(0.25)
end
