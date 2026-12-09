--!strict
-- Academy: a short quiz per agency (blueprint 10.5). Pass with 80% to earn the "academy" cert,
-- which unlocks the second rank, plus Ranks.ACADEMY_XP.
-- Questions and answers stay on the server; the client only ever sees the question text and choices.
--
-- Remote: Academy (RemoteFunction)
--   ("start")            -> { questions = { { text, choices } } } or { error = string }
--   ("submit", {1,3,..}) -> { passed, score, total, needed } or { error = string }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local Ranks = require(ReplicatedStorage.Shared.Ranks)

type Question = { text: string, choices: { string }, answer: number }

local QUESTIONS_PER_TEST = 8
local PASS_RATIO = 0.8
local RETAKE_COOLDOWN = 60

local AcademyService = {}

-- Everyone in an emergency role gets these
local common: { Question } = {
	{ text = "Which key opens the radio?", choices = { "R", "M", "V", "B" }, answer = 1 },
	{ text = "Which key opens the calls board?", choices = { "N", "C", "J", "P" }, answer = 2 },
	{ text = "A call marked P1 is...", choices = { "Routine", "Urgent", "An emergency", "Already closed" }, answer = 3 },
	{ text = "Before clearing a call on the board you must...", choices = { "Be a sergeant", "Respond to it", "Wait 10 minutes", "Call 911" }, answer = 2 },
	{ text = "Driving into people for no roleplay reason is called...", choices = { "VDM", "Code 4", "10-8", "Mutual aid" }, answer = 1 },
	{ text = "Attacking someone with no roleplay reason is called...", choices = { "Fail-RP", "RDM", "Panic", "Booking" }, answer = 2 },
	{ text = "The radio preset '10-8' means...", choices = { "Unavailable", "On scene", "Available for calls", "Need backup" }, answer = 3 },
	{ text = "Which channel do all agencies share?", choices = { "GPD Dispatch", "Fire Ops", "Countywide", "SBI" }, answer = 3 },
	{ text = "When you arrive at a call you should mark yourself...", choices = { "Transporting", "On scene", "Unavailable", "Nothing" }, answer = 2 },
	{ text = "Emergency vehicles spawn at...", choices = { "Any road", "Your agency's vehicle pads", "The dealership", "The beach" }, answer = 2 },
}

local law: { Question } = {
	{ text = "Which key opens the MDT for plate and name lookups?", choices = { "J", "C", "R", "H" }, answer = 1 },
	{ text = "A suspect must be ___ before you can book them.", choices = { "Tased", "Cuffed", "Wanted", "In a car" }, answer = 2 },
	{ text = "Where do you book a suspect?", choices = { "Anywhere", "A booking area", "The bank", "The hospital" }, answer = 2 },
	{ text = "Can you cuff another officer?", choices = { "Yes", "Only sergeants can", "No", "Only at night" }, answer = 3 },
	{ text = "Which key writes a ticket for the person next to you?", choices = { "T", "F", "L", "M" }, answer = 1 },
	{ text = "The panic button (P) is for...", choices = { "Officer needs help now", "Ending your shift", "Calling a tow", "Opening the MDT" }, answer = 1 },
	{ text = "Use of force should match...", choices = { "Your rank", "The actual threat", "The suspect's car", "Your mood" }, answer = 2 },
}

local fire: { Question } = {
	{ text = "How do you put out a flame?", choices = { "Drive over it", "Hold F near it", "Call 911", "Wait for rain" }, answer = 2 },
	{ text = "A structure fire is usually priority...", choices = { "P1", "P2", "P3", "None" }, answer = 1 },
	{ text = "Fire crews can also revive downed players.", choices = { "True", "False" }, answer = 1 },
	{ text = "Who gets credit for a fire?", choices = { "Only the first one there", "Everyone who put out a flame", "Nobody", "Only the chief" }, answer = 2 },
}

local ems: { Question } = {
	{ text = "How long does a downed player have before bleeding out?", choices = { "10 seconds", "60 seconds", "10 minutes", "Forever" }, answer = 2 },
	{ text = "How do you revive someone?", choices = { "Hold F on them", "Press P", "Cuff them", "Use the MDT" }, answer = 1 },
	{ text = "A 'Person down' call is priority...", choices = { "P3", "P2", "P1", "None" }, answer = 3 },
	{ text = "Transporting a patient, set your status to...", choices = { "On scene", "Transporting", "Available", "Unavailable" }, answer = 2 },
}

local LAW_TEAMS = { GPD = true, OCSO = true, CSHP = true, SBI = true }

local function bankFor(teamId: string): { Question }
	local bank = table.clone(common)
	local extra: { Question } = if LAW_TEAMS[teamId] then law elseif teamId == "OCFD" then fire elseif teamId == "OCEMS" then ems else {}
	for _, q in extra do
		table.insert(bank, q)
	end
	return bank
end

-- Active test per player: which questions they got, in order
local active: { [Player]: { teamId: string, questions: { Question } } } = {}

local function teamIdOf(player: Player): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

local function start(player: Player): any
	local teamId = teamIdOf(player)
	if not teamId or not Ranks.ladders[teamId] then
		return { error = "Join an emergency agency first." }
	end
	if ProgressionService.hasCert(player, teamId, "academy") then
		return { error = "You've already passed this academy." }
	end
	local ready, wait = RateLimit.cooldown(player, "AcademyStart", RETAKE_COOLDOWN)
	if not ready then
		return { error = `You can retake the academy in {math.ceil(wait)}s.` }
	end
	local bank = bankFor(teamId)
	-- Shuffle and take the first N
	for i = #bank, 2, -1 do
		local j = math.random(1, i)
		bank[i], bank[j] = bank[j], bank[i]
	end
	local picked = {}
	for i = 1, math.min(QUESTIONS_PER_TEST, #bank) do
		picked[i] = bank[i]
	end
	active[player] = { teamId = teamId, questions = picked }
	local out = {}
	for i, q in picked do
		out[i] = { text = q.text, choices = q.choices }
	end
	return { questions = out }
end

local function submit(player: Player, answers: unknown): any
	local test = active[player]
	active[player] = nil
	if not test then
		return { error = "Start the academy first." }
	end
	if typeof(answers) ~= "table" then
		return { error = "No answers sent." }
	end
	if teamIdOf(player) ~= test.teamId then
		return { error = "You switched teams. Start again." }
	end
	local score = 0
	for i, q in test.questions do
		if (answers :: { any })[i] == q.answer then
			score += 1
		end
	end
	local total = #test.questions
	local needed = math.ceil(total * PASS_RATIO)
	local passed = score >= needed
	if passed then
		ProgressionService.grantCert(player, test.teamId, "academy")
		ProgressionService.award(player, Ranks.ACADEMY_XP, "academy", test.teamId)
	end
	return { passed = passed, score = score, total = total, needed = needed }
end

function AcademyService.start()
	local remote = ReplicatedStorage.Remotes.Academy :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: unknown, payload: unknown): any
		if not RateLimit.allow(player, "Academy", 2) then
			return { error = "Slow down." }
		end
		if action == "start" then
			return start(player)
		elseif action == "submit" then
			return submit(player, payload)
		end
		return { error = "Unknown action." }
	end
	Players.PlayerRemoving:Connect(function(player)
		active[player] = nil
	end)
end

return AcademyService
