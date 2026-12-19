--!strict
-- First-join onboarding. The server says whether this player still needs it (PrivateStatus "tutorial").
-- Step 1: a welcome card to pick a path. Step 2: a small checklist (top right on desktop, top middle on
-- phones, collapsible) whose steps tick themselves by watching state the client already has: team, Job,
-- seat, which panels are open, the call waypoint, prompts you trigger, cash going up.
-- Ticks are remembered for this session only. Until the server has a remote for it (see TutorialService),
-- Picking a path and Dismiss/finishing are saved via the Tutorial remote; the server also marks it done after 30 minutes.
-- Keys mentioned here live in Shared.Controls.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local UI = require(script.Parent:WaitForChild("UI"))

local privateStatus = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PrivateStatus") :: RemoteEvent
local tutorialRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Tutorial") :: RemoteEvent

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local gui = UI.screen("Onboarding", 30)

local TASKS_NEEDED = 3

-- State -----------------------------------------------------------------------------

local tutorial: { done: boolean, path: string }? = nil
local chosenPath: string? = nil
local dismissed = false -- hidden for this session (X on the welcome card, or Dismiss on the checklist)
local progressPresent = false
local needsAcademy = false
local sawNeedsAcademy = false
local taskCount = 0
local lastCash: number? = nil
local ticked: { [string]: boolean } = {}
local promptsUsed: { [string]: boolean } = {}

privateStatus.OnClientEvent:Connect(function(status: unknown)
	progressPresent = false
	needsAcademy = false
	if typeof(status) ~= "table" then
		return
	end
	local sections = status :: { [string]: unknown }
	local t = sections.tutorial
	if typeof(t) == "table" then
		local info = t :: { [string]: unknown }
		local savedPath = if typeof(info.path) == "string" then info.path else ""
		tutorial = { done = info.done == true, path = savedPath }
		if chosenPath == nil and savedPath ~= "" then
			chosenPath = savedPath
		end
	end
	local progress = sections.progress
	if typeof(progress) == "table" then
		progressPresent = true
		needsAcademy = (progress :: { [string]: unknown }).needsAcademy == true
		if needsAcademy then
			sawNeedsAcademy = true
		end
	end
end)

player:GetPropertyChangedSignal("Team"):Connect(function()
	sawNeedsAcademy = false -- a different agency has its own academy
end)

player:GetAttributeChangedSignal("Cash"):Connect(function()
	local cash = player:GetAttribute("Cash")
	if typeof(cash) ~= "number" then
		return
	end
	local before = lastCash
	lastCash = cash
	-- A task paid out: cash went up while working a job, and it wasn't the small base paycheck
	if before and cash > before and player:GetAttribute("Job") ~= nil and cash - before ~= Economy.PAYCHECKS.Civilian then
		taskCount += 1
	end
end)
do
	local cash = player:GetAttribute("Cash")
	if typeof(cash) == "number" then
		lastCash = cash
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who == player then
		promptsUsed[prompt.ActionText] = true
	end
end)

-- Detectors ----------------------------------------------------------------------------

local function teamConfig(): TeamConfig.TeamConfig?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then TeamConfig.byId[id] else nil
end

local function currentVehicle(): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local model = seat and seat.Parent
	if model and model:IsA("Model") and CollectionService:HasTag(model, "OCVehicle") then
		return model
	end
	return nil
end

-- Is one of this ScreenGui's panels (UI.panel frames have a Close button) showing right now?
local function panelOpen(guiName: string): boolean
	local g = playerGui:FindFirstChild(guiName)
	if g then
		for _, child in g:GetChildren() do
			if child:IsA("Frame") and child:FindFirstChild("Close") and child.Visible then
				return true
			end
		end
	end
	return false
end

local function inLawTeam(): boolean
	local config = teamConfig()
	return config ~= nil and config.isLaw
end

local function inFireEms(): boolean
	local config = teamConfig()
	return config ~= nil and (config.id == "OCFD" or config.id == "OCEMS")
end

local function academyPassed(): boolean
	return sawNeedsAcademy and progressPresent and not needsAcademy
end

local function respondingToCall(): boolean
	return workspace:FindFirstChild("CallWaypoint") ~= nil -- the client-only marker DispatchController shows
end

local function inAnyCar(): boolean
	return currentVehicle() ~= nil
end

local function inPatrolCar(): boolean
	local car = currentVehicle()
	return car ~= nil and car:GetAttribute("Police") == true
end

local function helpOpened(): boolean
	local help = playerGui:FindFirstChild("Help")
	return help ~= nil and help:GetAttribute("EverOpened") == true
end

-- Steps -----------------------------------------------------------------------------------

type Step = { id: string, text: () -> string, test: () -> boolean }

local function step(id: string, text: string, test: () -> boolean): Step
	return { id = id, text = function()
		return text
	end, test = test }
end

local PATHS: { [string]: { title: string, steps: { Step } } } = {
	police = {
		title = "Police",
		steps = {
			step("p_join", "Join an agency (M)", inLawTeam),
			step("p_academy", "Take the academy", academyPassed),
			step("p_patrol", "Drive a patrol car (V)", inPatrolCar),
			step("p_call", "Answer a call (C)", respondingToCall),
			step("p_radio", "Try the radio (R)", function()
				return panelOpen("Radio")
			end),
		},
	},
	fire = {
		title = "Fire & EMS",
		steps = {
			step("f_join", "Join OCFD or OCEMS (M)", inFireEms),
			step("f_academy", "Take the academy", academyPassed),
			step("f_call", "Respond to a call (C)", respondingToCall),
			step("f_work", "Treat a patient or put out a fire", function()
				return promptsUsed.Treat == true or promptsUsed.Extinguish == true or promptsUsed.Rescue == true
			end),
		},
	},
	civilian = {
		title = "Civilian job",
		steps = {
			step("c_job", "Get a job (Job Center or phone)", function()
				return player:GetAttribute("Job") ~= nil
			end),
			{
				id = "c_tasks",
				text = function()
					return `Finish {TASKS_NEEDED} tasks ({math.min(taskCount, TASKS_NEEDED)}/{TASKS_NEEDED})`
				end,
				test = function()
					return taskCount >= TASKS_NEEDED
				end,
			},
			step("c_phone", "Open the phone (O)", function()
				return panelOpen("Phone")
			end),
			step("c_car", "Get your car at Greenville Motors", inAnyCar),
		},
	},
	explore = {
		title = "Explore",
		steps = {
			step("e_phone", "Open the phone (O)", function()
				return panelOpen("Phone")
			end),
			step("e_help", "Open Help (F1)", helpOpened),
			step("e_car", "Get a vehicle from your fleet officer", inAnyCar),
		},
	},
}

-- Welcome card -------------------------------------------------------------------------------

local welcome, welcomeList = UI.panel(gui, "Welcome to Ocean County", 420)
local welcomeWanted = false

local function choosePath(id: string)
	chosenPath = id
	tutorialRemote:FireServer("path", id)
end

UI.label(welcomeList, "Pick a path to get started. You can switch any time.", 15, UI.TEXT)
for _, option in {
	{ "police", "Police", "GPD, OCSO or CSHP" },
	{ "fire", "Fire & EMS", "OCFD or OCEMS" },
	{ "civilian", "Civilian job", "Work, earn, buy cars" },
	{ "explore", "Just explore", "No steps, look around" },
} do
	local b = UI.button(welcomeList, `{option[2]}\n{option[3]}`, function()
		choosePath(option[1])
	end, UI.PANEL)
	b.Size = UDim2.new(1, 0, 0, 56)
end

-- Closing the card with X skips the whole tutorial for this session
welcome:GetPropertyChangedSignal("Visible"):Connect(function()
	if not welcome.Visible and welcomeWanted then
		welcomeWanted = false
		dismissed = true
	end
end)

-- Checklist widget -------------------------------------------------------------------------------

local card = Instance.new("Frame")
card.Name = "Checklist"
card.Size = UDim2.fromOffset(240, 0)
card.AutomaticSize = Enum.AutomaticSize.Y
card.BackgroundColor3 = UI.DARK
card.BackgroundTransparency = 0.1
card.Visible = false
card.Parent = gui
UI.corner(card, 10)
UI.fitWidth(card, 12)

local cardPad = Instance.new("UIPadding")
for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
	(cardPad :: any)[side] = UDim.new(0, 10)
end
cardPad.Parent = card

local cardLayout = Instance.new("UIListLayout")
cardLayout.Padding = UDim.new(0, 6)
cardLayout.SortOrder = Enum.SortOrder.LayoutOrder
cardLayout.Parent = card

local header = Instance.new("Frame")
header.LayoutOrder = 0
header.Size = UDim2.new(1, 0, 0, 34)
header.BackgroundTransparency = 1
header.Parent = card

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -44, 1, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.TextColor3 = UI.TEXT
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 15
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
titleLabel.Parent = header

local collapseButton = Instance.new("TextButton")
collapseButton.AnchorPoint = Vector2.new(1, 0)
collapseButton.Position = UDim2.new(1, 0, 0, 0)
collapseButton.Size = UDim2.fromOffset(40, 34)
collapseButton.BackgroundColor3 = UI.PANEL
collapseButton.Text = "-"
collapseButton.TextColor3 = UI.TEXT
collapseButton.Font = Enum.Font.GothamBold
collapseButton.TextSize = 18
collapseButton.Parent = header
UI.corner(collapseButton, 6)

local body = Instance.new("Frame")
body.LayoutOrder = 1
body.Size = UDim2.new(1, 0, 0, 0)
body.AutomaticSize = Enum.AutomaticSize.Y
body.BackgroundTransparency = 1
body.Parent = card
local bodyLayout = Instance.new("UIListLayout")
bodyLayout.Padding = UDim.new(0, 4)
bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
bodyLayout.Parent = body

local collapsed = false
collapseButton.Activated:Connect(function()
	collapsed = not collapsed
	body.Visible = not collapsed
	collapseButton.Text = if collapsed then "+" else "-"
end)

local function layoutCard()
	if UI.isCompact() then
		card.AnchorPoint = Vector2.new(0.5, 0)
		card.Position = UDim2.new(0.5, 0, 0, 56)
	else
		card.AnchorPoint = Vector2.new(0, 0) -- left, since cash and the mic sit on the right
		card.Position = UDim2.new(0, 16, 0.12, 0)
	end
end
layoutCard()
UI.onCompactChanged(layoutCard)

local builtFor: string? = nil
local rows: { TextLabel } = {}
local doneAt: number? = nil

local function buildRows(pathId: string)
	UI.clear(body)
	rows = {}
	builtFor = pathId
	doneAt = nil
	for _, s in PATHS[pathId].steps do
		table.insert(rows, UI.label(body, s.text(), 15, UI.MUTED))
	end
	UI.button(body, "Dismiss", function()
		dismissed = true
		tutorialRemote:FireServer("done")
	end, UI.PANEL)
end

local function updateRows(pathId: string)
	local def = PATHS[pathId]
	local count = 0
	for i, s in def.steps do
		if not ticked[s.id] and s.test() then
			ticked[s.id] = true
		end
		local done = ticked[s.id] == true
		if done then
			count += 1
		end
		local row = rows[i]
		row.Text = `{if done then "[x]" else "[ ]"} {s.text()}`
		row.TextColor3 = if done then Color3.fromRGB(120, 220, 130) else UI.TEXT
	end
	titleLabel.Text = if count == #def.steps then `{def.title}: all done` else `{def.title}  {count}/{#def.steps}`
	if count == #def.steps then
		local now = os.clock()
		if not doneAt then
			doneAt = now
		elseif now - doneAt > 8 and not dismissed then
			dismissed = true -- finished: tuck it away
			tutorialRemote:FireServer("done")
		end
	end
end

-- Show / hide ---------------------------------------------------------------------------------------

task.spawn(function()
	while true do
		local t = tutorial
		local active = t ~= nil and not t.done and not dismissed and player.Character ~= nil and player:GetAttribute("InCustody") ~= true
		-- They already picked a team in the Jobs menu, so the checklist follows it instead of asking again
		if active and chosenPath == nil and player.Team ~= nil then
			choosePath(if inLawTeam() then "police" elseif inFireEms() then "fire" else "civilian")
		end
		local path = chosenPath
		local wantWelcome = active and path == nil
		if wantWelcome ~= welcome.Visible then
			welcomeWanted = wantWelcome
			welcome.Visible = wantWelcome
		end
		local wantCard = active and path ~= nil and PATHS[path] ~= nil
		card.Visible = wantCard
		if wantCard and path then
			if builtFor ~= path then
				buildRows(path)
			end
			updateRows(path)
		end
		task.wait(0.5)
	end
end)
