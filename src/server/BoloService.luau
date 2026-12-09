--!strict
-- BOLOs and warrant requests (Addendum v1 s6). MDT actions for law players.
--
-- A BOLO is information, not authority: "be on the lookout" for a vehicle (plate) or a description.
-- Session-only, never replicated except to law players through the MDT list. A plate BOLO is about the
-- vehicle only; it says nothing about the owner. A BOLO never grants grounds (Grounds does not read it).
--
-- A warrant request is only approved when the officer is assigned to a live robbery / assault / pursuit
-- incident whose subject is the target (or the officer's own collected evidence links the target and the MDT
-- already showed them that match), and already holds an identity grant on the target. No warrants
-- from thin air. Refusals use one text so they reveal nothing about hidden state.
--
-- CrimeService is not required here (it would loop through Grounds and TrafficService); Main hands in
-- the warrant issuer.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Authorization = require(script.Parent.Authorization)
local EvidenceService = require(script.Parent.EvidenceService)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local Ranks = require(ReplicatedStorage.Shared.Ranks)
local Util = require(ReplicatedStorage.Shared.Util)

local BOLO_SECONDS = 20 * 60
local MAX_ACTIVE = 15
local MAX_PER_OFFICER = 3
local CANCEL_RANK = 4 -- rank index (1 = lowest) that may cancel anyone's BOLO
local WARRANT_LEVEL = 2
-- Incident categories whose subject is the suspect (same idea as Grounds)
local WARRANT_CATEGORIES: { [string]: boolean } = { robbery = true, assault = true, pursuit = true }
local REFUSED_WARRANT = "Warrant request needs a linked incident."

export type Bolo = {
	id: number,
	kind: "plate" | "description",
	plate: string?,
	text: string, -- description text, or "Vehicle plate X" for plate BOLOs
	reason: string,
	issuer: string,
	issuerId: number,
	expiresAt: number,
}

local mdtAction = ReplicatedStorage.Remotes.MDTAction :: RemoteFunction
local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local BoloService = {}

local bolos: { Bolo } = {}
local nextId = 1
local warrantIssuer: ((Player, string, number) -> ())? = nil

local now = Util.now

-- Main.server wires CrimeService.makeWanted in
function BoloService.setWarrantIssuer(fn: (Player, string, number) -> ())
	warrantIssuer = fn
end

local function prune()
	local t = now()
	for i = #bolos, 1, -1 do
		if bolos[i].expiresAt <= t then
			table.remove(bolos, i)
		end
	end
end

-- Active BOLO on this plate, if any (TrafficService ALPR ping, MDT plate lookup)
function BoloService.forPlate(plate: string): Bolo?
	prune()
	for _, b in bolos do
		if b.plate == plate then
			return b
		end
	end
	return nil
end

local function filter(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

local function canCancel(player: Player, bolo: Bolo): boolean
	if bolo.issuerId == player.UserId or ModerationService.isAdmin(player) then
		return true
	end
	local teamId = Util.teamIdOf(player)
	return teamId ~= nil and Ranks.rankIndex(teamId, player:GetAttribute("Rank") :: string?) >= CANCEL_RANK
end

local function listFor(player: Player): { any }
	prune()
	local t = now()
	local out = {}
	for _, b in bolos do
		table.insert(out, {
			id = b.id,
			kind = b.kind,
			text = b.text,
			reason = b.reason,
			issuer = b.issuer,
			minutesLeft = math.max(1, math.ceil((b.expiresAt - t) / 60)),
			canCancel = canCancel(player, b),
		})
	end
	return out
end

local function reply(player: Player, ok: boolean, text: string): { [string]: any }
	return { ok = ok, text = text, bolos = listFor(player) }
end

local function normalizePlate(raw: string): string?
	local plate = string.upper((string.gsub(string.sub(raw, 1, 20), "^%s*(.-)%s*$", "%1")))
	if #plate < 2 or #plate > 10 or string.find(plate, "[^A-Z0-9%- ]") then
		return nil
	end
	return plate
end

local function createBolo(player: Player, kind: unknown, value: unknown, reason: unknown): { [string]: any }
	if (kind ~= "plate" and kind ~= "description") or typeof(value) ~= "string" or typeof(reason) ~= "string" then
		return reply(player, false, "Fill in the BOLO.")
	end
	prune()
	if #bolos >= MAX_ACTIVE then
		return reply(player, false, "Too many active BOLOs. Cancel one first.")
	end
	local mine = 0
	for _, b in bolos do
		if b.issuerId == player.UserId then
			mine += 1
		end
	end
	if mine >= MAX_PER_OFFICER then
		return reply(player, false, `You already have {MAX_PER_OFFICER} active BOLOs.`)
	end
	if not RateLimit.cooldown(player, "BoloCreate", 10) then
		return reply(player, false, "Wait a moment before another BOLO.")
	end
	local reasonText = string.sub(reason :: string, 1, 80)
	local valueText = string.sub(value :: string, 1, 100)
	if #reasonText < 3 then
		return reply(player, false, "Give a reason.")
	end
	local plate: string? = nil
	if kind == "plate" then
		plate = normalizePlate(valueText)
		if not plate then
			return reply(player, false, "That doesn't look like a plate.")
		end
	elseif #valueText < 3 then
		return reply(player, false, "Describe who or what to look for.")
	end
	local cleanReason = filter(reasonText, player)
	local cleanValue = if plate then plate else filter(valueText, player)
	if not cleanReason or not cleanValue then
		return reply(player, false, "Couldn't send that. Try again.")
	end
	local bolo: Bolo = {
		id = nextId,
		kind = kind :: "plate" | "description",
		plate = plate,
		text = if plate then `Vehicle plate {plate}` else cleanValue,
		reason = cleanReason,
		issuer = player.DisplayName,
		issuerId = player.UserId,
		expiresAt = now() + BOLO_SECONDS,
	}
	nextId += 1
	table.insert(bolos, bolo)
	ModerationService.logInteraction(player, `BOLO #{bolo.id} issued: {bolo.text}`, nil)
	for _, p in Players:GetPlayers() do
		if p ~= player and Util.isLaw(p) then
			notify:FireClient(p, `BOLO: {bolo.text} ({bolo.reason})`, 6)
		end
	end
	return reply(player, true, "BOLO issued.")
end

local function cancelBolo(player: Player, id: unknown): { [string]: any }
	prune()
	for i, b in bolos do
		if b.id == id then
			if not canCancel(player, b) then
				return reply(player, false, "Only the issuer or a Corporal and above can cancel that.")
			end
			table.remove(bolos, i)
			ModerationService.logInteraction(player, `BOLO #{b.id} cancelled`, nil)
			return reply(player, true, "BOLO cancelled.")
		end
	end
	return reply(player, false, "That BOLO is gone.")
end

-- Name or username, same partial match the MDT lookup uses
local function findPlayer(query: string): Player?
	local q = string.upper((string.gsub(string.sub(query, 1, 40), "^%s+", "")))
	if #q < 2 then
		return nil
	end
	for _, target in Players:GetPlayers() do
		if string.find(string.upper(target.Name), q, 1, true) or string.find(string.upper(target.DisplayName), q, 1, true) then
			return target
		end
	end
	return nil
end

local function requestWarrant(player: Player, query: unknown, ref: unknown): { [string]: any }
	if typeof(query) ~= "string" or (ref ~= nil and typeof(ref) ~= "string") then
		return reply(player, false, REFUSED_WARRANT)
	end
	if not RateLimit.cooldown(player, "WarrantRequest", 15) then
		return reply(player, false, "Wait a moment before another request.")
	end
	local target = findPlayer(query)
	-- Every failure gives the same text and the same audit line shape
	local approved = false
	local incident: IncidentService.Incident? = nil
	if target and target ~= player and not Util.isLaw(target) and Authorization.has(player, target, "identity") then
		for _, candidate in IncidentService.active() do
			if candidate.audience == "police" and (ref == nil or ref == "" or string.upper(ref :: string) == candidate.ref) then
				-- Either the officer is on the call about this person, or the officer's own evidence links
				-- them and the MDT already showed that match (suspectLinkKnown). No oracle either way.
				local bySubject = candidate.units[player] ~= nil and candidate.subject == target
				if (bySubject or IncidentService.suspectLinkKnown(candidate, player, target)) and WARRANT_CATEGORIES[candidate.category] then
					incident = candidate
					approved = true
					break
				end
			end
		end
	end
	local issue = warrantIssuer
	if not approved or not incident or not target or not issue then
		ModerationService.logInteraction(player, "Warrant request (refused)", target)
		return reply(player, false, REFUSED_WARRANT)
	end
	issue(target, `Warrant: {incident.ref} {incident.category}`, WARRANT_LEVEL)
	ModerationService.logInteraction(player, `Warrant issued ({incident.ref})`, target)
	return reply(player, true, `Warrant issued for {target.DisplayName} ({incident.ref}).`)
end

-- Evidence shown on the MDT incident view (collected items only; never suspects)
local function incidentEvidence(player: Player, ref: unknown): { [string]: any }
	local view = EvidenceService.viewFor(player, if typeof(ref) == "string" then ref else nil)
	local r = reply(player, true, "")
	r.evidence = view.lines
	r.plates = view.plates
	r.ref = view.ref
	return r
end

local function boloEvidencePlate(player: Player, ref: unknown): { [string]: any }
	local plate = if typeof(ref) == "string" then EvidenceService.plateForRef(ref) else nil
	if not plate then
		return reply(player, false, "Nothing to BOLO.")
	end
	return createBolo(player, "plate", plate, `Getaway vehicle {string.upper(ref :: string)}`)
end

local function onAction(player: Player, action: unknown, a: unknown, b: unknown, c: unknown): { [string]: any }
	if not Util.isLaw(player) then
		return { ok = false, text = "Access denied.", bolos = {} }
	end
	if not RateLimit.allow(player, "MDTAction", 2) then
		return { ok = false, text = "Too fast. Wait a second.", bolos = {} }
	end
	if action == "list" then
		return reply(player, true, "")
	elseif action == "createBolo" then
		return createBolo(player, a, b, c)
	elseif action == "cancelBolo" then
		return cancelBolo(player, a)
	elseif action == "requestWarrant" then
		return requestWarrant(player, a, b)
	elseif action == "incidentEvidence" then
		return incidentEvidence(player, a)
	elseif action == "boloEvidencePlate" then
		return boloEvidencePlate(player, a)
	end
	return reply(player, false, "Unknown action.")
end

function BoloService.start()
	mdtAction.OnServerInvoke = onAction
end

return BoloService
