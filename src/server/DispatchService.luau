--!strict
-- 911 calls, the dispatch board for police / fire / EMS, the officer panic button, and MDT lookups.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local CustodyState = require(script.Parent.CustodyState)
local Authorization = require(script.Parent.Authorization)
local BoloService = require(script.Parent.BoloService)
local DataService = require(script.Parent.DataService)
local EvidenceService = require(script.Parent.EvidenceService)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local CALLER_COOLDOWN = 30

local remotes = ReplicatedStorage.Remotes
local call911 = remotes.Call911 :: RemoteEvent
local dispatchAction = remotes.DispatchAction :: RemoteEvent
local dispatchUpdate = remotes.DispatchUpdate :: RemoteEvent
local mdtLookup = remotes.MDTLookup :: RemoteFunction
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

-- What the board shows. Same fields the client always read, plus ref / level / status / units.
local function view(incident: IncidentService.Incident)
	local responders = {}
	local units = {}
	for unit, status in incident.units do
		table.insert(responders, unit.DisplayName)
		table.insert(units, { name = unit.DisplayName, status = status })
	end
	return {
		id = incident.id,
		ref = incident.ref,
		kind = incident.audience,
		category = incident.category,
		text = incident.text,
		position = incident.position,
		caller = incident.caller,
		created = incident.created,
		responders = responders,
		units = units,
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
				table.insert(visible, view(incident))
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

local function alert(incident: IncidentService.Incident)
	for _, player in Players:GetPlayers() do
		if receives(player, incident.audience) then
			notify:FireClient(player, `{if incident.priority == 1 then "PRIORITY: " else ""}{incident.ref} {incident.text}`, 5)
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
		if config and config.isLaw and root and root:IsA("BasePart") then
			local ready = RateLimit.cooldown(player, "Panic", 15)
			if not ready then
				return
			end
			DispatchService.open({
				audience = "police",
				category = "panic",
				priority = 1,
				text = `Officer needs assistance: {player.DisplayName}`,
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

local function onLookup(player: Player, query: unknown): { string }
	local teamId = teamIdOf(player)
	local config = teamId and TeamConfig.byId[teamId]
	if not config or not config.isLaw or typeof(query) ~= "string" then
		return { "Access denied." }
	end
	if not RateLimit.allow(player, "MDTLookup", 2) then
		return { "Too many lookups. Wait a second." }
	end
	query = string.upper((string.gsub(string.sub(query, 1, 40), "^%s+", "")))
	if #query < 2 then
		return { "Type a name or plate." }
	end
	-- Plate: vehicle, plate, registration status, unpaid camera count and registered owner name only.
	-- That's vehicle info. Nothing about the owner's personal wanted state or record.
	for _, model in game:GetService("CollectionService"):GetTagged("OCVehicle") do
		if model:GetAttribute("Plate") == query then
			ModerationService.logInteraction(player, `MDT plate {query}`, nil)
			local record = VehicleRecords.recordOf(model)
			local bolo = BoloService.forPlate(query)
			local out = {
				`PLATE: {query}`,
				`VEHICLE: {model.Name}`,
				`REGISTERED TO: {VehicleService.ownerNameOf(model) or "UNKNOWN"}`,
				`REGISTRATION: {string.upper(if record then record.registration else "valid")}`,
				`UNPAID CAMERA FINES: {if record then record.unpaidCamera else 0}`,
				`BOLO (vehicle only): {if bolo then bolo.reason else "none"}`,
			}
			-- Vehicle info only: shown to officers who collected the footage that named this plate
			local linked = EvidenceService.plateLinkLine(player, query)
			if linked then
				table.insert(out, linked)
			end
			return out
		end
	end
	-- Name (partial match on username or display name). Matching is only used to find who the officer
	-- means; the answer is the same refusal whether or not that person has a record or is wanted.
	local match: Player? = nil
	for _, target in Players:GetPlayers() do
		if string.find(string.upper(target.Name), query, 1, true) or string.find(string.upper(target.DisplayName), query, 1, true) then
			match = target
			break
		end
	end
	if match and Authorization.has(player, match, "identity") then
		ModerationService.logInteraction(player, `MDT person lookup (granted): {query}`, match)
		return lookupPlayer(player, match)
	end
	ModerationService.logInteraction(player, `MDT person lookup (refused): {query}`, match)
	return { NEED_GROUNDS }
end

function DispatchService.start()
	call911.OnServerEvent:Connect(on911)
	dispatchAction.OnServerEvent:Connect(onDispatchAction)
	mdtLookup.OnServerInvoke = onLookup
	IncidentService.onChanged(queueBroadcast)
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
