--!strict
-- The Menu (hub), opened with M or the Menu chip. One panel, three sections: Role, You, Help. Every row comes
-- from the action registry. A row shows its label, its key (keyboard players) and, if it can't be used now,
-- why. Choosing a row closes the Menu and runs it. "You" starts with rank, hours and training; Help ends with
-- the onboarding checklist.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Jobs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Jobs"))
local Actions = require(script.Parent:WaitForChild("Actions"))
local Icons = require(script.Parent:WaitForChild("Icons"))
local OnboardingState = require(script.Parent:WaitForChild("OnboardingState"))
local PrivateState = require(script.Parent:WaitForChild("PrivateState"))
local UI = require(script.Parent:WaitForChild("UI"))

local player = Players.LocalPlayer

local HudHub = {}

local SECTION_TITLES = { role = "Role", you = "You", help = "Help" }
local SECTIONS: { "role" | "you" | "help" } = { "role", "you", "help" }

-- Rank, hours and training: what used to crowd the status card
local function youLines(): { string }
	local lines: { string } = {}
	local team = player.Team
	local jobId = player:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	table.insert(lines, if team then team.Name else "Choosing a side")
	if job then
		table.insert(lines, `Job: {job.name}`)
	end
	local rank = player:GetAttribute("Rank")
	local progress = PrivateState.progress()
	local duty = if progress then progress.dutyHours else nil
	local nextHours = if progress then progress.nextRankHours else nil
	if typeof(rank) == "string" and duty ~= nil then
		if nextHours == nil then
			table.insert(lines, `{rank}  ·  {duty}h on duty`)
		elseif progress and duty >= nextHours and progress.nextRankAppointed then
			table.insert(lines, `{rank}  ·  {duty}h  ·  next rank by appointment`)
		else
			table.insert(lines, `{rank}  ·  {duty}h / {nextHours}h`)
		end
	end
	if progress and progress.needsAcademy then
		table.insert(lines, "Academy needed")
	elseif progress and progress.needsFieldTraining then
		local info = progress.fieldTrainingInfo
		table.insert(lines, if info ~= nil then `Field training: {info}` else "Field training")
	end
	return lines
end

type Row = { action: Actions.Action, label: string, reason: string?, active: boolean }

local function collect(): { [string]: { Row } }
	local bySection: { [string]: { Row } } = { role = {}, you = {}, help = {} }
	for _, action in Actions.list() do
		if Actions.isAvailable(action) then
			table.insert(bySection[action.section], {
				action = action,
				label = Actions.labelOf(action),
				reason = Actions.blockedReason(action),
				active = Actions.isActive(action),
			})
		end
	end
	return bySection
end

-- Text that changes when the Menu needs redrawing
local function signature(bySection: { [string]: { Row } }): string
	local parts: { string } = {}
	for _, key in SECTIONS do
		for _, row in bySection[key] do
			table.insert(parts, `{row.action.id}|{row.label}|{row.reason or ""}|{row.active}|{row.action.danger == true}`)
		end
	end
	table.insert(parts, table.concat(youLines(), ";"))
	local checklist = OnboardingState.get()
	if checklist then
		for _, r in checklist.rows do
			table.insert(parts, `{r.text}{r.done}`)
		end
	end
	return table.concat(parts, "\n")
end

function HudHub.new(parent: Instance): { panel: Frame, refresh: () -> (), toggle: () -> (), close: () -> () }
	local panel, list = UI.panel(parent, "Menu", 440)
	panel.Name = "HubPanel"
	local lastSignature = ""

	local function row(section: Frame, data: Row)
		local action = data.action
		local blocked = data.reason ~= nil
		local b = Instance.new("TextButton")
		b.LayoutOrder = action.order
		b.Size = UDim2.new(1, 0, 0, if data.reason then 60 else UI.TOUCH_MIN)
		b.BackgroundColor3 = if action.danger then UI.BAD elseif data.active then UI.QUIET_ON else UI.QUIET
		b.AutoButtonColor = not blocked
		b.RichText = true
		b.Font = UI.FONT_BOLD
		b.TextSize = UI.SIZE.action
		b.TextColor3 = if blocked then UI.MUTED else UI.TEXT
		b.TextXAlignment = Enum.TextXAlignment.Left
		b.TextWrapped = true
		local text = data.label .. (if data.active then "  ·  ON" else "")
		if data.reason then
			text ..= `\n<font size="14" color="#96a2b6">{data.reason}</font>`
		end
		b.Text = text
		b.Parent = section
		UI.corner(b, UI.RADIUS.control)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, if action.icon then 44 else 14)
		pad.PaddingRight = UDim.new(0, 64)
		pad.Parent = b
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = if data.active then UI.EDGE else UI.HAIR
		stroke.Transparency = if data.active then 0 else 0.86
		stroke.Thickness = if data.active then 2 else 1
		stroke.Parent = b
		if action.icon then
			local made = Icons.make(action.icon, b, 20, if blocked then UI.MUTED else UI.TEXT)
			made.holder.AnchorPoint = Vector2.new(0, 0.5)
			made.holder.Position = UDim2.new(0, 14, 0.5, 0)
			if action.icon == "mic" then
				made.setSlash(not data.active)
			end
		end
		if action.key then
			local chip = UI.keyChip(b, action.key)
			chip.AnchorPoint = Vector2.new(1, 0.5)
			chip.Position = UDim2.new(1, -8, 0.5, 0)
		end
		b.Activated:Connect(function()
			if blocked then
				return
			end
			UI.closePanel(panel) -- first, so a panel the action opens isn't closed again
			Actions.run(action)
		end)
	end

	local function rebuild(bySection: { [string]: { Row } })
		UI.clear(list)
		local index = 0
		for _, key in SECTIONS do
			local rows = bySection[key]
			local lines: { string } = if key == "you" then youLines() else {}
			local checklist = if key == "help" then OnboardingState.get() else nil
			if #rows == 0 and #lines == 0 and not checklist then
				continue
			end
			index += 1
			local title = UI.label(list, string.upper(SECTION_TITLES[key]), UI.SIZE.body, UI.SAND)
			title.Font = UI.FONT_BOLD
			title.LayoutOrder = index * 100
			local holder = Instance.new("Frame")
			holder.LayoutOrder = index * 100 + 1
			holder.Size = UDim2.new(1, 0, 0, 0)
			holder.AutomaticSize = Enum.AutomaticSize.Y
			holder.BackgroundTransparency = 1
			holder.Parent = list
			local layout = Instance.new("UIListLayout")
			layout.Padding = UDim.new(0, 4)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			layout.Parent = holder
			for i, line in lines do
				local l = UI.label(holder, line, UI.SIZE.body, if i == 1 then UI.TEXT else UI.MUTED)
				l.LayoutOrder = -100 + i
			end
			for _, data in rows do
				row(holder, data)
			end
			if checklist then
				local heading = UI.label(holder, `Checklist: {checklist.title}`, UI.SIZE.body, UI.TEXT)
				heading.LayoutOrder = 900
				for i, r in checklist.rows do
					local l = UI.label(holder, `{if r.done then "[x]" else "[ ]"} {r.text}`, UI.SIZE.body, if r.done then UI.GOOD else UI.TEXT)
					l.LayoutOrder = 900 + i
				end
				local dismissButton = UI.button(holder, "Hide the checklist", function()
					OnboardingState.dismiss()
				end, UI.PANEL)
				dismissButton.LayoutOrder = 999
			end
		end
	end

	local function refresh()
		if not panel.Visible then
			return
		end
		local bySection = collect()
		local sig = signature(bySection)
		if sig ~= lastSignature then
			lastSignature = sig
			rebuild(bySection)
		end
	end

	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		lastSignature = ""
		refresh()
	end)

	return {
		panel = panel,
		refresh = refresh,
		toggle = function()
			if panel.Visible then
				UI.closePanel(panel)
			else
				UI.openPanel(panel)
			end
		end,
		close = function()
			UI.closePanel(panel)
		end,
	}
end

return HudHub
