--!strict
-- 911 calls, the dispatch board for police / fire / EMS, the officer panic button, the instant new-call toast,
-- and the MDT remote (MDTQuery: search, person, plate, units, requestUnits, details). The old MDTLookup remote still answers.
--
-- Position on a board is rounded to about 40 studs until the player is attached to the call (exact only for attached units).
-- Details (initiator, information, approximate location, units on call) go only to attached units.
-- Nothing here ever sends wanted, warrant, suspect or grounds state; a refused person lookup gives one text whatever the hidden state is.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local CustodyState = require(script.Parent.CustodyState)
local Authorization = require(script.Parent.Authorization)
local BoloService = require(script.Parent.BoloService)
local CallsignService = require(script.Parent.CallsignService)
local DataService = require(script.Parent.DataService)
local EvidenceService = require(script.Parent.EvidenceService)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)
local Places = require(ReplicatedStorage.Shared.Places)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local CALLER_COOLDOWN = 30
local APPROX_GRID = 40 -- studs: call and unit positions are rounded to this until attached
local MAX_SEARCH_RESULTS = 8

local remotes = ReplicatedStorage.Remotes
local call911 = remotes.Call911 :: RemoteEvent
local dispatchAction = remotes.DispatchAction :: RemoteEvent
local dispatchUpdate = remotes.DispatchUpdate :: RemoteEvent
local mdtLookup = remotes.MDTLookup :: RemoteFunction
local mdtQuery = remotes.MDTQuery :: RemoteFunction
local callToast = remotes.CallToast :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

export type Kind = IncidentService.Audience

local DispatchService = {}

local lastCall: { [Player]: number } = {}

-- Which team hears which calls
local function receives(player: Player, kind: Kind): boolean
	local teamId = Util.teamIdOf(player)
	if not teamId then
		return false
	end
	local config = TeamConfig.byId[teamId]
	if kind == "police" then
		return config ~= nil and config.isLaw
	elseif kind == "fire" then
		return teamId == "OCFD"
	elseif kind == "tow" then
		return teamId == "Civilian" and player:GetAttribute("Job") == "Tow"
	elseif kind == "mechanic" then
		return teamId == "Civilian" and player:GetAttribute("Job") == "Mechanic"
	elseif kind == "publicworks" then
		return teamId == "Civilian" and player:GetAttribute("Job") == "PublicWorks"
	else
		return teamId == "OCEMS" or teamId == "OCFD"
	end
end

local teamIdOf = Util.teamIdOf

-- Police, fire or EMS
local function onDuty(player: Player): boolean
	local teamId = teamIdOf(player)
	local config = teamId and TeamConfig.byId[teamId]
	return config ~= nil and (config.isLaw or teamId == "OCFD" or teamId == "OCEMS")
end

local function approximate(position: Vector3): Vector3
	return Vector3.new(math.round(position.X / APPROX_GRID) * APPROX_GRID, position.Y, math.round(position.Z / APPROX_GRID) * APPROX_GRID)
end

-- What the board shows this player. Same fields the client always read, plus title / counts. Position is exact only
-- when the player is attached to the call; everyone else gets it rounded (and approximate = true).
local function view(incident: IncidentService.Incident, player: Player)
	local responders = {}
	local units = {}
	for unit, status in incident.units do
		table.insert(responders, unit.DisplayName)
		table.insert(units, { name = unit.DisplayName, status = status })
	end
	local attached = incident.units[player] ~= nil
	return {
		id = incident.id,
		ref = incident.ref,
		kind = incident.audience,
		category = incident.category,
		title = incident.title,
		text = incident.text,
		position = if attached then incident.position else approximate(incident.position),
		approximate = not attached,
		attached = attached,
		caller = incident.caller,
		created = incident.created,
		responders = responders,
		units = units,
		unitCount = #units,
		maxUnits = incident.maxUnits,
		unlimited = incident.category == "panic", -- never full
		full = IncidentService.isFull(incident),
		priority = incident.priority == 1, -- old clients: on/off flag
		level = incident.priority,
		status = incident.status,
		origin = incident.origin,
		fromPlayer = incident.source == "player", -- board sort: player-made first within a priority
	}
end

local function broadcast()
	local active = IncidentService.active()
	for _, player in Players:GetPlayers() do
		local visible = {}
		for _, incident in active do
			if receives(player, incident.audience) then
				table.insert(visible, view(incident, player))
			end
		end
		dispatchUpdate:FireClient(player, visible)
	end
end

-- Many changes in one frame turn into one broadcast
local broadcastQueued = false
local function queueBroadcast()
	if broadcastQueued then
		return
	end
	broadcastQueued = true
	task.defer(function()
		broadcastQueued = false
		broadcast()
	end)
end

-- Instant new-call toast to the receiving teams (same frame as the incident: IncidentService runs onCreated
-- callbacks right away). Fire, EMS and job players have no MDT, so they are pointed at the calls board.
local TOAST_AUDIENCES: { [string]: boolean } = { police = true, fire = true, medical = true }

local function announce(incident: IncidentService.Incident)
	if not TOAST_AUDIENCES[incident.audience] or incident.origin == "officer" then
		return -- an officer started that one themselves
	end
	local where = Places.format(Places.describe(incident.position))
	for _, player in Players:GetPlayers() do
		if receives(player, incident.audience) then
			local check = if Util.isLaw(player) then "Check your MDT for information!" else "Check your calls board!"
			callToast:FireClient(player, `NEW 911 CALL at {where}: '{incident.title}.' {check}`, incident.id)
		end
	end
end

-- Job audiences (tow, mechanic, Public Works) keep the plain notice for calls opened through open()
local function alert(incident: IncidentService.Incident)
	if TOAST_AUDIENCES[incident.audience] then
		return
	end
	for _, player in Players:GetPlayers() do
		if receives(player, incident.audience) then
			notify:FireClient(player, `{incident.ref} {incident.text}`, 5)
		end
	end
end

-- Full form: any system can open an incident and get it on the right boards.
function DispatchService.open(args: IncidentService.CreateArgs): IncidentService.Incident
	local incident = IncidentService.create(args)
	alert(incident)
	return incident
end

-- Old form, kept so existing callers work. priority = true means P1, otherwise P2.
function DispatchService.createCall(kind: Kind, text: string, position: Vector3, caller: string?, priority: boolean?, category: string?, subject: Player?, origin: IncidentService.Origin?): number
	local incident = DispatchService.open({
		audience = kind,
		category = category or (if caller then "911" else "alarm"),
		priority = if priority then 1 else 2,
		text = text,
		position = position,
		caller = caller,
		subject = subject,
		origin = origin,
	})
	return incident.id
end

local function filter(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

local function on911(player: Player, kind: unknown, text: unknown)
	if not RateLimit.allow(player, "Call911", 2) then
		return
	end
	if typeof(text) ~= "string" or (kind ~= "police" and kind ~= "fire" and kind ~= "medical") then
		return
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local t = workspace:GetServerTimeNow()
	if (lastCall[player] or 0) > t - CALLER_COOLDOWN then
		notify:FireClient(player, "Wait a bit before calling again.")
		return
	end
	text = string.sub(text, 1, 120)
	if #text < 3 then
		notify:FireClient(player, "Say what's going on.")
		return
	end
	local clean = filter(text, player)
	if not clean then
		notify:FireClient(player, "Couldn't send that. Try again.")
		return
	end
	lastCall[player] = t
	DispatchService.open({
		audience = kind :: Kind,
		category = "911",
		priority = 2,
		text = clean,
		position = root.Position,
		caller = player.DisplayName,
		subject = player,
		origin = "report",
	})
	notify:FireClient(player, "911: Help is on the way.")
end

-- A service can refuse a responder before they get assigned (TowService: own-car contracts, one tow at a time;
-- MechanicService: own-car orders).
-- Returns the refusal text, or nil to allow.
type RespondGate = (Player, IncidentService.Incident) -> string?
local respondGates: { RespondGate } = {}

-- Adds a gate (TowService, MechanicService each add theirs). The first refusal wins.
function DispatchService.setRespondGate(fn: RespondGate)
	table.insert(respondGates, fn)
end

local UNIT_STATUSES = { enroute = true, onscene = true, transporting = true }

local function onDispatchAction(player: Player, action: unknown, id: unknown)
	if not RateLimit.allow(player, "DispatchAction", 5) then
		return
	end
	local teamId = teamIdOf(player)
	if action == "panic" then
		local config = teamId and TeamConfig.byId[teamId]
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if config and onDuty(player) and root and root:IsA("BasePart") then
			local ready = RateLimit.cooldown(player, "Panic", 15)
			if not ready then
				return
			end
			DispatchService.open({
				audience = "police",
				category = "panic",
				priority = 1,
				text = `{if config.isLaw then "Officer" else "Responder"} needs assistance: {player.DisplayName}`,
				title = if config.isLaw then nil else "Responder Needs Assistance",
				initiator = if config.isLaw then nil else config.shortName,
				position = root.Position,
				caller = player.DisplayName,
				subject = player,
				origin = "report",
			})
		end
		return
	end
	if action == "status" then
		-- id carries the status name here
		if typeof(id) == "string" and UNIT_STATUSES[id] then
			IncidentService.setStatus(player, id :: IncidentService.UnitStatus)
		end
		return
	end
	local incident = IncidentService.get(id)
	if not incident or not receives(player, incident.audience) then
		return
	end
	local onIt = incident.units[player] ~= nil
	if action == "respond" and not onIt then
		local refusal: string? = nil
		for _, gate in respondGates do
			refusal = gate(player, incident)
			if refusal then
				break
			end
		end
		if refusal then
			notify:FireClient(player, refusal)
			return
		end
		if IncidentService.isFull(incident) then
			notify:FireClient(player, "That call is full.")
			return
		end
		IncidentService.assign(player, incident.id)
	elseif action == "unrespond" and onIt then
		IncidentService.unassign(player, incident.id)
	elseif action == "clear" then
		-- Only someone working the call can close it (stops people wiping the board)
		if not onIt then
			notify:FireClient(player, "Respond to the call before clearing it.")
			return
		end
		IncidentService.resolve(incident.id, `Cleared by {player.DisplayName}`)
	end
end

-- MDT -------------------------------------------------------------------------------

local function fmtTime(t: number): string
	return os.date("!%m/%d %H:%M", t) :: string
end

-- Set by CrimeService (it requires this module, so it hands wanted state over instead of us requiring it)
type WantedLookup = (Player) -> { reason: string }?
local wantedLookup: WantedLookup = function(_player)
	return nil
end

function DispatchService.setWantedProvider(fn: WantedLookup)
	wantedLookup = fn
end

local NEED_GROUNDS = "You need grounds to run this person (a stop or detention)."

-- Only called once the officer holds an "identity" grant on this person
local function lookupPlayer(officer: Player, target: Player): { string }
	local lines = { `NAME: {target.DisplayName} (@{target.Name})` }
	local team = target.Team
	table.insert(lines, `STATUS: {if team then team.Name else "Unknown"}`)
	local wanted = wantedLookup(target)
	if wanted then
		table.insert(lines, `*** WARRANT: {wanted.reason} ***`)
	end
	if CustodyState.isJailed(target) then
		table.insert(lines, "IN CUSTODY")
	end
	local profile = DataService.get(target)
	if profile then
		table.insert(lines, `CONVICTIONS: {profile.arrests}`)
		for _, e in profile.record do
			table.insert(lines, `  {fmtTime(e.t)}  {e.text} ({e.amount}s)`)
		end
		for _, e in profile.clearedHistory do
			table.insert(lines, `CLEARED: {e.text} {fmtTime(e.t)}`)
		end
		table.insert(lines, `CITATIONS: {#profile.citations}`)
		for _, e in profile.citations do
			table.insert(lines, `  {fmtTime(e.t)}  {e.text} (${e.amount})`)
		end
	end
	-- Only lines for evidence this officer collected; nothing at all when there is no match
	for _, line in EvidenceService.matchLines(officer, target) do
		table.insert(lines, line)
	end
	return lines
end

-- Name, username or callsign (partial). Case-insensitive. Matching only finds who the officer means.
local function normalize(query: string): string
	return string.upper((string.gsub(string.sub(query, 1, 40), "^%s+", "")))
end

local function callsignOf(player: Player): string?
	local value = CallsignService.of(player)
	return value
end

local function matchesQuery(target: Player, query: string): boolean
	if string.find(string.upper(target.Name), query, 1, true) or string.find(string.upper(target.DisplayName), query, 1, true) then
		return true
	end
	local callsign = callsignOf(target)
	return callsign ~= nil and string.find(callsign, query, 1, true) ~= nil
end

-- Plate: vehicle, plate, registration status, unpaid camera count and registered owner name only.
-- That's vehicle info. Nothing about the owner's personal wanted state or record.
local function plateLines(player: Player, plate: string): { string }?
	for _, model in game:GetService("CollectionService"):GetTagged("OCVehicle") do
		if model:GetAttribute("Plate") == plate then
			ModerationService.logInteraction(player, `MDT plate {plate}`, nil)
			local record = VehicleRecords.recordOf(model)
			local bolo = BoloService.forPlate(plate)
			local out = {
				`PLATE: {plate}`,
				`VEHICLE: {model.Name}`,
				`REGISTERED TO: {VehicleService.ownerNameOf(model) or "UNKNOWN"}`,
				`REGISTRATION: {string.upper(if record then record.registration else "valid")}`,
				`UNPAID CAMERA FINES: {if record then record.unpaidCamera else 0}`,
				`BOLO (vehicle only): {if bolo then bolo.reason else "none"}`,
			}
			-- Vehicle info only: shown to officers who collected the footage that named this plate
			local linked = EvidenceService.plateLinkLine(player, plate)
			if linked then
				table.insert(out, linked)
			end
			return out
		end
	end
	return nil
end

-- The identity-grant rule, in one place. A match with no grant (or nobody at all) gets the same refusal and the
-- same audit line shape, so the answer says nothing about records or warrants.
local function personLines(player: Player, target: Player?, label: string): { string }
	if target and Authorization.has(player, target, "identity") then
		ModerationService.logInteraction(player, `MDT person lookup (granted): {label}`, target)
		return lookupPlayer(player, target)
	end
	ModerationService.logInteraction(player, `MDT person lookup (refused): {label}`, target)
	return { NEED_GROUNDS }
end

local function isLawPlayer(player: Player): boolean
	local teamId = teamIdOf(player)
	local config = teamId and TeamConfig.byId[teamId]
	return config ~= nil and config.isLaw
end

-- Old remote, kept until no client uses it
local function onLookup(player: Player, query: unknown): { string }
	if not isLawPlayer(player) or typeof(query) ~= "string" then
		return { "Access denied." }
	end
	if not RateLimit.allow(player, "MDTLookup", 2) then
		return { "Too many lookups. Wait a second." }
	end
	local q = normalize(query)
	if #q < 2 then
		return { "Type a name or plate." }
	end
	local plate = plateLines(player, q)
	if plate then
		return plate
	end
	local match: Player? = nil
	for _, target in Players:GetPlayers() do
		if matchesQuery(target, q) then
			match = target
			break
		end
	end
	return personLines(player, match, q)
end

-- MDTQuery -----------------------------------------------------------------------------

-- Public Works has no scene work to open (it only pays environment tasks), so it isn't requestable here.
-- Tow is requested through TowService (an impound needs grounds), see setTowRequestHandler.
local SERVICE_AUDIENCE: { [string]: Kind } = { police = "police", fire = "fire", medical = "medical" }

type TowRequestHandler = (Player, IncidentService.Incident) -> (boolean, string)
local towRequestHandler: TowRequestHandler? = nil

-- TowService registers this (it requires DispatchService, so it can't be required back)
function DispatchService.setTowRequestHandler(fn: TowRequestHandler)
	towRequestHandler = fn
end

local function agencyLabel(player: Player): string
	local teamId = teamIdOf(player)
	local config = teamId and TeamConfig.byId[teamId]
	if config and (config.isLaw or teamId == "OCFD" or teamId == "OCEMS") then
		return config.shortName
	end
	return "Civilian"
end

local function search(player: Player, query: unknown): { [string]: any }
	if typeof(query) ~= "string" then
		return { ok = false, text = "Type a name, plate or callsign.", results = {} }
	end
	local q = normalize(query)
	if #q < 2 then
		return { ok = false, text = "Type a name, plate or callsign.", results = {} }
	end
	local results = {}
	-- Plates only match exactly (same exposure as before)
	for _, model in game:GetService("CollectionService"):GetTagged("OCVehicle") do
		if model:GetAttribute("Plate") == q then
			table.insert(results, { kind = "plate", key = q, label = q, sub = model.Name })
			break
		end
	end
	-- People: only what anyone could see (name, callsign, agency or Civilian). Nothing about records or warrants.
	for _, target in Players:GetPlayers() do
		if #results >= MAX_SEARCH_RESULTS then
			break
		end
		if matchesQuery(target, q) then
			local callsign = callsignOf(target)
			local agency = agencyLabel(target)
			table.insert(results, {
				kind = "person",
				key = tostring(target.UserId),
				label = `{target.DisplayName} (@{target.Name})`,
				sub = if callsign and agency ~= "Civilian" then `{agency} #{callsign}` else agency,
			})
		end
	end
	return { ok = true, text = if #results == 0 then "No results." else "", results = results }
end

local function person(player: Player, key: unknown): { [string]: any }
	local target: Player? = nil
	if typeof(key) == "string" then
		local id = tonumber(key)
		target = if id then Players:GetPlayerByUserId(id) else nil
	end
	return { ok = true, lines = personLines(player, target, if target then target.Name else "unknown") }
end

local function plate(player: Player, key: unknown): { [string]: any }
	local q = if typeof(key) == "string" then normalize(key) else ""
	local lines = if #q >= 2 then plateLines(player, q) else nil
	return { ok = lines ~= nil, lines = lines or { "No vehicle found." } }
end

-- Active units. Law sees law, fire and EMS; fire and EMS only see their own agency (for their minimap).
-- Position is exact only for a unit attached to a call, otherwise rounded.
local function units(player: Player): { [string]: any }
	local lawViewer = isLawPlayer(player)
	local myTeam = teamIdOf(player)
	local out = {}
	for _, unit in Players:GetPlayers() do
		if not onDuty(unit) or (not lawViewer and teamIdOf(unit) ~= myTeam) then
			continue
		end
		local root = Util.rootOf(unit)
		local incident = IncidentService.assignedTo(unit)
		local position: Vector3? = nil
		if root then
			-- Your own agency is exact (it's your crew on the minimap), others are rounded until they take a call
			position = if incident or teamIdOf(unit) == myTeam then root.Position else approximate(root.Position)
		end
		table.insert(out, {
			userId = unit.UserId,
			callsign = callsignOf(unit) or "----",
			name = unit.DisplayName,
			agency = agencyLabel(unit),
			status = (unit:GetAttribute("UnitStatus") :: string?) or "available",
			call = if incident then incident.ref else nil,
			attached = incident ~= nil,
			position = position,
		})
	end
	return { ok = true, units = out }
end

local function attachedIncident(player: Player, id: unknown): IncidentService.Incident?
	local incident = IncidentService.get(id)
	if incident and incident.units[player] ~= nil and incident.status ~= "resolved" and incident.status ~= "cancelled" then
		return incident
	end
	return nil
end

-- Full details, attached units only (one refusal for unknown, closed and not-attached)
local function details(player: Player, id: unknown): { [string]: any }
	local incident = attachedIncident(player, id)
	if not incident then
		return { ok = false, text = "Attach to the call to see its details." }
	end
	local onCall = {}
	for unit in incident.units do
		table.insert(onCall, { callsign = callsignOf(unit) or "----", name = unit.DisplayName })
	end
	return {
		ok = true,
		id = incident.id,
		ref = incident.ref,
		title = incident.title,
		initiator = incident.initiator,
		info = incident.info,
		approxLocation = Places.format(Places.describe(incident.position)),
		position = incident.position,
		units = onCall,
		maxUnits = incident.maxUnits,
		unlimited = incident.category == "panic",
		requested = table.clone(incident.requested),
	}
end

-- Request Units: a linked call for another service at the same scene. Attached units only, once per service per call.
local function requestUnits(player: Player, id: unknown, service: unknown): { [string]: any }
	local incident = attachedIncident(player, id)
	if service == "tow" and incident then
		-- A tow contract only opens when the vehicle at the scene has impound grounds (TowService checks)
		local handler = towRequestHandler
		if not handler then
			return { ok = false, text = "Tow isn't available." }
		end
		if incident.requested.tow then
			return { ok = false, text = "Already requested." }
		end
		local ok, text = handler(player, incident)
		if ok then
			incident.requested.tow = true
			ModerationService.logInteraction(player, `MDT request units (tow) for {incident.ref}`, nil)
		end
		return { ok = ok, text = text, requested = table.clone(incident.requested) }
	end
	local audience = if typeof(service) == "string" then SERVICE_AUDIENCE[service] else nil
	if not incident or not audience then
		return { ok = false, text = if incident then "That service can't be requested from here." else "Attach to the call first." }
	end
	if incident.requested[audience] then
		return { ok = false, text = "Already requested." }
	end
	incident.requested[audience] = true
	DispatchService.open({
		audience = audience :: Kind,
		category = "linked",
		priority = incident.priority,
		text = `Assist at {incident.ref}: {incident.title}`,
		position = incident.position,
		caller = callsignOf(player) or player.DisplayName,
		source = "player",
		origin = "service",
		sceneId = incident.sceneId or incident.ref,
	})
	ModerationService.logInteraction(player, `MDT request units ({audience}) for {incident.ref}`, nil)
	return { ok = true, text = "Units requested.", requested = table.clone(incident.requested) }
end

local function onQuery(player: Player, action: unknown, a: unknown, b: unknown): { [string]: any }
	if typeof(action) ~= "string" then
		return { ok = false, text = "Unknown action." }
	end
	local lawViewer = isLawPlayer(player)
	-- Units: law, and fire / EMS for their own agency. Everything else is law only (details also for any attached unit).
	if action == "units" then
		if not onDuty(player) then
			return { ok = false, text = "Access denied." }
		end
		if not RateLimit.allow(player, "MDTUnits", 2, 2) then
			return { ok = false, text = "Too fast." }
		end
		return units(player)
	end
	if action == "details" or action == "requestUnits" then
		if not onDuty(player) and not receives(player, "publicworks") and not receives(player, "tow") and not receives(player, "mechanic") then
			return { ok = false, text = "Access denied." }
		end
		if not RateLimit.allow(player, "MDTQuery", 4, 2) then
			return { ok = false, text = "Too fast." }
		end
		return if action == "details" then details(player, a) else requestUnits(player, a, b)
	end
	if not lawViewer then
		return { ok = false, text = "Access denied." }
	end
	if not RateLimit.allow(player, "MDTQuery", 4, 2) then
		return { ok = false, text = "Too many lookups. Wait a second." }
	end
	if action == "search" then
		return search(player, a)
	elseif action == "person" then
		return person(player, a)
	elseif action == "plate" then
		return plate(player, a)
	end
	return { ok = false, text = "Unknown action." }
end

function DispatchService.start()
	call911.OnServerEvent:Connect(on911)
	dispatchAction.OnServerEvent:Connect(onDispatchAction)
	mdtLookup.OnServerInvoke = onLookup
	mdtQuery.OnServerInvoke = onQuery
	IncidentService.onChanged(queueBroadcast)
	IncidentService.onCreated(announce)
	-- New players and team changes get the current board
	local function watch(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(queueBroadcast)
		player:GetAttributeChangedSignal("Job"):Connect(queueBroadcast) -- tow calls go to Job == "Tow"
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastCall[player] = nil
	end)
	-- Refresh now and then so call ages stay current
	task.spawn(function()
		while true do
			task.wait(30)
			broadcast()
		end
	end)
end

return DispatchService
