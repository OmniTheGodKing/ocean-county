--!strict
-- Saves each player's profile: cash, record, citations, owned vehicles.
-- Other systems call DataService.addCash / takeCash / addRecord etc.
-- Storage is ProfileStore (vendor/ProfileStore): it autosaves, saves on leave and shutdown,
-- and session-locks each profile so two servers can't both write it (no duped cash).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")

local Economy = require(ReplicatedStorage.Shared.Economy)
local ProfileStore = require(ServerScriptService.Vendor.ProfileStore)
local CustodyState = require(script.Parent.CustodyState)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)
local Registration = require(ReplicatedStorage.Shared.Registration)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local STORE_NAME = "PlayerData_v1"
local MAX_HISTORY = 10

export type Entry = { t: number, text: string, amount: number, id: string? }
-- A finished traffic stop (blueprint 10.1)
export type StopRecord = { t: number, ref: string, officer: string, reason: string, resolution: string, citations: { string } }
-- Time left on something that should survive leaving (jail, wanted). Frozen while offline.
export type Pending = { seconds: number, reason: string }
-- minutes = eligible duty minutes in this agency; stats = service statistics (arrests, citations, ...), never rewarded
export type AgencyProgress = { minutes: number, rank: string, certs: { [string]: boolean }, stats: { [string]: number } }
-- tier "" = no home. rentUntil is an os.time() expiry (0 for owned houses). guests keyed by tostring(UserId).
export type Home = {
	tier: string,
	rentUntil: number,
	spawnAtHome: boolean,
	locked: boolean,
	guests: { [string]: boolean },
	furniture: { any }, -- later pass
}
-- ids from Shared.Customization; a missing field means factory paint / stock wheels / generated plate
export type VehicleMods = { paint: string?, wheels: string?, plate: string? }
-- A traffic citation on a vehicle record. mailed = camera fine mailed to the owner (counts toward registration);
-- paid = settled. Officer-written ones are paid at the stop (paid = true from the start).
export type Citation = { id: string, kind: string, fine: number, mailed: boolean, at: number, paid: boolean, officer: string? }
-- v8: the vehicle's permanent identity. type = Shared.Vehicles id. registration = "valid" | "flagged" | "suspended".
export type VehicleRecord = {
	id: string,
	type: string,
	plate: string,
	mods: VehicleMods,
	registration: string,
	unpaidCamera: number,
	citations: { Citation },
	-- v10: tow states. nil / false = normal. impounded: police impound, the owner pays Economy.IMPOUND_FEE at the
	-- Impound lot before spawning it. towedTo = "repair": left at Greenville Auto Repair, respawned there for free.
	impounded: boolean?,
	towedTo: string?,
	-- v16: the car's condition, 0-100 each. Saved when the car despawns (and every so often while it's out), so
	-- rejoining isn't a free refuel and repair. nil on a record that predates v16; read through VehicleService (defaults 100).
	fuel: number?,
	health: number?,
}
-- v11: an inbox message (MailService). from = sender label, read = opened in the phone.
export type Mail = { id: string, t: number, from: string, subject: string, body: string, read: boolean }
export type VehicleSetup = { package: string?, lights: { [string]: boolean }? }
export type Profile = {
	version: number, -- schema version, see migrate()
	cash: number,
	arrests: number, -- times arrested
	bookings: number, -- times this player booked someone (as police)
	record: { Entry }, -- last arrests: text = charges, amount = seconds
	citations: { Entry }, -- last tickets: text = reason, amount = fine
	vehicles: { [string]: boolean }, -- bought civilian vehicles
	-- v2
	jail: Pending, -- unserved jail time (moved here from the old JailTime_v1 store)
	legacyJailChecked: boolean, -- true once the old JailTime_v1 store was read for this player
	wanted: Pending, -- unresolved wanted status
	agencies: { [string]: AgencyProgress }, -- per team id: duty minutes, rank, certifications, service stats
	jobs: { [string]: number }, -- per civilian job id: completed tasks (proficiency)
	settings: { [string]: any },
	-- v3
	wantedLevel: number, -- 1-4, goes with wanted
	rep: number, -- criminal reputation (cosmetic titles only)
	-- v4
	stops: { StopRecord }, -- last finished traffic stops (as the driver)
	-- v5
	home: Home, -- housing (HousingService)
	-- v6
	vehicleMods: { [string]: VehicleMods }, -- Mod Shop choices per vehicle id
	-- v7
	progressDay: { day: number, minutes: number }, -- UTC day number and duty minutes counted toward progression that day (daily cap)
	-- v8: records are the source of truth for owned cars; `vehicles` and `vehicleMods` above stay readable (legacy)
	vehicleRecords: { [string]: VehicleRecord }, -- keyed by record id
	identity: { license: string },
	-- v9: warrants that ended (cleared by staff, booked, expired). History only: never makes anyone wanted or grounded.
	clearedHistory: { Entry }, -- text = how it ended, amount = warrant level
	-- v11: phone inbox (newest first, capped by MailService) and whether the welcome mail was sent
	mail: { Mail },
	mailWelcomed: boolean,
	-- v12: first-join onboarding (TutorialService). path = the path the player picked ("" until they do).
	tutorial: { done: boolean, path: string },
	-- v13: valid arrests that passed the farming guards (ProgressionService.creditArrest). Unlocks SWAT, SERT, ERT and SBI.
	arrestCredits: number,
	-- v14: the Berkeley County set (docs/BC_SYSTEMS_DESIGN.md)
	gear: { [string]: boolean }, -- StoreItems ids bought once and kept
	outfits: { [string]: boolean }, -- bought outfits
	outfit: { [string]: string }, -- last outfit worn, per team id
	packages: { [string]: boolean }, -- bought vehicle packages, "vehicleId:packageId"
	vehicleSetup: { [string]: VehicleSetup }, -- last package and light options per vehicle id
	radioVoice: boolean, -- the VC Radio switch: false = radio is text only
}

local SCHEMA_VERSION = 16

local DataService = {}

-- A duty action the server itself saw (cuff, stop, treatment...), per player. See DataService.noteDutyAction.
local lastAction: { [Player]: number } = {}

-- Services call this when they validate a real duty action for a player (a cuff, a stop, a treatment, a rescue).
-- Server-side only; never wired to a remote. It keeps emergency duty pay running and corroborates a DutyPing.
function DataService.noteDutyAction(player: Player)
	lastAction[player] = os.clock()
end

local TEMPLATE: Profile = {
	version = SCHEMA_VERSION,
	cash = Economy.STARTING_CASH,
	arrests = 0,
	bookings = 0,
	record = {},
	citations = {},
	vehicles = {},
	jail = { seconds = 0, reason = "" },
	legacyJailChecked = false,
	wanted = { seconds = 0, reason = "" },
	agencies = {},
	jobs = {},
	settings = {},
	wantedLevel = 0,
	rep = 0,
	stops = {},
	home = { tier = "", rentUntil = 0, spawnAtHome = false, locked = false, guests = {}, furniture = {} },
	vehicleMods = {},
	progressDay = { day = 0, minutes = 0 },
	vehicleRecords = {},
	identity = { license = "valid" },
	clearedHistory = {},
	mail = {},
	mailWelcomed = false,
	tutorial = { done = false, path = "" },
	arrestCredits = 0,
	gear = {},
	outfits = {},
	outfit = {},
	packages = {},
	vehicleSetup = {},
	radioVoice = true,
}

local store = ProfileStore.New(STORE_NAME, TEMPLATE)
local sessions: { [Player]: any } = {} -- ProfileStore profile objects
-- Every function below reads and writes the saved table directly
local profiles: { [Player]: Profile } = {}
local loadedCallbacks: { (Player, Profile) -> () } = {}
local leavingCallbacks: { (Player, Profile) -> () } = {}

-- Upgrades old saves. Runs before Reconcile, so missing fields still look missing here.
-- Add a step for each new SCHEMA_VERSION; never remove old ones.
local function migrate(data: any)
	local from = if typeof(data.version) == "number" then data.version else 1
	-- v1 -> v2: new fields only, Reconcile adds them. Jail time is pulled from the old
	-- store by JailService on first load (legacyJailChecked).
	-- v2 -> v3: wantedLevel and rep, new fields only. Old saves with wanted time get level 1.
	if from < 3 and typeof(data.wanted) == "table" and (data.wanted.seconds or 0) > 0 then
		data.wantedLevel = 1
	end
	-- v3 -> v4: stops, new field only (Reconcile adds it)
	-- v4 -> v5: home, new field only
	-- v5 -> v6: vehicleMods, new field only
	-- v6 -> v7: agency xp replaced by duty minutes; old incident XP dropped, rank and certs kept
	if from < 7 and typeof(data.agencies) == "table" then
		for _, entry in data.agencies do
			if typeof(entry) == "table" then
				entry.minutes = 0
				entry.stats = {}
				entry.xp = nil
			end
		end
	end
	-- v7 -> v8: vehicle records (id, permanent plate, registration, citations) and identity
	if from < 8 then
		local records: { [string]: any } = {}
		local types: { [string]: boolean } = { Sedan = true } -- the free starter car is customizable too
		if typeof(data.vehicles) == "table" then
			for vehicleType, have in data.vehicles do
				if have == true then
					types[vehicleType] = true
				end
			end
		end
		local legacyMods: any = if typeof(data.vehicleMods) == "table" then data.vehicleMods else {}
		for vehicleType, old in legacyMods do
			if typeof(old) == "table" then
				types[vehicleType] = true
			end
		end
		local taken: { [string]: boolean } = {}
		for vehicleType in types do
			local old: any = legacyMods[vehicleType]
			local mods: { [string]: any } = {}
			if typeof(old) == "table" then
				for _, field in { "paint", "wheels", "plate" } do
					if typeof(old[field]) == "string" then
						mods[field] = old[field]
					end
				end
			end
			local plate: string = if typeof(mods.plate) == "string" then mods.plate else Registration.newPlate()
			while taken[plate] do
				plate = Registration.newPlate()
			end
			taken[plate] = true
			local id = HttpService:GenerateGUID(false)
			records[id] = {
				id = id,
				type = vehicleType,
				plate = plate,
				mods = mods,
				registration = "valid",
				unpaidCamera = 0,
				citations = {},
				impounded = false,
			}
		end
		data.vehicleRecords = records
		data.identity = { license = "valid" }
	end
	-- v8 -> v9: clearedHistory (warrant history). Convictions are the existing arrests/record fields.
	if from < 9 and typeof(data.clearedHistory) ~= "table" then
		data.clearedHistory = {}
	end
	-- v9 -> v10: tow states on vehicle records (impounded, towedTo). Missing means normal; just make the flag explicit.
	if from < 10 and typeof(data.vehicleRecords) == "table" then
		for _, record in data.vehicleRecords do
			if typeof(record) == "table" and record.impounded == nil then
				record.impounded = false
			end
		end
	end
	-- v10 -> v11: phone inbox. Old saves get an empty inbox; the welcome mail goes out on the next load.
	if from < 11 then
		if typeof(data.mail) ~= "table" then
			data.mail = {}
		end
		data.mailWelcomed = false
	end
	-- v11 -> v12: onboarding state; existing players count as done
	if from < 12 then
		data.tutorial = { done = true, path = "" }
	end
	-- v12 -> v13: arrestCredits, new field only. Starts at 0: old bookings had no repeat limit.
	-- v13 -> v14: gear, outfits, outfit, packages, vehicleSetup. New fields only.
	-- v14 -> v15: radioVoice, new field only.
	-- v15 -> v16: fuel and health on every vehicle record. Existing records start full (100); nothing else is touched.
	if from < 16 and typeof(data.vehicleRecords) == "table" then
		for _, record in data.vehicleRecords do
			if typeof(record) == "table" then
				if typeof(record.fuel) ~= "number" then
					record.fuel = 100
				end
				if typeof(record.health) ~= "number" then
					record.health = 100
				end
			end
		end
	end
	if from < SCHEMA_VERSION then
		data.version = SCHEMA_VERSION
	end
end

-- Runs fn once the player's save is loaded (right away if it already is).
function DataService.onLoaded(fn: (Player, Profile) -> ())
	table.insert(loadedCallbacks, fn)
	for player, profile in profiles do
		task.spawn(fn, player, profile)
	end
end

-- Runs fn each payroll tick (every 5s) for a player on an emergency team who counts as eligible active
-- duty (same test as the paycheck). fn(player, teamId, seconds). ProgressionService credits duty minutes.
local dutyTickCallbacks: { (Player, string, number) -> () } = {}

function DataService.onDutyTick(fn: (Player, string, number) -> ())
	table.insert(dutyTickCallbacks, fn)
end

-- Runs fn right before the player's save is written for the last time (they're leaving).
-- Use it to store anything that lives on the player while they're in game.
function DataService.onLeaving(fn: (Player, Profile) -> ())
	table.insert(leavingCallbacks, fn)
end

-- Leaving hooks run exactly once per session, before the final save, whichever comes first:
-- PlayerRemoving, or ProfileStore ending the session itself (shutdown, another server).
export type LeaveReason = "left" | "shutdown" | "kicked"
local leaveRan: { [Player]: boolean } = {}
local leaveReasons: { [Player]: LeaveReason } = {}
local kickedByAdmin: { [Player]: boolean } = {}
local closing = false

-- AdminService calls this just before kicking or banning someone: leaving is then not evasion
function DataService.markKicked(player: Player)
	kickedByAdmin[player] = true
end

-- Why this player is leaving. Only meaningful while leaving hooks run (and shortly after).
function DataService.leaveReason(player: Player): LeaveReason
	return leaveReasons[player] or "left"
end

local function runLeaveHooks(player: Player, data: Profile, profileReason: string?)
	if leaveRan[player] then
		return
	end
	leaveRan[player] = true
	local reason: LeaveReason = "left"
	if profileReason == "Shutdown" or closing or ProfileStore.IsClosing then
		reason = "shutdown"
	elseif profileReason == "External" or kickedByAdmin[player] then
		reason = "kicked"
	end
	leaveReasons[player] = reason
	for _, fn in leavingCallbacks do
		local ok, err = pcall(fn, player, data)
		if not ok then
			warn(`[DataService] leaving hook failed for {player.Name}: {err}`)
		end
	end
	task.delay(60, function()
		leaveRan[player] = nil
		leaveReasons[player] = nil
		kickedByAdmin[player] = nil
	end)
end

local function publish(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	player:SetAttribute("Cash", profile.cash)
	local stats = player:FindFirstChild("leaderstats")
	local cash = stats and stats:FindFirstChild("Cash")
	if cash and cash:IsA("IntValue") then
		cash.Value = math.floor(profile.cash)
	end
end

local function pushHistory(list: { Entry }, entry: Entry)
	table.insert(list, 1, entry)
	while #list > MAX_HISTORY do
		table.remove(list)
	end
end

function DataService.get(player: Player): Profile?
	return profiles[player]
end

function DataService.cash(player: Player): number
	local profile = profiles[player]
	return if profile then profile.cash else 0
end

-- Money audit hook: ModerationService subscribes. (player, delta, reason, newBalance)
local moneyListeners: { (Player, number, string, number) -> () } = {}

function DataService.onMoney(fn: (Player, number, string, number) -> ())
	table.insert(moneyListeners, fn)
end

-- Session-only list of this player's last money changes (the phone's Bank app). Newest first.
export type MoneyEntry = { t: number, delta: number, reason: string, balance: number }
local recentMoneyLog: { [Player]: { MoneyEntry } } = {}

function DataService.recentMoney(player: Player): { MoneyEntry }
	local list = recentMoneyLog[player]
	return if list then table.clone(list) else {}
end

local function moneyChanged(player: Player, delta: number, reason: string?, balance: number)
	if delta == 0 then
		return
	end
	local log = recentMoneyLog[player]
	if not log then
		log = {}
		recentMoneyLog[player] = log
	end
	table.insert(log, 1, { t = os.time(), delta = delta, reason = reason or "", balance = balance })
	while #log > MAX_HISTORY do
		table.remove(log)
	end
	for _, fn in moneyListeners do
		task.spawn(fn, player, delta, reason or "", balance)
	end
end

function DataService.addCash(player: Player, amount: number, reason: string?)
	local profile = profiles[player]
	if not profile or amount ~= amount then -- nil or NaN
		return
	end
	local before = profile.cash
	profile.cash = math.floor(profile.cash + amount)
	publish(player)
	moneyChanged(player, profile.cash - before, reason, profile.cash)
end

-- Takes money only if they have enough. Returns whether it went through.
function DataService.takeCash(player: Player, amount: number, reason: string?): boolean
	local profile = profiles[player]
	if not profile or amount < 0 or profile.cash < amount then
		return false
	end
	local before = profile.cash
	profile.cash = math.floor(profile.cash - amount)
	publish(player)
	moneyChanged(player, profile.cash - before, reason, profile.cash)
	return true
end

-- Takes up to `amount`, returns how much was actually taken (fines can't go negative)
function DataService.takeUpTo(player: Player, amount: number, reason: string?): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	local taken = math.clamp(math.floor(amount), 0, math.max(profile.cash, 0))
	profile.cash -= taken
	publish(player)
	moneyChanged(player, -taken, reason, profile.cash)
	return taken
end

function DataService.addArrest(player: Player, charges: string, seconds: number)
	local profile = profiles[player]
	if profile then
		profile.arrests += 1
		pushHistory(profile.record, { t = os.time(), text = charges, amount = seconds })
	end
end

-- A warrant ended: keep a short history line (shown on the MDT as "Cleared")
function DataService.addCleared(player: Player, text: string, level: number)
	local profile = profiles[player]
	if profile then
		pushHistory(profile.clearedHistory, { t = os.time(), text = string.sub(text, 1, 100), amount = level })
	end
end

function DataService.addBooking(officer: Player)
	local profile = profiles[officer]
	if profile then
		profile.bookings += 1
	end
end

function DataService.addCitation(player: Player, reason: string, fine: number, id: string?)
	local profile = profiles[player]
	if profile then
		pushHistory(profile.citations, { t = os.time(), text = reason, amount = fine, id = id })
	end
end

function DataService.addStop(player: Player, record: StopRecord)
	local profile = profiles[player]
	if profile then
		table.insert(profile.stops, 1, record)
		while #profile.stops > MAX_HISTORY do
			table.remove(profile.stops)
		end
	end
end

-- Runs fn(player) when a player's vehicle records change in a way their client should see
-- (a record was created, or a plate changed). VehicleRecords republishes the owner view.
local recordListeners: { (Player) -> () } = {}

function DataService.onRecordsChanged(fn: (Player) -> ())
	table.insert(recordListeners, fn)
end

local function recordsChanged(player: Player)
	for _, fn in recordListeners do
		task.spawn(fn, player)
	end
end

-- For systems that edit a record directly (towing) and want the owner's private view refreshed
function DataService.notifyRecordsChanged(player: Player)
	recordsChanged(player)
end

function DataService.recordForType(player: Player, vehicleType: string): VehicleRecord?
	local profile = profiles[player]
	if not profile then
		return nil
	end
	for _, record in profile.vehicleRecords do
		if record.type == vehicleType then
			return record
		end
	end
	return nil
end

-- The record for this vehicle type, created (permanent random plate, legacy mods copied) if the player has none yet
function DataService.ensureRecord(player: Player, vehicleType: string): VehicleRecord?
	local profile = profiles[player]
	if not profile then
		return nil
	end
	local existing = DataService.recordForType(player, vehicleType)
	if existing then
		return existing
	end
	local mods: VehicleMods = {}
	local old = profile.vehicleMods[vehicleType]
	if old then
		mods = { paint = old.paint, wheels = old.wheels, plate = old.plate }
	end
	local taken: { [string]: boolean } = {}
	for _, record in profile.vehicleRecords do
		taken[record.plate] = true
	end
	local plate = mods.plate or Registration.newPlate()
	while taken[plate] do
		plate = Registration.newPlate()
	end
	local id = HttpService:GenerateGUID(false)
	local record: VehicleRecord = {
		id = id,
		type = vehicleType,
		plate = plate,
		mods = mods,
		registration = "valid",
		unpaidCamera = 0,
		citations = {},
		impounded = false,
		fuel = 100,
		health = 100,
	}
	profile.vehicleRecords[id] = record
	recordsChanged(player)
	return record
end

function DataService.ownsVehicle(player: Player, vehicleId: string): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.vehicles[vehicleId] == true
end

function DataService.giveVehicle(player: Player, vehicleId: string)
	local profile = profiles[player]
	if profile then
		profile.vehicles[vehicleId] = true
		DataService.ensureRecord(player, vehicleId)
		player:SetAttribute("OwnedVehicles", DataService.ownedList(player))
	end
end

-- Read-only view of a vehicle's Mod Shop choices (empty table = all stock)
function DataService.getVehicleMods(player: Player, vehicleId: string): VehicleMods
	local profile = profiles[player]
	if not profile then
		return {}
	end
	local record = DataService.recordForType(player, vehicleId)
	if record then
		return record.mods
	end
	return profile.vehicleMods[vehicleId] or {} -- legacy, before the player had a record
end

function DataService.setVehicleMod(player: Player, vehicleId: string, field: "paint" | "wheels" | "plate", value: string?)
	local profile = profiles[player]
	if not profile then
		return
	end
	-- Records are the source of truth (the old vehicleMods table is left as it was)
	local record = DataService.ensureRecord(player, vehicleId)
	if not record then
		return
	end
	record.mods[field] = value
	if field == "plate" and value ~= nil then
		record.plate = value -- the worn plate; the record keeps its id, citations and registration
		recordsChanged(player)
	end
end

function DataService.ownedList(player: Player): string
	local profile = profiles[player]
	local ids = {}
	if profile then
		for id in profile.vehicles do
			table.insert(ids, id)
		end
	end
	return table.concat(ids, ",")
end

function DataService.isLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

function DataService.start()
	game:BindToClose(function()
		closing = true
	end)

	ProfileStore.OnError:Connect(function(message, storeName, key)
		warn(`[DataService] {storeName} {key}: {message}`)
	end)

	local function onPlayerAdded(player: Player)
		local stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		local cash = Instance.new("IntValue")
		cash.Name = "Cash"
		cash.Parent = stats
		stats.Parent = player

		local session = store:StartSessionAsync(`Player_{player.UserId}`, {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})
		if session == nil then
			-- Roblox couldn't load it (or they left while it loaded)
			if player.Parent == Players then
				player:Kick("Couldn't load your Ocean County data. Please rejoin.")
			end
			return
		end
		session:AddUserId(player.UserId) -- lets Roblox find it for data-deletion requests
		migrate(session.Data)
		session:Reconcile() -- fills in fields added since they last played
		session.OnLastSave:Connect(function(reason)
			runLeaveHooks(player, session.Data :: Profile, reason)
		end)
		session.OnSessionEnd:Connect(function()
			sessions[player] = nil
			profiles[player] = nil
			if player.Parent == Players then
				player:Kick("Your data was opened on another server. Please rejoin.")
			end
		end)
		if player.Parent ~= Players then
			session:EndSession()
			return
		end
		sessions[player] = session
		profiles[player] = session.Data :: Profile
		publish(player)
		player:SetAttribute("OwnedVehicles", DataService.ownedList(player))
		DataService.ensureRecord(player, "Sedan") -- the free starter car (new players have no migrated record)
		for _, fn in loadedCallbacks do
			task.spawn(fn, player, session.Data :: Profile)
		end
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			recentMoneyLog[player] = nil
		end)
		local session = sessions[player]
		if session then
			task.wait() -- one frame: lets a shutdown's BindToClose set "closing" first
			runLeaveHooks(player, session.Data :: Profile, nil)
			session:EndSession() -- saves and releases the lock
		end
	end)

	-- Duty payroll. This part is for eligible duty TIME only. Arrest pay is separate (ProgressionService.creditArrest).
	-- Eligible = on a team with a PAYCHECKS entry, has a character, not jailed, and active.
	-- Active = moved (>4 studs between 10s samples) (remotes no longer count: the minimap polls the server on a loop),
	-- or sent a client input heartbeat (DutyPing) within the activity window.
	-- Seconds are counted server-side every TICK; one paycheck per PAYCHECK_INTERVAL seconds.
	-- The counter follows the player across team changes (no reset, so no double pay) and is
	-- dropped when they leave the server.
	local TICK = 5
	local SAMPLE_EVERY = 10
	local lastPos: { [Player]: Vector3 } = {}
	local lastMoved: { [Player]: number } = {}
	local lastPing: { [Player]: number } = {}
	local dutySeconds: { [Player]: number } = {}
	local idleNotified: { [Player]: boolean } = {}
	local sinceSample = 0

	local dutyPing = ReplicatedStorage.Remotes.DutyPing :: RemoteEvent
	dutyPing.OnServerEvent:Connect(function(player: Player)
		if RateLimit.allow(player, "DutyPing", 1, 20) then
			lastPing[player] = os.clock()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastPos[player] = nil
		lastMoved[player] = nil
		lastPing[player] = nil
		lastAction[player] = nil
		dutySeconds[player] = nil
		idleNotified[player] = nil
	end)

	-- Civilians: moved, or a client input heartbeat (DutyPing) inside the window. Emergency teams: the heartbeat alone
	-- is a client claim and doesn't count (an exploit can fire it forever); they need something the server saw:
	-- movement (which includes driving), being assigned to an incident (keeps a stationary scene or post paying),
	-- or a server-seen duty action (DataService.noteDutyAction), or a DutyPing corroborated by an agency vehicle or station. Pay amounts and rates are unchanged.
	-- A client DutyPing alone is a claim. It counts only with something the server can see backing it up:
	-- sitting in a vehicle that belongs to their agency, standing in their station (a FleetDesk within STATION_RANGE),
	-- or having just done a validated duty action (lastAction, checked by the caller).
	local STATION_RANGE = 120
	local function pingCorroborated(player: Player, teamId: string): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local seat = humanoid and humanoid.SeatPart
		local car = if seat then seat.Parent else nil
		if car and car:GetAttribute("Police") == true then
			local config = Vehicles.byId[tostring(car:GetAttribute("VehicleId"))]
			if config and config.teams and table.find(config.teams, teamId) then
				return true
			end
		end
		local root = Util.rootOf(player)
		if root then
			for _, desk in CollectionService:GetTagged("FleetDesk") do
				if desk:IsA("BasePart") and (desk.Position - root.Position).Magnitude <= STATION_RANGE then
					return true
				end
			end
		end
		return false
	end

	local function isActive(player: Player, window: number, emergency: boolean, teamId: string?): boolean
		if emergency then
			if IncidentService.assignedTo(player) ~= nil then
				return true
			end
			local last = math.max(lastMoved[player] or 0, lastAction[player] or 0)
			if os.clock() - last > window and teamId and os.clock() - (lastPing[player] or -math.huge) <= window and pingCorroborated(player, teamId) then
				return true
			end
			return os.clock() - last <= window
		end
		local last = math.max(lastMoved[player] or 0, lastPing[player] or 0)
		return os.clock() - last <= window
	end

	local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent
	task.spawn(function()
		while true do
			task.wait(TICK)
			sinceSample += TICK
			if sinceSample >= SAMPLE_EVERY then
				sinceSample = 0
				for _, player in Players:GetPlayers() do
					local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
					if root and root:IsA("BasePart") then
						local before = lastPos[player]
						if not before or (root.Position - before).Magnitude > 4 then
							lastMoved[player] = os.clock()
						end
						lastPos[player] = root.Position
					end
				end
			end

			for _, player in Players:GetPlayers() do
				local id = Util.teamIdOf(player)
				local pay = if id then Economy.PAYCHECKS[id] else nil
				if not pay or not player.Character or CustodyState.isJailed(player) then
					continue -- not on duty (or jailed): no time, and idle state is left alone
				end
				local window = if id == "Civilian" then Economy.ACTIVE_WINDOW else Economy.DUTY_ACTIVE_WINDOW
				if isActive(player, window, id ~= "Civilian", id) then
					idleNotified[player] = nil
					local total = (dutySeconds[player] or 0) + TICK
					if total >= Economy.PAYCHECK_INTERVAL then
						total -= Economy.PAYCHECK_INTERVAL
						DataService.addCash(player, pay, "paycheck")
						notify:FireClient(player, `Paycheck +${pay} (duty pay)`)
					end
					dutySeconds[player] = total
					if id and id ~= "Civilian" then
						for _, fn in dutyTickCallbacks do
							task.spawn(fn, player, id, TICK)
						end
					end
				elseif not idleNotified[player] then
					idleNotified[player] = true
					notify:FireClient(player, "You're idle. Duty pay is paused.")
				end
			end
		end
	end)
end

return DataService
