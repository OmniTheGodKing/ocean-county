--!strict
-- Agency XP, ranks and certifications. Saved per agency in the profile (profile.agencies[teamId]).
-- XP comes from resolved incidents (once per player per incident) and bookings. Never from weapons.
--
--   ProgressionService.award(player, amount, reason)  -- XP on the player's current agency
--   ProgressionService.grantCert(player, teamId, cert)
--   ProgressionService.appoint(player, teamId, rankName) -> ok, message   (staff only, via AdminService)
--
-- Shown to clients as attributes: Rank, AgencyXP, NextRankXP.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local Ranks = require(ReplicatedStorage.Shared.Ranks)
local Util = require(ReplicatedStorage.Shared.Util)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local ProgressionService = {}

local teamIdOf = Util.teamIdOf

-- The saved progress for one agency, created on first use
local function progressFor(player: Player, teamId: string): DataService.AgencyProgress?
	local profile = DataService.get(player)
	local ladder = Ranks.ladders[teamId]
	if not profile or not ladder then
		return nil
	end
	local p = profile.agencies[teamId]
	if not p then
		p = { xp = 0, rank = ladder[1].name, certs = {} }
		profile.agencies[teamId] = p
	end
	return p
end

local function publish(player: Player)
	local teamId = teamIdOf(player)
	local p = teamId and progressFor(player, teamId)
	if not teamId or not p then
		player:SetAttribute("Rank", nil)
		player:SetAttribute("AgencyXP", nil)
		player:SetAttribute("NextRankXP", nil)
		player:SetAttribute("NeedsAcademy", nil)
		return
	end
	local ladder = Ranks.ladders[teamId]
	local nextRank = ladder[Ranks.rankIndex(teamId, p.rank) + 1]
	player:SetAttribute("Rank", p.rank)
	player:SetAttribute("AgencyXP", p.xp)
	player:SetAttribute("NextRankXP", if nextRank then nextRank.xp else nil)
	-- Shows the Academy button until this agency's academy is passed (if the ladder needs it)
	local needsAcademy = false
	for _, r in ladder do
		if r.cert == "academy" and not p.certs.academy then
			needsAcademy = true
		end
	end
	player:SetAttribute("NeedsAcademy", needsAcademy or nil)
end

-- Moves the player up through automatic ranks they now qualify for
local function promote(player: Player, teamId: string, p: DataService.AgencyProgress)
	local ladder = Ranks.ladders[teamId]
	local i = Ranks.rankIndex(teamId, p.rank)
	while ladder[i + 1] do
		local nextRank = ladder[i + 1]
		if not nextRank.auto or p.xp < nextRank.xp or (nextRank.cert ~= nil and not p.certs[nextRank.cert]) then
			break
		end
		p.rank = nextRank.name
		i += 1
		notify:FireClient(player, `Promoted to {nextRank.name}!`, 6)
	end
end

-- Tells the player once, when their XP first crosses the next rank's bar, what else it takes
local function explainNext(player: Player, teamId: string, p: DataService.AgencyProgress, xpBefore: number)
	local ladder = Ranks.ladders[teamId]
	local nextRank = ladder[Ranks.rankIndex(teamId, p.rank) + 1]
	if not nextRank or xpBefore >= nextRank.xp or p.xp < nextRank.xp then
		return
	end
	if not nextRank.auto then
		notify:FireClient(player, `You're eligible for {nextRank.name}. That rank is by staff appointment.`, 6)
	elseif nextRank.cert and not p.certs[nextRank.cert] then
		notify:FireClient(player, `You have the XP for {nextRank.name}. Pass the {nextRank.cert} to get promoted.`, 6)
	end
end

function ProgressionService.award(player: Player, amount: number, reason: string, teamId: string?)
	local id = teamId or teamIdOf(player)
	local p = id and progressFor(player, id)
	if not id or not p or amount <= 0 or amount ~= amount then
		return
	end
	local xpBefore = p.xp
	p.xp += math.floor(amount)
	notify:FireClient(player, `+{math.floor(amount)} XP ({reason})`, 3)
	promote(player, id, p)
	explainNext(player, id, p, xpBefore)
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
	-- XP for everyone who worked an incident, once each
	IncidentService.onResolved(function(incident)
		if incident.audience == "tow" then
			return -- tow is a civilian job: cash only, no agency XP
		end
		-- Officer-started incidents (stops, pursuits) can be farmed with a friend: pair-limit the XP
		local selfStarted = incident.category == "traffic_stop" or incident.category == "pursuit"
		for unit, status in incident.units do
			if not ProgressionService.wasOnScene(incident, unit, status) then
				continue
			end
			if selfStarted then
				local subject = incident.subject
				local key = `xp:{unit.UserId}:{if subject then subject.UserId else incident.id}`
				if not RateLimit.pair(key, 600) then
					continue
				end
			end
			if IncidentService.claimReward(incident.id, unit) then
				ProgressionService.award(unit, Ranks.incidentXP(incident.category, incident.priority), incident.ref)
			end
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
end

return ProgressionService
