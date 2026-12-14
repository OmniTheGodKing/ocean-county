--!strict
-- Agency progression: duty time, certifications, ranks and service statistics.
-- Saved per agency in the profile (profile.agencies[teamId]). Owner decision: NO incident XP.
-- Rank comes from active duty minutes, training (academy, field training) and staff appointment.
-- Citations, treatments and other activity are recorded as service stats only; they never earn money or
-- progress (the one exception: calls_on_scene counts toward field training once).
-- Arrests (owner decision 2026-12-13): a valid one pays cash and adds to profile.arrestCredits, which helps
-- unlock SWAT, SERT, ERT and SBI. It never moves rank. The count stays here: clients only learn whether
-- each of their own requirements is met.
--
--   ProgressionService.recordStat(player, teamId?, stat, amount?)   -- service statistic, no reward
--   ProgressionService.grantCert(player, teamId, cert)
--   ProgressionService.hasCert(player, teamId, cert) -> bool
--   ProgressionService.appoint(player, teamId, rankName) -> ok, message   (staff only, via AdminService)
--   ProgressionService.adjustMinutes(player, teamId, delta) -> new minutes  (staff only)
--   ProgressionService.describe(player) -> { string }                      (staff :stats)
--   ProgressionService.creditArrest(officer, suspect) -> cash paid       (JailService, after a valid booking)
--   ProgressionService.requirements(player, requires) -> met, { { text, met } }
--   ProgressionService.noteRadioStatus(player)                             (field training hook)
--
-- Duty minutes: DataService's payroll tick (every 5s, eligible active duty) calls our hook. Seconds are
-- kept in memory and whole minutes are added to the current agency, up to Ranks.DAILY_CAP_MINUTES per
-- UTC day. Pay is not affected by the cap.
--
-- Rank is a public attribute (insignia). Duty hours, next-rank hours, academy and field-training
-- progress go only to the player themself, in the "progress" section of PrivateStatus.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local Economy = require(ReplicatedStorage.Shared.Economy)
local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local PrivateStatus = require(script.Parent.PrivateStatus)
local RateLimit = require(script.Parent.RateLimit)
local Ranks = require(ReplicatedStorage.Shared.Ranks)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local ProgressionService = {}

local teamIdOf = Util.teamIdOf
local FT = Ranks.FIELD_TRAINING
local CHECKPOINT_TAG = "PatrolCheckpoint"

local pendingSeconds: { [Player]: number } = {} -- duty seconds not yet added as a whole minute
local capNotifiedDay: { [Player]: number } = {}

-- The saved progress for one agency, created on first use
local function progressFor(player: Player, teamId: string): DataService.AgencyProgress?
	local profile = DataService.get(player)
	local ladder = Ranks.ladders[teamId]
	if not profile or not ladder then
		return nil
	end
	local p = profile.agencies[teamId]
	if not p then
		p = { minutes = 0, rank = ladder[1].name, certs = {}, stats = {} }
		profile.agencies[teamId] = p
	end
	return p
end

-- Eligible minutes in an agency: own plus the cross-agency credit (Ranks.creditedMinutes)
local function eligibleMinutes(player: Player, teamId: string): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	local map: { [string]: number } = {}
	for id, p in profile.agencies do
		map[id] = p.minutes
	end
	return Ranks.creditedMinutes(teamId, map)
end

local function hours(minutes: number): number
	return math.floor(minutes / 6 + 0.5) / 10 -- one decimal
end

-- True while this player is working through field training in this agency
local function inFieldTraining(teamId: string, p: DataService.AgencyProgress): boolean
	local rung = Ranks.certRung(teamId, FT.cert)
	if not rung or p.certs[FT.cert] then
		return false
	end
	local index = Ranks.rankIndex(teamId, p.rank)
	return index >= 2 and index < rung
end

local function fieldTrainingInfo(p: DataService.AgencyProgress): string
	local cps = math.min(p.stats.ft_checkpoints or 0, FT.checkpoints)
	local calls = math.min(p.stats.ft_calls or 0, FT.incidents)
	local radio = if (p.stats.ft_radio or 0) > 0 or not FT.radio then "radio done" else "radio status needed"
	return `{cps}/{FT.checkpoints} checkpoints, {calls}/{FT.incidents} calls, {radio}`
end

local function publish(player: Player)
	local teamId = teamIdOf(player)
	local p = teamId and progressFor(player, teamId)
	if not teamId or not p then
		player:SetAttribute("Rank", nil)
		PrivateStatus.set(player, { progress = false })
		return
	end
	local ladder = Ranks.ladders[teamId]
	local nextRank = ladder[Ranks.rankIndex(teamId, p.rank) + 1]
	-- Rank is public (insignia). Hours and training progress are private: PrivateStatus "progress".
	player:SetAttribute("Rank", p.rank)
	-- Shows the Academy button until this agency's academy is passed (if the ladder needs it)
	local needsAcademy = false
	for _, r in ladder do
		if r.cert == "academy" and not p.certs.academy then
			needsAcademy = true
		end
	end
	local training = inFieldTraining(teamId, p)
	PrivateStatus.set(player, {
		progress = {
			dutyHours = hours(eligibleMinutes(player, teamId)),
			nextRankHours = if nextRank then hours(nextRank.minutes) else nil,
			nextRankAppointed = nextRank ~= nil and not nextRank.auto,
			needsAcademy = needsAcademy,
			needsFieldTraining = training,
			fieldTrainingInfo = if training then fieldTrainingInfo(p) else nil,
		},
	})
end

-- Moves the player up through automatic ranks they now qualify for
local function promote(player: Player, teamId: string, p: DataService.AgencyProgress)
	local ladder = Ranks.ladders[teamId]
	local i = Ranks.rankIndex(teamId, p.rank)
	local minutes = eligibleMinutes(player, teamId)
	while ladder[i + 1] do
		local nextRank = ladder[i + 1]
		if not nextRank.auto or minutes < nextRank.minutes or (nextRank.cert ~= nil and not p.certs[nextRank.cert]) then
			break
		end
		p.rank = nextRank.name
		i += 1
		notify:FireClient(player, `Promoted to {nextRank.name}!`, 6)
	end
end

-- Tells the player once, when their eligible time first crosses the next rank's bar, what else it takes
local function explainNext(player: Player, teamId: string, p: DataService.AgencyProgress, before: number, after: number)
	local ladder = Ranks.ladders[teamId]
	local nextRank = ladder[Ranks.rankIndex(teamId, p.rank) + 1]
	if not nextRank or before >= nextRank.minutes or after < nextRank.minutes then
		return
	end
	if not nextRank.auto then
		notify:FireClient(player, `You have the duty time for {nextRank.name}. That rank is by staff appointment.`, 6)
	elseif nextRank.cert == "academy" and not p.certs.academy then
		notify:FireClient(player, `You have the duty time for {nextRank.name}. Pass the academy to get promoted.`, 6)
	elseif nextRank.cert == FT.cert and not p.certs[FT.cert] then
		notify:FireClient(player, `You have the duty time for {nextRank.name}. Finish field training to get promoted.`, 6)
	end
end

-- Field training ----------------------------------------------------------------------

local function checkFieldTraining(player: Player, teamId: string, p: DataService.AgencyProgress)
	if not inFieldTraining(teamId, p) then
		return
	end
	local radioDone = (p.stats.ft_radio or 0) > 0 or not FT.radio
	if (p.stats.ft_checkpoints or 0) >= FT.checkpoints and (p.stats.ft_calls or 0) >= FT.incidents and radioDone then
		notify:FireClient(player, "Field training complete!", 6)
		ProgressionService.grantCert(player, teamId, FT.cert) -- also promotes and publishes
	else
		publish(player)
	end
end

-- Adds a service statistic. No money, no XP, no progress. `teamId` nil = their current team.
function ProgressionService.recordStat(player: Player, teamId: string?, stat: string, amount: number?)
	local id = teamId or teamIdOf(player)
	local p = id and progressFor(player, id)
	local n = amount or 1
	if not id or not p or n ~= n then
		return
	end
	p.stats[stat] = (p.stats[stat] or 0) + n
	if stat == "calls_on_scene" and inFieldTraining(id, p) then
		p.stats.ft_calls = (p.stats.ft_calls or 0) + n
		checkFieldTraining(player, id, p)
	end
end

-- Arrests and unlocks -----------------------------------------------------------------

local paidArrests: { [number]: { number } } = {} -- user id -> times this hour; keyed by id so rejoining doesn't reset it

-- Pays and counts one valid arrest. The caller has already checked grounds, cuffs and charges.
-- Returns the cash paid, 0 when a farming guard stopped it (then it doesn't count either).
function ProgressionService.creditArrest(officer: Player, suspect: Player): number
	local profile = DataService.get(officer)
	if not profile then
		return 0
	end
	local t = os.clock()
	local recent: { number } = {}
	local past: { number } = paidArrests[officer.UserId] or {}
	for _, at in past do
		if t - at < 3600 then
			table.insert(recent, at)
		end
	end
	paidArrests[officer.UserId] = recent
	if #recent >= Economy.ARREST_HOURLY_CAP
		or not RateLimit.pair(`arrest:{officer.UserId}:{suspect.UserId}`, Economy.ARREST_PAIR_COOLDOWN) then
		return 0
	end
	table.insert(recent, t)
	profile.arrestCredits += 1
	DataService.addCash(officer, Economy.ARREST_PAY, "arrest")
	return Economy.ARREST_PAY
end

-- Staff only (admin :arrests): sets the unlock count
function ProgressionService.setArrestCredits(player: Player, count: number): boolean
	local profile = DataService.get(player)
	if not profile or count ~= count then
		return false
	end
	profile.arrestCredits = math.max(0, math.floor(count))
	return true
end

export type Requirement = { text: string, met: boolean }

-- Whether a player qualifies for a team, and each requirement with a met flag. Never the arrest count itself.
function ProgressionService.requirements(player: Player, requires: TeamConfig.Requirements?): (boolean, { Requirement })
	if not requires then
		return true, {}
	end
	local profile = DataService.get(player)
	local agency = requires.agency
	local academy = false
	local minutes = 0
	if profile then
		for id, p in profile.agencies do
			local config = TeamConfig.byId[id]
			if config and config.isLaw and (agency == nil or agency == id) then
				academy = academy or p.certs.academy == true
				minutes += p.minutes
			end
		end
		if agency then
			minutes = eligibleMinutes(player, agency) -- includes the usual credit from other law agencies
		end
	end
	local where = if agency then TeamConfig.byId[agency].shortName else "police"
	local list: { Requirement } = {
		{ text = `Pass the {where} academy`, met = academy },
		{ text = `{requires.hours} {where} duty hours`, met = minutes >= requires.hours * 60 },
		{ text = `{requires.arrests} valid arrests`, met = profile ~= nil and profile.arrestCredits >= requires.arrests },
	}
	for _, item in list do
		if not item.met then
			return false, list
		end
	end
	return true, list
end

-- A radio status preset was used (counts for field training)
function ProgressionService.noteRadioStatus(player: Player)
	local id = teamIdOf(player)
	local p = id and progressFor(player, id)
	if not id or not p or not inFieldTraining(id, p) or (p.stats.ft_radio or 0) > 0 then
		return
	end
	p.stats.ft_radio = 1
	notify:FireClient(player, "Field training: radio status set.", 4)
	checkFieldTraining(player, id, p)
end

local function checkpointSweep()
	local points = CollectionService:GetTagged(CHECKPOINT_TAG)
	if #points == 0 then
		return
	end
	for _, player in Players:GetPlayers() do
		local id = teamIdOf(player)
		local p = id and progressFor(player, id)
		if not id or not p or CustodyState.isJailed(player) or not inFieldTraining(id, p) then
			continue
		end
		local root = Util.rootOf(player)
		if not root then
			continue
		end
		for _, point in points do
			if not point:IsA("BasePart") or (point.Position - root.Position).Magnitude > FT.checkpointRange then
				continue
			end
			local pointId = point:GetAttribute("CheckpointId")
			local key = `ft_cp_{if typeof(pointId) == "string" then pointId else point.Name}`
			if (p.stats[key] or 0) == 0 then
				p.stats[key] = 1
				p.stats.ft_checkpoints = (p.stats.ft_checkpoints or 0) + 1
				notify:FireClient(player, `Field training: checkpoint {math.min(p.stats.ft_checkpoints, FT.checkpoints)} of {FT.checkpoints}.`, 4)
				checkFieldTraining(player, id, p)
			end
		end
	end
end

-- Duty time ---------------------------------------------------------------------------

local function creditMinutes(player: Player, teamId: string, minutes: number)
	local profile = DataService.get(player)
	local p = progressFor(player, teamId)
	if not profile or not p then
		return
	end
	local today = os.time() // 86400 -- UTC day number
	local day = profile.progressDay
	if day.day ~= today then
		day.day = today
		day.minutes = 0
	end
	local allowed = math.clamp(Ranks.DAILY_CAP_MINUTES - day.minutes, 0, minutes)
	if allowed < minutes and capNotifiedDay[player] ~= today then
		capNotifiedDay[player] = today
		notify:FireClient(player, "Daily progression limit reached. More duty time counts tomorrow. Pay is unaffected.", 6)
	end
	if allowed <= 0 then
		return
	end
	day.minutes += allowed
	local before = eligibleMinutes(player, teamId)
	p.minutes += allowed
	promote(player, teamId, p)
	explainNext(player, teamId, p, before, before + allowed)
	publish(player)
end

function ProgressionService.grantCert(player: Player, teamId: string, cert: string)
	local p = progressFor(player, teamId)
	if not p then
		return
	end
	p.certs[cert] = true
	promote(player, teamId, p)
	publish(player)
end

function ProgressionService.hasCert(player: Player, teamId: string, cert: string): boolean
	local p = progressFor(player, teamId)
	return p ~= nil and p.certs[cert] == true
end

-- Staff appointment to any rank on the ladder (up or down). Returns ok, message.
function ProgressionService.appoint(player: Player, teamId: string, rankName: string): (boolean, string)
	local ladder = Ranks.ladders[teamId]
	if not ladder then
		return false, `No ranks for team {teamId}.`
	end
	local lower = string.lower(rankName)
	for _, r in ladder do
		if string.lower(r.name) == lower then
			local p = progressFor(player, teamId)
			if not p then
				return false, "Their data isn't loaded."
			end
			p.rank = r.name
			publish(player)
			notify:FireClient(player, `You've been appointed {r.name} ({teamId}).`, 6)
			return true, `{player.DisplayName} is now {r.name} in {teamId}.`
		end
	end
	local names = {}
	for _, r in ladder do
		table.insert(names, r.name)
	end
	return false, `Ranks for {teamId}: {table.concat(names, ", ")}`
end

-- Staff adjustment of stored duty minutes (can go down). Ignores the daily cap. Returns the new total.
function ProgressionService.adjustMinutes(player: Player, teamId: string, delta: number): number?
	local p = progressFor(player, teamId)
	if not p or delta ~= delta then
		return nil
	end
	local before = eligibleMinutes(player, teamId)
	p.minutes = math.max(0, math.floor(p.minutes + delta))
	promote(player, teamId, p)
	explainNext(player, teamId, p, before, eligibleMinutes(player, teamId))
	publish(player)
	return p.minutes
end

-- Lines for the admin :stats command: per agency minutes (as hours), rank, certs and service stats
function ProgressionService.describe(player: Player): { string }
	local lines: { string } = {}
	local profile = DataService.get(player)
	if not profile then
		return { "Their data isn't loaded." }
	end
	local ids = {}
	for id in profile.agencies do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		local p = profile.agencies[id]
		local certs = {}
		for cert, held in p.certs do
			if held then
				table.insert(certs, cert)
			end
		end
		table.sort(certs)
		local statNames = {}
		for stat in p.stats do
			table.insert(statNames, stat)
		end
		table.sort(statNames)
		local statList = {}
		for _, stat in statNames do
			table.insert(statList, `{stat}={p.stats[stat]}`)
		end
		local own = hours(p.minutes)
		local credited = hours(eligibleMinutes(player, id))
		table.insert(
			lines,
			`{id}: {p.rank}, {own}h own ({credited}h eligible), certs: {if #certs > 0 then table.concat(certs, ",") else "none"}, stats: {if #statList > 0 then table.concat(statList, " ") else "none"}`
		)
	end
	if #lines == 0 then
		table.insert(lines, "No agency history.")
	end
	return lines
end

-- True if this unit was on scene when the incident resolved (status says so, or they're close by)
function ProgressionService.wasOnScene(incident: IncidentService.Incident, unit: Player, status: string): boolean
	if unit.Parent ~= Players then
		return false
	end
	if status == "onscene" or status == "transporting" then
		return true
	end
	local root = unit.Character and unit.Character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and (root.Position - incident.position).Magnitude <= Ranks.ON_SCENE_RANGE
end

function ProgressionService.start()
	-- Duty time: DataService calls this for each eligible active emergency-team tick
	DataService.onDutyTick(function(player, teamId, seconds)
		if not Ranks.ladders[teamId] then
			return
		end
		local total = (pendingSeconds[player] or 0) + seconds
		local whole = total // 60
		pendingSeconds[player] = total - whole * 60
		if whole >= 1 then
			creditMinutes(player, teamId, whole)
		end
	end)

	-- Service stat: calls attended, once per unit per incident. No reward.
	IncidentService.onResolved(function(incident)
		if incident.audience == "tow" or incident.audience == "mechanic" or incident.audience == "publicworks" then
			return -- tow, mechanic and public works are civilian jobs
		end
		-- Officer-started incidents (stops, pursuits) can be padded with a friend: pair-limit them
		local selfStarted = incident.category == "traffic_stop" or incident.category == "pursuit"
		for unit, status in incident.units do
			if not ProgressionService.wasOnScene(incident, unit, status) then
				continue
			end
			if selfStarted then
				local subject = incident.subject
				local key = `scene:{unit.UserId}:{if subject then subject.UserId else incident.id}`
				if not RateLimit.pair(key, 600) then
					continue
				end
			end
			if IncidentService.claimReward(incident.id, unit, "stat") then
				ProgressionService.recordStat(unit, nil, "calls_on_scene")
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			checkpointSweep()
		end
	end)

	DataService.onLoaded(function(player)
		publish(player)
	end)
	local function watch(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			publish(player)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		pendingSeconds[player] = nil
		capNotifiedDay[player] = nil
	end)
end

return ProgressionService
