--!strict
-- One model for every emergency in the county: 911 calls, alarms, fires, people down, panic buttons.
-- Dispatch shows these; other systems create and resolve them; rewards hang off resolution.
--
--   IncidentService.create({...}) -> Incident
--   IncidentService.assign(player, id) / unassign(player, id) / setStatus(player, status)
--   IncidentService.resolve(id, resolution, by?)     -- once only; fires onResolved
--   IncidentService.onChanged(fn)                     -- anything changed (dispatch rebroadcasts)
--   IncidentService.onResolved(fn(incident))          -- progression / rewards hook
--   IncidentService.claimReward(id, player, kind?) -> bool   -- true once per player per incident (per kind)

local Players = game:GetService("Players")
local Util = require(game:GetService("ReplicatedStorage").Shared.Util)

export type Audience = "police" | "fire" | "medical" | "tow" | "mechanic" | "publicworks"
export type Priority = number -- 1 emergency, 2 urgent, 3 routine
export type UnitStatus = "assigned" | "enroute" | "onscene" | "transporting"
export type Status = "pending" | "active" | "resolved" | "cancelled"
export type Source = "player" | "environment" | "npc"
-- Display only (the board chip): how the call came in. `source` stays the director's notion.
export type Origin = "report" | "automated" | "officer" | "service"

export type Incident = {
	id: number,
	ref: string, -- readable id shown to players, e.g. "OC-0042"
	audience: Audience, -- who gets it on their board
	category: string, -- "911", "alarm", "fire", "person_down", "panic", ...
	priority: Priority,
	status: Status,
	text: string,
	position: Vector3,
	caller: string,
	created: number,
	updated: number,
	resolvedAt: number?,
	resolution: string?,
	units: { [Player]: UnitStatus },
	subject: Player?, -- person the incident is about (e.g. who is down), if any
	lifetime: number?, -- seconds before an unanswered incident expires (default UNASSIGNED_LIFETIME)
	source: Source, -- who caused it: a player, the environment, or an NPC
	generatorId: string?, -- set when the event director (or a generator) produced it
	origin: Origin, -- report (player 911/panic), automated, officer (self-started), service (service request)
	sceneId: string?, -- shared scene this incident belongs to (composite events like a collision)
	-- Investigation state (EvidenceService). SERVER ONLY: never put these in a view or an attribute.
	suspects: { [number]: boolean }, -- userIds that collected evidence points at
	evidenceBy: { [number]: boolean }, -- law userIds who collected evidence for this incident
	linkSeen: { [string]: boolean }, -- "officerId:targetId": the officer was shown the evidence match
}

export type CreateArgs = {
	audience: Audience,
	category: string,
	priority: Priority?,
	text: string,
	position: Vector3,
	caller: string?,
	subject: Player?,
	lifetime: number?,
	source: Source?, -- default "player"
	generatorId: string?,
	origin: Origin?, -- derived from source/category when omitted
	sceneId: string?,
}

local OFFICER_CATEGORIES: { [string]: boolean } = { traffic_stop = true, pursuit = true }

local UNASSIGNED_LIFETIME = 300 -- nobody responded: auto-cancel after this
local ASSIGNED_LIFETIME = 900 -- someone is on it: give them longer
local MAX_ACTIVE = 20

local IncidentService = {}

local incidents: { Incident } = {} -- active, newest first
local byId: { [number]: Incident } = {}
local nextId = 1
local changedCallbacks: { () -> () } = {}
local resolvedCallbacks: { (Incident) -> () } = {}
local createdCallbacks: { (Incident) -> () } = {}
local rewarded: { [number]: { [string]: boolean } } = {} -- incident id -> "userId" or "userId:kind" already paid

local now = Util.now

local function changed()
	for _, fn in changedCallbacks do
		task.spawn(fn)
	end
end

local function removeActive(incident: Incident)
	local i = table.find(incidents, incident)
	if i then
		table.remove(incidents, i)
	end
	-- Keep it addressable a little while for late reward claims, then forget it
	task.delay(600, function()
		byId[incident.id] = nil
		rewarded[incident.id] = nil
	end)
end

local function deriveOrigin(args: CreateArgs): Origin
	if args.generatorId or (args.source or "player") ~= "player" then
		return "automated"
	elseif OFFICER_CATEGORIES[args.category] then
		return "officer"
	end
	return "report"
end

function IncidentService.create(args: CreateArgs): Incident
	local t = now()
	local incident: Incident = {
		id = nextId,
		ref = string.format("OC-%04d", nextId),
		audience = args.audience,
		category = args.category,
		priority = math.clamp(args.priority or 2, 1, 3),
		status = "pending",
		text = args.text,
		position = args.position,
		caller = args.caller or "Automatic",
		created = t,
		updated = t,
		units = {},
		subject = args.subject,
		lifetime = args.lifetime,
		source = args.source or "player",
		generatorId = args.generatorId,
		origin = args.origin or deriveOrigin(args),
		sceneId = args.sceneId,
		suspects = {},
		evidenceBy = {},
		linkSeen = {},
	}
	nextId += 1
	table.insert(incidents, 1, incident)
	byId[incident.id] = incident
	while #incidents > MAX_ACTIVE do
		local oldest = incidents[#incidents]
		oldest.status = "cancelled"
		oldest.resolution = "Dropped (board full)"
		removeActive(oldest)
	end
	for _, fn in createdCallbacks do
		task.spawn(fn, incident)
	end
	changed()
	return incident
end

function IncidentService.get(id: unknown): Incident?
	return if typeof(id) == "number" then byId[id] else nil
end

function IncidentService.active(): { Incident }
	return incidents
end

-- The incident this player is currently on, if any
function IncidentService.assignedTo(player: Player): Incident?
	for _, incident in incidents do
		if incident.units[player] then
			return incident
		end
	end
	return nil
end

function IncidentService.assign(player: Player, id: number): boolean
	local incident = byId[id]
	if not incident or incident.status == "resolved" or incident.status == "cancelled" then
		return false
	end
	-- One incident at a time
	local current = IncidentService.assignedTo(player)
	if current and current ~= incident then
		IncidentService.unassign(player, current.id)
	end
	incident.units[player] = "enroute"
	player:SetAttribute("UnitStatus", "enroute")
	incident.status = "active"
	incident.updated = now()
	changed()
	return true
end

function IncidentService.unassign(player: Player, id: number)
	local incident = byId[id]
	if not incident or not incident.units[player] then
		return
	end
	incident.units[player] = nil
	player:SetAttribute("UnitStatus", "available")
	if next(incident.units) == nil and incident.status == "active" then
		incident.status = "pending"
	end
	incident.updated = now()
	changed()
end

function IncidentService.setStatus(player: Player, status: UnitStatus): boolean
	local incident = IncidentService.assignedTo(player)
	if not incident then
		return false
	end
	incident.units[player] = status
	player:SetAttribute("UnitStatus", status)
	incident.updated = now()
	changed()
	return true
end

-- Closes an incident. Returns false if it was already closed (so rewards can't double up).
function IncidentService.resolve(id: number, resolution: string, cancelled: boolean?): boolean
	local incident = byId[id]
	if not incident or incident.status == "resolved" or incident.status == "cancelled" then
		return false
	end
	incident.status = if cancelled then "cancelled" else "resolved"
	incident.resolution = resolution
	incident.resolvedAt = now()
	for unit in incident.units do
		if unit.Parent then
			unit:SetAttribute("UnitStatus", "available")
		end
	end
	removeActive(incident)
	if not cancelled then
		for _, fn in resolvedCallbacks do
			task.spawn(fn, incident)
		end
	end
	changed()
	return true
end

-- Refreshes an open incident (keeps it from expiring) and optionally rewrites its text. Used by services that
-- track a long-running piece of work (power outage, road segment) and show progress on the board.
function IncidentService.touch(id: number, text: string?)
	local incident = byId[id]
	if not incident or incident.status == "resolved" or incident.status == "cancelled" then
		return
	end
	if text then
		incident.text = text
	end
	incident.updated = now()
	changed()
end

-- Finds the open incident of a category about a given player (e.g. their "person down" call)
function IncidentService.findBySubject(subject: Player, category: string): Incident?
	for _, incident in incidents do
		if incident.subject == subject and incident.category == category then
			return incident
		end
	end
	return nil
end

-- True when this officer collected evidence for the incident that links the target AND was shown the
-- match (MDT person line), so using it as grounds or for a warrant reveals nothing they didn't know.
function IncidentService.suspectLinkKnown(incident: Incident, officer: Player, target: Player): boolean
	return incident.suspects[target.UserId] == true
		and incident.evidenceBy[officer.UserId] == true
		and incident.linkSeen[`{officer.UserId}:{target.UserId}`] == true
end

-- True the first time a player claims a reward for an incident, false after that.
-- `kind` gives a separate claim (e.g. "cash") so different rewards don't block each other.
function IncidentService.claimReward(id: number, player: Player, kind: string?): boolean
	if not byId[id] then
		return false -- unknown or long gone
	end
	local paid = rewarded[id]
	if not paid then
		paid = {}
		rewarded[id] = paid
	end
	local key = if kind then `{player.UserId}:{kind}` else tostring(player.UserId)
	if paid[key] then
		return false
	end
	paid[key] = true
	return true
end

function IncidentService.onChanged(fn: () -> ())
	table.insert(changedCallbacks, fn)
end

function IncidentService.onCreated(fn: (Incident) -> ())
	table.insert(createdCallbacks, fn)
end

function IncidentService.onResolved(fn: (Incident) -> ())
	table.insert(resolvedCallbacks, fn)
end

function IncidentService.start()
	Players.PlayerRemoving:Connect(function(player)
		local incident = IncidentService.assignedTo(player)
		if incident then
			IncidentService.unassign(player, incident.id)
		end
		for _, other in incidents do
			if other.subject == player then
				other.subject = nil
			end
		end
	end)

	-- Expire stale incidents
	task.spawn(function()
		while true do
			task.wait(15)
			local t = now()
			for i = #incidents, 1, -1 do
				local incident = incidents[i]
				local base = incident.lifetime or UNASSIGNED_LIFETIME
			local limit = if next(incident.units) then math.max(ASSIGNED_LIFETIME, base) else base
				if t - incident.updated > limit then
					IncidentService.resolve(incident.id, "Expired", true)
				end
			end
		end
	end)
end

return IncidentService
