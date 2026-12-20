--!strict
-- Robberies, wanted status and citations (tickets).

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Charges = require(ReplicatedStorage.Shared.Charges)
local Crime = require(ReplicatedStorage.Shared.Crime)
local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EvidenceService = require(script.Parent.EvidenceService)
local HoldCheck = require(script.Parent.HoldCheck)
local PrivateStatus = require(script.Parent.PrivateStatus)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local CITATION_RANGE = 14
local CITATION_TARGET_COOLDOWN = 60 -- one ticket per person per minute, from any officer

local remotes = ReplicatedStorage.Remotes
local crimeAction = remotes.CrimeAction :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local CrimeService = {}

local citedCallbacks: { (Player, Player, string, string) -> () } = {}

local now = Util.now

local isLaw = Util.isLaw

local rootOf = Util.rootOf

local function policeOnline(): number
	local count = 0
	for _, p in Players:GetPlayers() do
		if isLaw(p) and p.Character then
			count += 1
		end
	end
	return count
end

-- Wanted state is server-only (never a player attribute: those replicate to every client).
-- The wanted player gets their own status through the private PrivateStatus remote.
export type WantedInfo = { untilTime: number, level: number, reason: string }
local wanted: { [Player]: WantedInfo? } = {}
local wantedCallbacks: { (Player, WantedInfo?) -> () } = {}

-- One payload for everything private about me: wanted, jail (from CustodyState).
local function sendStatus(player: Player)
	if player.Parent ~= Players then
		return
	end
	local info = wanted[player]
	local jail = CustodyState.get(player)
	PrivateStatus.set(player, {
		wanted = if info then { untilTime = info.untilTime, level = info.level, reason = info.reason } else false,
		jail = if jail then { untilTime = jail.untilTime, reason = jail.reason } else false,
	})
end

-- JailService calls this whenever custody changes
function CrimeService.pushStatus(player: Player)
	sendStatus(player)
end

local function setWanted(player: Player, info: WantedInfo?)
	wanted[player] = info
	sendStatus(player)
	for _, fn in wantedCallbacks do
		task.spawn(fn, player, info)
	end
end

function CrimeService.getWanted(player: Player): WantedInfo?
	local info = wanted[player]
	if info and info.untilTime > now() then
		return info
	end
	return nil
end

function CrimeService.isWanted(player: Player): boolean
	return CrimeService.getWanted(player) ~= nil
end

-- fn(player, info) runs whenever wanted starts, changes or ends (info nil = cleared)
function CrimeService.onWantedChanged(fn: (Player, WantedInfo?) -> ())
	table.insert(wantedCallbacks, fn)
end

-- Wanted levels 1-4 (blueprint 8). Never lowers an existing level; time resets to the level's length.
function CrimeService.makeWanted(player: Player, reason: string, level: number?)
	local current = CrimeService.getWanted(player)
	local newLevel = math.clamp(level or 1, 1, Crime.MAX_LEVEL)
	if current then
		newLevel = math.max(newLevel, current.level)
	end
	setWanted(player, { untilTime = now() + Crime.wantedSeconds(newLevel), level = newLevel, reason = reason })
end

function CrimeService.clearWanted(player: Player)
	if wanted[player] then
		setWanted(player, nil)
	end
end

-- A warrant ends for a stated reason ("Booked", "Expired", "Cleared by staff"): clears it and keeps a
-- history line. Reads the raw state so an expired warrant still gets its line. History is display only.
function CrimeService.resolveWarrant(player: Player, reason: string)
	local info = wanted[player]
	if not info then
		return
	end
	DataService.addCleared(player, `{reason}: {info.reason}`, info.level)
	setWanted(player, nil)
end


-- Only one major event (warehouse, bank) at a time per server
local majorActive: BasePart? = nil

local function tierOf(register: BasePart): Crime.Tier
	local id = register:GetAttribute("Tier")
	if typeof(id) == "string" and Crime.tiers[id] then
		return Crime.tiers[id]
	end
	-- Older maps only set Payout; guess the tier from it
	local payout = (register:GetAttribute("Payout") :: number?) or 0
	return if payout >= 2000 then Crime.tiers.bank elseif payout >= 1500 then Crime.tiers.warehouse elseif payout >= 800 then Crime.tiers.commercial else Crime.tiers.store
end

-- Robberies ---------------------------------------------------------------------

-- Call type per tier: the bank's register is the vault, the jeweler (commercial) is a jewelry alarm
local ALARM_TITLES: { [string]: string } = {
	store = "Store Alarm",
	commercial = "Jewelry Alarm",
	warehouse = "Warehouse Alarm",
	bank = "Vault Alarm",
}

-- Room breach: call this when someone gets into a robbable interior's vault or back room. The call goes out at
-- once, no wait. The map has no vault rooms yet, so nothing calls it today except parts tagged "BreachRoom"
-- (a part named for the room, optional DisplayName attribute) which fire it when a non-law player touches them.
-- One call per room per 30s. `who` is kept on the server as the call's subject (the same hidden link the register alarm has).
function CrimeService.breachRoom(roomName: string, position: Vector3, who: Player?)
	if not RateLimit.pair(`breach:{roomName}`, 30) then
		return
	end
	DispatchService.open({
		audience = "police",
		category = "room_breach",
		priority = 2,
		text = `Room breach: {roomName}`,
		position = position,
		subject = who,
		origin = "automated",
		title = "Room Breach Detected",
		initiator = "Alarm Company",
		info = `Sensors show someone got into {roomName}. Approach with caution!`,
	})
end

local function setupBreachRoom(part: BasePart)
	part.Touched:Connect(function(other)
		local player = Players:GetPlayerFromCharacter(other.Parent)
		if player and not isLaw(player) then
			local name = part:GetAttribute("DisplayName")
			CrimeService.breachRoom(if typeof(name) == "string" then name else part.Name, part.Position, player)
		end
	end)
end

-- Server-side robbery record (nobody reads it from a client). One per attempt; "done" pays once.
export type Robbery = {
	id: number,
	register: BasePart,
	tier: string,
	participants: { number }, -- UserIds (just the one who does it for now)
	startedAt: number,
	state: "active" | "done" | "failed",
}
local robberies: { [number]: Robbery } = {}
local nextRobberyId = 1
local robberyCallbacks: { (Robbery) -> () } = {}
local cooldownUntil: { [BasePart]: number } = InstanceMap() :: any
local ROBBERY_RANGE_MARGIN = 4 -- studs past the prompt's activation distance
local ROBBERY_HOLD_SLACK = 0.5 -- seconds the server timer may be short of the tier's hold
local ROBBERY_KEEP = 3600 -- finished records are dropped after this

-- fn(robbery) runs after a robbery is paid
function CrimeService.onRobberyCompleted(fn: (Robbery) -> ())
	table.insert(robberyCallbacks, fn)
end

-- (ok, message for the player). Silent refusals have no message.
local function canRob(player: Player): (boolean, string?)
	if isLaw(player) then
		return false, "You're a cop."
	end
	if Util.teamIdOf(player) ~= "Civilian" then
		return false, "Go off duty first."
	end
	if
		player:GetAttribute("Cuffed")
		or player:GetAttribute("Downed")
		or player:GetAttribute("Tased")
		or player:GetAttribute("Surrendered")
		or CustodyState.isJailed(player)
	then
		return false, nil
	end
	return true, nil
end

local function setupRobbable(register: BasePart)
	local name = (register:GetAttribute("DisplayName") :: string?) or "Store"
	local tier = tierOf(register)
	local payout = (register:GetAttribute("Payout") :: number?) or tier.reward
	local hold = (register:GetAttribute("HoldTime") :: number?) or tier.hold

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Rob"
	prompt.ObjectText = name
	prompt.HoldDuration = hold
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = register
	local tracker = HoldCheck.track(prompt)
	local attempts: { [Player]: Robbery } = {}

	prompt.PromptButtonHoldBegan:Connect(function(player)
		if not RateLimit.allow(player, "RobHold", 3, 5) then
			return
		end
		if not prompt.Enabled or not canRob(player) then
			return
		end
		-- One attempt record per player per register: a fresh hold restarts the same record
		local existing = attempts[player]
		local record: Robbery
		if existing and existing.state == "active" then
			record = existing
			record.startedAt = now()
		else
			record = {
				id = nextRobberyId,
				register = register,
				tier = tier.id,
				participants = { player.UserId },
				startedAt = now(),
				state = "active",
			}
			nextRobberyId += 1
			robberies[record.id] = record
			attempts[player] = record
			-- Drop old finished records
			for id, old in robberies do
				if old.state ~= "active" and now() - old.startedAt > ROBBERY_KEEP then
					robberies[id] = nil
				end
			end
		end
		-- The alarm trips as soon as someone starts the robbery
		-- One alarm per register per 30s, however many times someone taps the prompt
		if RateLimit.pair(`alarm:{register:GetFullName()}`, 30) then
			-- No delay: the call (and the toast to every officer) goes out the moment the hold starts
			DispatchService.open({
				audience = "police",
				category = "robbery",
				priority = if tier.major then 1 else 2,
				text = `Silent alarm: {name} ({tier.name})`,
				position = register.Position,
				subject = player, -- server only: Grounds treats the subject of a robbery call as the suspect
				origin = "automated",
				title = ALARM_TITLES[tier.id] or "Robbery Alarm",
				initiator = "Alarm Company",
				info = `An automatic alarm has been triggered at {name}, investigate the cause and approach with caution!`,
			})
		end
	end)

	prompt.Triggered:Connect(function(player)
		local record = attempts[player]
		attempts[player] = nil
		local function fail(message: string?)
			if record and record.state == "active" then
				record.state = "failed"
			end
			if message then
				notify:FireClient(player, message)
			end
		end
		local ok, message = canRob(player)
		if not ok then
			return fail(message)
		end
		-- The hold really lasted, and they are still at the register
		local held = tracker.check(player, math.max(0, hold - ROBBERY_HOLD_SLACK), register, prompt.MaxActivationDistance + ROBBERY_RANGE_MARGIN)
		if not held or not record or record.state ~= "active" then
			return fail(nil)
		end
		if (cooldownUntil[register] or 0) > now() then
			return fail(nil)
		end
		if not RunService:IsStudio() and policeOnline() < tier.minPolice then
			return fail(`Need {tier.minPolice} police on duty to hit a {string.lower(tier.name)}.`)
		end
		if tier.major and majorActive and majorActive ~= register then
			return fail("Another big job is already going down. Wait it out.")
		end
		-- One synchronous change to "done" before anything is paid: a second finisher fails the cooldown check
		record.state = "done"
		cooldownUntil[register] = now() + tier.cooldown
		prompt.Enabled = false
		register:SetAttribute("CooldownUntil", now() + tier.cooldown)
		if tier.major then
			majorActive = register
			task.delay(300, function()
				if majorActive == register then
					majorActive = nil
				end
			end)
		end
		DataService.addCash(player, payout, "robbery")
		CrimeService.makeWanted(player, `Robbery: {name}`, tier.wantedLevel)
		task.spawn(EvidenceService.onRobbery, player, register.Position, name) -- scene evidence for law to collect
		notify:FireClient(player, `Took ${payout}. Wanted level {(CrimeService.getWanted(player) or { level = 1 }).level}. Lose the cops.`, 4)
		for _, fn in robberyCallbacks do
			task.spawn(fn, record)
		end
		task.delay(tier.cooldown, function()
			prompt.Enabled = true
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local record = attempts[player]
		if record and record.state == "active" then
			record.state = "failed"
		end
		attempts[player] = nil
	end)
end

-- Citations ------------------------------------------------------------------------

-- fn(officer, target, citationId, violationName) runs after a ticket is written
function CrimeService.onCited(fn: (Player, Player, string, string) -> ())
	table.insert(citedCallbacks, fn)
end

-- TrafficStopService installs this: true when the officer has grounds to write this ticket (a grounded stop,
-- an observed violation, or detention grounds). No gate installed = no tickets. One fixed refusal text for every
-- case, so it never shows whether the person is wanted.
local CITE_REFUSAL = "You have no grounds to write a ticket."
local citeGate: ((Player, Player) -> boolean)? = nil
function CrimeService.setCiteGate(fn: (Player, Player) -> boolean)
	citeGate = fn
end

local function cite(officer: Player, target: Player, violationId: string)
	local violation = Charges.citationById[violationId]
	local a, b = rootOf(officer), rootOf(target)
	if not violation or not a or not b or target == officer or isLaw(target) then
		return
	end
	local gate = citeGate
	if not gate or not gate(officer, target) then
		notify:FireClient(officer, CITE_REFUSAL)
		return
	end
	if (a.Position - b.Position).Magnitude > CITATION_RANGE then
		notify:FireClient(officer, "Get closer to write a ticket.")
		return
	end
	-- Officers don't get paid for tickets (no farming), and one person can't be stacked with fines
	if not RateLimit.pair(`cite:{target.UserId}`, CITATION_TARGET_COOLDOWN) then
		notify:FireClient(officer, `{target.DisplayName} was just ticketed. Give it a minute.`)
		return
	end
	local paid = DataService.takeUpTo(target, violation.fine, "citation")
	local citationId = "CT-" .. string.upper(string.sub(HttpService:GenerateGUID(false), 1, 6))
	DataService.addCitation(target, violation.name, violation.fine, citationId)
	ProgressionService.recordStat(officer, nil, "citations") -- service stat only
	notify:FireClient(officer, `Cited {target.DisplayName}: {violation.name} ({citationId}).`)
	notify:FireClient(target, `Ticket from {officer.DisplayName}: {violation.name}. Fine ${violation.fine} (paid ${paid}).`, 5)
	for _, fn in citedCallbacks do
		task.spawn(fn, officer, target, citationId, violation.name)
	end
end

-- Wiring ---------------------------------------------------------------------------------

local function onCrimeAction(player: Player, action: unknown, target: unknown, arg: unknown)
	if not RateLimit.allow(player, "CrimeAction", 5) then
		return
	end
	if not isLaw(player) or typeof(target) ~= "Instance" or not target:IsA("Player") then
		return
	end
	if action == "cite" and typeof(arg) == "string" then
		cite(player, target :: Player, arg)
	end
end

function CrimeService.start()
	for _, register in CollectionService:GetTagged("Robbable") do
		if register:IsA("BasePart") then
			setupRobbable(register)
		end
	end
	CollectionService:GetInstanceAddedSignal("Robbable"):Connect(function(register)
		if register:IsA("BasePart") then
			setupRobbable(register)
		end
	end)

	for _, room in CollectionService:GetTagged("BreachRoom") do
		if room:IsA("BasePart") then
			setupBreachRoom(room)
		end
	end
	CollectionService:GetInstanceAddedSignal("BreachRoom"):Connect(function(room)
		if room:IsA("BasePart") then
			setupBreachRoom(room)
		end
	end)

	crimeAction.OnServerEvent:Connect(onCrimeAction)

	DispatchService.setWantedProvider(CrimeService.getWanted)

	-- Wanted status survives leaving and rejoining. Time left is frozen while offline.
	local function snapshot(player: Player, profile: DataService.Profile)
		local info = CrimeService.getWanted(player)
		local left = if info then info.untilTime - now() else 0
		profile.wanted = {
			seconds = math.max(0, math.ceil(left)),
			reason = if info then info.reason else "",
		}
		profile.wantedLevel = if info then info.level else 0
	end
	DataService.onLoaded(function(player, profile)
		if profile.wanted.seconds > 0 and player.Parent and not CrimeService.isWanted(player) then
			wanted[player] = {
				untilTime = now() + profile.wanted.seconds,
				level = math.clamp(math.max(1, profile.wantedLevel), 1, Crime.MAX_LEVEL),
				reason = if profile.wanted.reason ~= "" then profile.wanted.reason else "Outstanding warrant",
			}
			notify:FireClient(player, "You're still wanted from last time.", 5)
		end
		sendStatus(player)
	end)
	-- Keep the save current between autosaves too, in case the server goes down
	CrimeService.onWantedChanged(function(player, _info)
		local current = DataService.get(player)
		if current then
			snapshot(player, current)
		end
	end)
	DataService.onLeaving(snapshot)

	-- Clear expired wanted status
	task.spawn(function()
		while true do
			task.wait(5)
			local t = now()
			for p, info in wanted do
				if info and info.untilTime <= t then
					CrimeService.resolveWarrant(p, "Expired")
					notify:FireClient(p, "You're no longer wanted.")
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(p)
		-- Wait for DataService's leaving snapshot to read wanted state first
		task.delay(30, function()
			if p.Parent == nil then
				wanted[p] = nil
			end
		end)
	end)
end

return CrimeService
