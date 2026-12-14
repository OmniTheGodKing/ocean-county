--!strict
-- Help panel: keys for your current team and job, plus what your rights are as a civilian.
-- Open with F1, "?" (Shift + /), the Help button on the action bar, or fire the "Open" BindableEvent
-- under the "Help" ScreenGui (optionally with a tab name: "basics", "police", "fire", "jobs", "rights").
-- Keys come from Shared.Controls, so keep that file in sync with the controllers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Controls = require(Shared:WaitForChild("Controls"))
local Jobs = require(Shared:WaitForChild("Jobs"))
local TeamConfig = require(Shared:WaitForChild("TeamConfig"))
local UI = require(script.Parent:WaitForChild("UI"))

local player = Players.LocalPlayer
local gui = UI.screen("Help", 25)

local openEvent = Instance.new("BindableEvent")
openEvent.Name = "Open"
openEvent.Parent = gui

local panel, list, heading = UI.panel(gui, "Help", 440)

type TabId = "basics" | "police" | "fire" | "jobs" | "rights"

local TABS: { { id: TabId, label: string } } = {
	{ id = "basics", label = "Basics" },
	{ id = "police", label = "Police" },
	{ id = "fire", label = "Fire & EMS" },
	{ id = "jobs", label = "Civilian jobs" },
	{ id = "rights", label = "Your rights" },
}

local RIGHTS: { { title: string, body: string } } = {
	{
		title = "Showing ID",
		body = "You can say no when an officer asks for ID, unless they have a real reason. That means a traffic violation they saw, or a detention tied to a crime.",
	},
	{
		title = "Pulling over",
		body = "An officer can signal you to pull over any time. If they had no reason, you can drive off with no penalty.",
	},
	{
		title = "Wanted status",
		body = "Your wanted status is private. Other players can't see it.",
	},
	{
		title = "Camera tickets",
		body = "Camera tickets go to the car's owner.",
	},
}

local currentTab: TabId = "basics"
local render: () -> ()

local function context(): Controls.Context
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	local job = player:GetAttribute("Job")
	return {
		isLaw = config ~= nil and config.isLaw,
		isFireEms = config ~= nil and (config.id == "OCFD" or config.id == "OCEMS"),
		job = if typeof(job) == "string" then job else nil,
	}
end

local function keyLine(control: Controls.Control)
	local text = `<b>{control.key}</b>   {control.action}`
	if control.note then
		text ..= `\n<font color="#969eaf">{control.note}</font>`
	end
	local l = UI.label(list, text, 15, UI.TEXT)
	l.RichText = true
end

local function section(text: string)
	UI.label(list, text, 14, UI.ACCENT).Font = Enum.Font.GothamBold
end

local function drawTabs()
	local row = Instance.new("Frame")
	row.LayoutOrder = 0
	row.Size = UDim2.new(1, 0, 0, 0)
	row.AutomaticSize = Enum.AutomaticSize.Y
	row.BackgroundTransparency = 1
	row.Parent = list
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.CellSize = UDim2.new(0.5, -3, 0, if UI.isCompact() then 40 else 34)
	grid.Parent = row
	for index, tab in TABS do
		local b = Instance.new("TextButton")
		b.LayoutOrder = index
		b.BackgroundColor3 = if tab.id == currentTab then UI.ACCENT else UI.DARK
		b.Text = tab.label
		b.TextColor3 = UI.TEXT
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 14
		b.TextWrapped = true
		b.Parent = row
		UI.corner(b, 6)
		b.Activated:Connect(function()
			currentTab = tab.id
			render()
		end)
	end
end

local function drawKeys(tab: Controls.Tab, notYours: string?)
	if notYours then
		UI.label(list, notYours, 14, UI.MUTED)
	end
	for _, control in Controls.forTab(tab) do
		keyLine(control)
	end
end

function render()
	UI.clear(list)
	drawTabs()
	local ctx = context()

	if currentTab == "basics" then
		section("Everyone")
		for _, control in Controls.forTab("basics") do
			keyLine(control)
		end
		if UI.isCompact() then
			UI.label(list, "On a phone, tap Menu to find the same actions as buttons.", 14, UI.MUTED)
		end
		local mine: { Controls.Control } = {}
		for _, control in Controls.list do
			if Controls.appliesTo(control, ctx) and not table.find(Controls.tabsOf(control), "basics") then
				table.insert(mine, control)
			end
		end
		if #mine > 0 then
			section("For you right now")
			for _, control in mine do
				keyLine(control)
			end
		end
		section("Credits")
		-- Needed by the map data's license (ODbL): downtown's building footprints come from OpenStreetMap
		UI.label(list, "Map data © OpenStreetMap contributors (openstreetmap.org/copyright)", 14, UI.MUTED)
	elseif currentTab == "police" then
		drawKeys("police", if ctx.isLaw then nil else "These are for police. Join GPD, OCSO or CSHP with M.")
	elseif currentTab == "fire" then
		drawKeys("fire", if ctx.isFireEms then nil else "These are for Fire and EMS. Join OCFD or OCEMS with M.")
	elseif currentTab == "jobs" then
		UI.label(list, "Get a job at the Job Center, or in the phone (O). Every job works solo.", 14, UI.MUTED)
		drawKeys("jobs", nil)
		section("Jobs")
		for _, job in Jobs.list do
			local l = UI.label(list, `<b>{job.name}</b>\n<font color="#969eaf">{job.description}</font>`, 15, UI.TEXT)
			l.RichText = true
		end
	else
		for _, entry in RIGHTS do
			section(entry.title)
			UI.label(list, entry.body, 15, UI.TEXT)
		end
	end
end

local function open(tab: unknown?)
	for _, t in TABS do
		if t.id == tab then
			currentTab = t.id
		end
	end
	gui:SetAttribute("EverOpened", true) -- the onboarding checklist reads this
	render()
	panel.Visible = true
end

local function toggle()
	if panel.Visible then
		panel.Visible = false
	else
		open(nil)
	end
end

openEvent.Event:Connect(open)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.F1 then
		toggle()
	elseif input.KeyCode == Enum.KeyCode.Slash then
		-- "?" is Shift + /. Chat may swallow it (gameProcessed), so F1 is the sure one.
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then
			toggle()
		end
	end
end)

-- Refresh if your team or job changes while it's open
local function refreshIfOpen()
	if panel.Visible then
		render()
	end
end
player:GetPropertyChangedSignal("Team"):Connect(refreshIfOpen)
player:GetAttributeChangedSignal("Job"):Connect(refreshIfOpen)
UI.onCompactChanged(refreshIfOpen)

-- Button on the shared action bar
task.spawn(function()
	local dispatchGui = player:WaitForChild("PlayerGui"):WaitForChild("Dispatch", 30)
	local bar = dispatchGui and dispatchGui:WaitForChild("ActionBar", 30)
	if not bar then
		return
	end
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(100, 36)
	b.BackgroundColor3 = UI.PANEL
	b.Text = "Help (F1)"
	b.TextColor3 = UI.TEXT
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.LayoutOrder = 30
	b.Parent = bar
	UI.corner(b)
	b.Activated:Connect(toggle)
	while true do
		b.Visible = player.Character ~= nil
		task.wait(0.5)
	end
end)

heading.Text = "Help"
