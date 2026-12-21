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
	-- What the MDT shows (derived from the category when the caller doesn't give them)
	title: string, -- short call type, e.g. "Vault Alarm"
	info: string, -- flavor text shown to attached units
	initiator: string, -- who reported it, e.g. "Alarm Company"
	maxUnits: number, -- 6 by default. Panic calls are never full (see isFull)
	requested: { [string]: boolean }, -- services already requested from this call (Request Units), server only
	-- Investigation state (EvidenceService). SERVER ONLY: never put these in a view or an attribute.
	grounded: boolean, -- pursuit calls: the officer had real grounds on the subject when it opened. SERVER ONLY.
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
	title: string?,
	info: string?,
	initiator: string?,
	maxUnits: number?,
	grounded: boolean?, -- see Incident.grounded
}

-- Flavor per category: every category in use. title is the call type, initiator who reported it, info what the
-- attached unit reads. A category not listed here gets a generic "Call for Service".
type Flavor = { title: string, initiator: string?, info: string }
local FLAVOR: { [string]: Flavor } = {
	["911"] = { title = "911 Call", info = "A caller reported an emergency. Check the details and respond." },
	alarm = { title = "Alarm Triggered", initiator = "Alarm Company", info = "An automatic alarm has been triggered. Investigate the cause and approach with caution!" },
	robbery = { title = "Robbery Alarm", initiator = "Alarm Company", info = "A silent alarm was tripped during a possible robbery. Approach with caution and look for anyone leaving the scene." },
	room_breach = { title = "Room Breach Detected", initiator = "Alarm Company", info = "Sensors show someone got into a secured room. Approach with caution!" },
	assault = { title = "Assault", info = "Someone reported a fight or an attack. Check on the people involved and keep the scene safe." },
	panic = { title = "Officer Needs Assistance", initiator = "Officer", info = "An officer pressed their panic button. Get there fast. Every unit is welcome on this call." },
	collision = { title = "Traffic Collision", initiator = "Passing motorist", info = "Vehicles have collided. Check for injuries, block traffic and clear the road." },
	fire = { title = "Fire", initiator = "Passerby", info = "Smoke and flames reported. Keep clear of the fire and look for anyone trapped." },
	medical = { title = "Medical Emergency", initiator = "Bystander", info = "Someone needs medical help. Assess and treat the patient, then transport if needed." },
	person_down = { title = "Person Down", initiator = "Bystander", info = "Someone has collapsed or been hurt. Check on them and call for medical help." },
	repair = { title = "Vehicle Repair", info = "A driver needs their vehicle repaired." },
	tow = { title = "Tow Request", info = "A vehicle needs a tow." },
	pursuit = { title = "Pursuit", initiator = "Officer", info = "A unit is in pursuit. Listen to the radio and set up to help." },
	traffic_stop = { title = "Traffic Stop", initiator = "Officer", info = "A unit has stopped a vehicle." },
	power_outage = { title = "Power Outage", initiator = "Grid monitor", info = "A district lost power. Find the faults and repair them." },
	pothole = { title = "Pothole", initiator = "Road inspection", info = "A pothole is damaging the road. Patch it." },
	streetlight = { title = "Streetlight Out", initiator = "Streetlight monitor", info = "A streetlight has gone dark. Replace the lamp." },
	road_debris = { title = "Road Debris", initiator = "Road monitor", info = "Debris is blocking the road. Clear it before someone crashes." },
	road_snow = { title = "Snow on Road", initiator = "Road monitor", info = "Snow is piling up on the road. Plow it." },
	routine_noise = { title = "Noise Complaint", initiator = "Neighbor", info = "Neighbors report loud noise. Ask them to keep it down." },
	routine_suspicious = { title = "Suspicious Person", initiator = "Passerby", info = "Someone is acting oddly. Check it out, but standing around isn't a crime." },
	routine_welfare = { title = "Welfare Check", initiator = "Family member", info = "A family member is worried about someone. Make sure they are alright." },
	routine_parking = { title = "Parking Complaint", initiator = "Resident", info = "A car is parked where it shouldn't be. Check it and ticket it if needed." },
	routine_collision = { title = "Minor Collision", initiator = "Driver", info = "A fender bender with no injuries reported. Help them exchange information." },
	routine_alarm = { title = "Alarm Triggered", initiator = "Alarm company", info = "An automatic alarm has gone off. Investigate the cause and approach with caution!" },
	linked = { title = "Units Requested", initiator = "Responding unit", info = "A responding unit asked for help at this scene. Check in with them on arrival." },
}
local GENERIC: Flavor = { title = "Call for Service", info = "Check the call, respond and report back." }

local DEFAULT_MAX_UNITS = 6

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
		title = "",
		info = "",
		initiator = "",
		maxUnits = math.max(1, math.floor(args.maxUnits or DEFAULT_MAX_UNITS)),
		requested = {},
		grounded = args.grounded == true,
		suspects = {},
		evidenceBy = {},
		linkSeen = {},
	}
	local flavor = FLAVOR[args.category] or GENERIC
	incident.title = args.title or flavor.title
	-- A player's 911 text is already filtered by DispatchService; it is the information for that call
	incident.info = args.info or (if args.category == "911" then args.text else flavor.info)
	incident.initiator = args.initiator or flavor.initiator or incident.caller
	nextId += 1
	table.insert(incidents, 1, incident)
	byId[incident.id] = incident
	while #incidents > MAX_ACTIVE do
		local oldest = incidents[#incidents]
		-- Normal close path so assigned units' status resets
		if not IncidentService.resolve(oldest.id, "Dropped (board full)", true) then
			removeActive(oldest)
		end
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

function IncidentService.unitCount(incident: Incident): number
	local count = 0
	for _ in incident.units do
		count += 1
	end
	return count
end

-- Full calls can't be joined. Panic calls are never full: every unit may answer an officer in trouble.
function IncidentService.isFull(incident: Incident): boolean
	return incident.category ~= "panic" and IncidentService.unitCount(incident) >= incident.maxUnits
end

function IncidentService.assign(player: Player, id: number): boolean
	local incident = byId[id]
	if not incident or incident.status == "resolved" or incident.status == "cancelled" then
		return false
	end
	if incident.units[player] == nil and IncidentService.isFull(incident) then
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
	-- Changing team or quitting / switching a civilian job takes you off the call you were on, so a
	-- former medic isn't left as a ghost unit on a call they can no longer work.
	local function watch(player: Player)
		local function drop()
			local incident = IncidentService.assignedTo(player)
			if incident then
				IncidentService.unassign(player, incident.id)
			end
		end
		player:GetPropertyChangedSignal("Team"):Connect(drop)
		player:GetAttributeChangedSignal("Job"):Connect(drop)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end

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
