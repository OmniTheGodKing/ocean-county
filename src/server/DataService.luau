--!strict
-- Saves each player's profile: cash, record, citations, owned vehicles.
-- Other systems call DataService.addCash / takeCash / addRecord etc.
-- Storage is ProfileStore (vendor/ProfileStore): it autosaves, saves on leave and shutdown,
-- and session-locks each profile so two servers can't both write it (no duped cash).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Economy = require(ReplicatedStorage.Shared.Economy)
local ProfileStore = require(ServerScriptService.Vendor.ProfileStore)
local CustodyState = require(script.Parent.CustodyState)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)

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
}

local SCHEMA_VERSION = 7

local DataService = {}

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

local function moneyChanged(player: Player, delta: number, reason: string?, balance: number)
	if delta == 0 then
		return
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

function DataService.ownsVehicle(player: Player, vehicleId: string): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.vehicles[vehicleId] == true
end

function DataService.giveVehicle(player: Player, vehicleId: string)
	local profile = profiles[player]
	if profile then
		profile.vehicles[vehicleId] = true
		player:SetAttribute("OwnedVehicles", DataService.ownedList(player))
	end
end

-- Read-only view of a vehicle's Mod Shop choices (empty table = all stock)
function DataService.getVehicleMods(player: Player, vehicleId: string): VehicleMods
	local profile = profiles[player]
	local mods = profile and profile.vehicleMods[vehicleId]
	return mods or {}
end

function DataService.setVehicleMod(player: Player, vehicleId: string, field: "paint" | "wheels" | "plate", value: string?)
	local profile = profiles[player]
	if not profile then
		return
	end
	local mods = profile.vehicleMods[vehicleId]
	if not mods then
		mods = {}
		profile.vehicleMods[vehicleId] = mods
	end
	mods[field] = value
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
		for _, fn in loadedCallbacks do
			task.spawn(fn, player, session.Data :: Profile)
		end
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		local session = sessions[player]
		if session then
			for _, fn in leavingCallbacks do
				local ok, err = pcall(fn, player, session.Data)
				if not ok then
					warn(`[DataService] leaving hook failed for {player.Name}: {err}`)
				end
			end
			session:EndSession() -- saves and releases the lock
		end
	end)

	-- Duty payroll. Pay is for eligible duty TIME only (never for arrests, calls, fires etc.).
	-- Eligible = on a team with a PAYCHECKS entry, has a character, not jailed, and active.
	-- Active = moved (>4 studs between 10s samples), did something through a rate-limited remote,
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
		dutySeconds[player] = nil
		idleNotified[player] = nil
	end)

	local function isActive(player: Player, window: number): boolean
		local last = math.max(lastMoved[player] or 0, lastPing[player] or 0, RateLimit.lastAction(player))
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
				if isActive(player, window) then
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
