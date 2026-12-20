--!strict
-- Academy quiz. An "Academy" row shows in the Menu until you pass your agency's academy.
-- One question at a time; answers are checked on the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Actions = require(script.Parent:WaitForChild("Actions"))
local UI = require(script.Parent:WaitForChild("UI"))

local academy = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Academy") :: RemoteFunction

local player = Players.LocalPlayer

-- Whether I still need the academy comes from my private status (not replicated to others)
local needsAcademy = false
;(ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PrivateStatus") :: RemoteEvent).OnClientEvent:Connect(function(status: unknown)
	needsAcademy = false
	if typeof(status) == "table" then
		local progress = (status :: { [string]: unknown }).progress
		if typeof(progress) == "table" then
			needsAcademy = (progress :: { [string]: unknown }).needsAcademy == true
		end
	end
end)

local gui = UI.screen("Academy", 20)
local panel, list, heading = UI.panel(gui, "Academy", 460)

type Question = { text: string, choices: { string } }

local questions: { Question } = {}
local answers: { number } = {}
local index = 1
local busy = false

local function showResult(result: any)
	UI.clear(list)
	heading.Text = "Academy results"
	if typeof(result) ~= "table" or result.error then
		UI.label(list, if typeof(result) == "table" then tostring(result.error) else "Something went wrong.", 15, UI.TEXT)
	elseif result.passed then
		UI.label(list, `Passed: {result.score} of {result.total}.`, 18, UI.GOOD)
		UI.label(list, "You're certified. Your next rank unlocks with duty time.", 14)
	else
		UI.label(list, `Not this time: {result.score} of {result.total} (need {result.needed}).`, 18, UI.BAD)
		UI.label(list, "You can try again in a minute.", 14)
	end
	UI.button(list, "Close", function()
		panel.Visible = false
	end, UI.ACCENT)
end

local function showQuestion()
	UI.clear(list)
	local q = questions[index]
	heading.Text = `Academy: question {index} of {#questions}`
	UI.label(list, q.text, 17, UI.TEXT)
	for i, choice in q.choices do
		UI.button(list, choice, function()
			if busy then
				return
			end
			answers[index] = i
			if index < #questions then
				index += 1
				showQuestion()
			else
				busy = true
				local ok, result = pcall(function()
					return academy:InvokeServer("submit", answers)
				end)
				busy = false
				showResult(if ok then result else { error = "Couldn't reach the server." })
			end
		end)
	end
end

local function open()
	if busy then
		return
	end
	panel.Visible = true
	UI.clear(list)
	heading.Text = "Academy"
	UI.label(list, "Answer the questions about your job. You need 80% to pass.", 15, UI.TEXT)
	UI.button(list, "Start", function()
		if busy then
			return
		end
		busy = true
		local ok, result = pcall(function()
			return academy:InvokeServer("start")
		end)
		busy = false
		if not ok or typeof(result) ~= "table" or result.error or typeof(result.questions) ~= "table" then
			showResult(if ok then result else { error = "Couldn't reach the server." })
			return
		end
		questions = result.questions
		answers = {}
		index = 1
		showQuestion()
	end, UI.ACCENT)
end

-- Menu: Help section, until you pass your agency's academy
Actions.register({
	id = "academy",
	label = "Academy",
	section = "help",
	order = 3,
	run = open,
	available = function()
		return player.Character ~= nil and needsAcademy
	end,
})

player:GetPropertyChangedSignal("Team"):Connect(function()
	panel.Visible = false
end)
