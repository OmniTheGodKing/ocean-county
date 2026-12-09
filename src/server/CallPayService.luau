--!strict
-- $100 for clearing a police call someone else made. Server only.
-- Guards (the Council's farming list): only calls made by others, at least CALL_MIN_AGE old,
-- once per officer/caller per CALL_PAIR_COOLDOWN, and a per-officer hourly cap.
-- Officer-started incidents (traffic stops, pursuits, panic) never pay cash; they give XP only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Util = require(ReplicatedStorage.Shared.Util)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local CallPayService = {}

-- Kinds of incident that other people create. Everything else (traffic_stop, pursuit, panic, ...) is the officer's own.
local EXTERNAL_CATEGORIES: { [string]: boolean } = {
	["911"] = true,
	alarm = true,
	robbery = true,
}

-- Callers that aren't a person, so they say nothing about who made the call
local NON_PERSON_CALLERS: { [string]: boolean } = {
	Automatic = true,
	Bystander = true,
}

local HOUR = 3600

local paidAt: { [Player]: { number } } = {} -- recent call reward times (Util.now)

local function underCap(officer: Player, t: number): boolean
	local list = paidAt[officer]
	if not list then
		return true
	end
	-- Drop anything older than an hour (oldest first)
	while list[1] and t - list[1] > HOUR do
		table.remove(list, 1)
	end
	return #list < Economy.CALL_PAY_CAP_PER_HOUR
end

local function record(officer: Player, t: number)
	local list = paidAt[officer]
	if not list then
		list = {}
		paidAt[officer] = list
	end
	table.insert(list, t)
end

local function isOfficerOwn(incident: IncidentService.Incident, officer: Player): boolean
	return incident.caller == officer.Name
		or incident.caller == officer.DisplayName
		or incident.subject == officer
end

-- Who made the call, as a key: caller name if it's a person, else the subject, else the incident
local function callerKey(incident: IncidentService.Incident): string
	if not NON_PERSON_CALLERS[incident.caller] then
		return incident.caller
	end
	local subject = incident.subject
	if subject then
		return tostring(subject.UserId)
	end
	return `incident{incident.id}`
end

function CallPayService.start()
	IncidentService.onResolved(function(incident)
		if incident.audience ~= "police" or not EXTERNAL_CATEGORIES[incident.category] then
			return
		end
		local t = Util.now()
		if t - incident.created < Economy.CALL_MIN_AGE then
			return
		end
		local key = callerKey(incident)
		for unit, status in incident.units do
			if not ProgressionService.wasOnScene(incident, unit, status) or isOfficerOwn(incident, unit) then
				continue
			end
			if unit.Parent ~= Players or not Util.isLaw(unit) then
				continue
			end
			-- Cheapest checks first; the pair and claim steps use up their slot when they pass
			if not underCap(unit, t) then
				continue
			end
			if not RateLimit.pair(`callpay:{unit.UserId}:{key}`, Economy.CALL_PAIR_COOLDOWN) then
				continue
			end
			if not IncidentService.claimReward(incident.id, unit, "cash") then
				continue
			end
			record(unit, t)
			DataService.addCash(unit, Economy.CALL_REWARD, "call")
			notify:FireClient(unit, `Call cleared +${Economy.CALL_REWARD}`, 4)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		paidAt[player] = nil
	end)
end

return CallPayService
