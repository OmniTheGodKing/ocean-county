--!strict
-- Chat commands for admins. Type them in chat, e.g. "/bring kendrick" or "/money kendrick 5000"
-- (":" works too, but the new chat box can eat a leading ":" as an emoji shortcut).
-- Admins: the game's owner, anyone in ADMINS, and everyone while testing in Studio.
--
--   :kick name [reason]       :ban name [reason]      :unban userId
--   :tp name (go to them)     :bring name             :team name teamId
--   :jail name seconds        :release name           :money name amount
--   :unwant name (or :clear name)           :fire (start a fire)     :announce message
--   :rank name Rank Name      :cert name academy
--   :hours name minutes       (adjust their duty minutes in their current agency, can be negative; logged)
--   :arrests name count       (set their arrest count for unlocks)
--   :stats name               (per-agency duty hours, rank, certs and service stats)
--   :log (last 10 admin actions on this server)
--   :weather kind             :time hour               :medical (spawn an NPC call)
--   :outage [district]        (power outage; random district if none; caps apply)   :debris (fallen branches on a road)
--   :snow                     (snow weather + snow on road segments)              :clearweather (clear weather, restore power, clear roads)
--   :director                 (event director status per generator)
--   :collision                (force a composite collision scene: police, EMS and tow parts)
--   :bodycam [name]           (last 10 body cam events for them, or overall)
--   :reports                  (last 10 player reports)
--   :dmg name                 (last 10 damage log entries involving them)
--   :money name               (with no amount: last 10 money log entries; with amount: gives cash)
--   :flags                    (last 10 automatic suspicion flags; nothing is ever auto-punished)
--   :camfine name amount      (TEST STUB: mails a camera fine to that player's spawned car; 3 unpaid = flagged, 5 = suspended)
--   :speed                    (toggle a readout of your own car's speed vs the limit, a toast every 2s)
--   :signals                  (each traffic signal intersection's current state; flashing red during an outage)
--   :evidence [name]          (spawn test evidence at your position for a fake incident; the named player is the culprit, default you)
--   Studio-only solo test helpers (refused on live servers even for admins):
--   :towcall                  (open a generated wreck tow call)     :customer (open an NPC mechanic customer order)
--   :policecall               (open a routine police call)          :pwtask   (open a routine Public Works task)
--   :want name [level 1-4]    (make them wanted)                    :crash [health] (set your own car's Health, default 40)
--   :fire structure victim    (force a trapped victim on a structure fire)
--   :fuel [amount]            (set your own car's Fuel, default 10)  (:fire, :medical, :collision, :outage, :debris, :snow already exist)
-- Every command is logged (AdminLog_v1 DataStore, last 200). Bans use Players:BanAsync.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BodyCamService = require(script.Parent.BodyCamService)
local CollisionService = require(script.Parent.CollisionService)
local DataService = require(script.Parent.DataService)
local EventDirector = require(script.Parent.EventDirector)
local EvidenceService = require(script.Parent.EvidenceService)
local FireService = require(script.Parent.FireService)
local CrimeService = require(script.Parent.CrimeService)
local JailService = require(script.Parent.JailService)
local MechanicService = require(script.Parent.MechanicService)
local MedicalService = require(script.Parent.MedicalService)
local ModerationService = require(script.Parent.ModerationService)
local PoliceCallService = require(script.Parent.PoliceCallService)
local PowerService = require(script.Parent.PowerService)
local RoadService = require(script.Parent.RoadService)
local Districts = require(game:GetService("ReplicatedStorage").Shared.Districts)
local ProgressionService = require(script.Parent.ProgressionService)
local SignalService = require(script.Parent.SignalService)
local TeamService = require(script.Parent.TeamService)
local TowService = require(script.Parent.TowService)
local TrafficService = require(script.Parent.TrafficService)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)
local WeatherService = require(script.Parent.WeatherService)
local JobList = require(ReplicatedStorage.Shared.JobList)
local Util = require(ReplicatedStorage.Shared.Util)

local ADMINS: { number } = {
	-- Add Roblox user ids here, e.g. 12345678,
}

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local AdminService = {}
local banStore: DataStore? = nil -- legacy bans (before Players:BanAsync); still checked on join
local logStore: DataStore? = nil

-- Admin action log: kept in memory, flushed to AdminLog_v1 (last LOG_KEEP entries) every 30s
type LogEntry = { t: number, admin: string, adminId: number, text: string }
local LOG_KEEP = 200
local pendingLog: { LogEntry } = {}
local recentLog: { LogEntry } = {}

local function logAction(admin: Player, text: string)
	local entry = { t = os.time(), admin = admin.Name, adminId = admin.UserId, text = string.sub(text, 1, 200) }
	table.insert(pendingLog, entry)
	table.insert(recentLog, entry)
	while #recentLog > 50 do
		table.remove(recentLog, 1)
	end
	print(`[Admin] {admin.Name}: {entry.text}`)
end

local function flushLog()
	if not logStore or #pendingLog == 0 or RunService:IsStudio() then
		pendingLog = {}
		return
	end
	local batch = pendingLog
	pendingLog = {}
	local ok, err = pcall(function()
		(logStore :: DataStore):UpdateAsync("log", function(old: any)
			local list = if typeof(old) == "table" then old else {}
			for _, e in batch do
				table.insert(list, e)
			end
			while #list > LOG_KEEP do
				table.remove(list, 1)
			end
			return list
		end)
	end)
	if not ok then
		warn(`[AdminService] couldn't save admin log: {err}`)
		for i, e in batch do -- try again next flush
			table.insert(pendingLog, i, e)
		end
	end
end

-- Roblox's ban system (catches alt accounts, works across servers). Falls back to the legacy
-- store if it isn't available (e.g. some Studio sessions).
local function ban(userId: number, reason: string): boolean
	local ok = pcall(function()
		Players:BanAsync({
			UserIds = { userId },
			ApplyToUniverse = true,
			Duration = -1,
			DisplayReason = reason,
			PrivateReason = reason,
			ExcludeAltAccounts = false,
		})
	end)
	if not ok and banStore then
		ok = pcall(function()
			(banStore :: DataStore):SetAsync(tostring(userId), reason)
		end)
	end
	return ok
end

local function unban(userId: number): boolean
	local ok = pcall(function()
		Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	if banStore then
		local legacyOk = pcall(function()
			(banStore :: DataStore):RemoveAsync(tostring(userId))
		end)
		ok = ok or legacyOk
	end
	return ok
end

local function isAdmin(player: Player): boolean
	return RunService:IsStudio() or player.UserId == game.CreatorId or table.find(ADMINS, player.UserId) ~= nil
end

local function find(name: string?): Player?
	if not name then
		return nil
	end
	local lower = string.lower(name)
	for _, p in Players:GetPlayers() do
		if string.sub(string.lower(p.Name), 1, #lower) == lower or string.sub(string.lower(p.DisplayName), 1, #lower) == lower then
			return p
		end
	end
	return nil
end

local rootOf = Util.rootOf

local function showLog(admin: Player, kind: string, userId: number?)
	local entries = ModerationService.recent(kind, userId, 10)
	if #entries == 0 then
		notify:FireClient(admin, `No {kind} entries yet.`)
	end
	for _, e in entries do
		notify:FireClient(admin, ModerationService.describe(kind, e), 10)
	end
end

local function run(admin: Player, message: string)
	local args = string.split(message, " ")
	local command = string.lower(string.sub(table.remove(args, 1) or "", 2))
	local target = find(args[1])
	local rest = table.concat(args, " ", 2)

	-- Solo-test helpers only run in Studio, never on a live server
	local function studioOnly(): boolean
		if not RunService:IsStudio() then
			notify:FireClient(admin, "That test command only works in Studio.")
			return false
		end
		return true
	end

	local STUDIO_COMMANDS = { towcall = true, customer = true, policecall = true, pwtask = true, want = true, crash = true, fuel = true }
	if STUDIO_COMMANDS[command] and not studioOnly() then
		return -- one message on a live server, not this plus "Unknown command"
	end

	local function need(): Player?
		if not target then
			notify:FireClient(admin, `No player matches "{args[1] or ""}".`)
		end
		return target
	end

	if command == "kick" and need() then
		local kicked = target :: Player
		DataService.markKicked(kicked)
		kicked:Kick(if rest ~= "" then rest else "Kicked by an admin.")
	elseif command == "ban" and need() then
		local t = target :: Player
		local reason = if rest ~= "" then rest else "Banned by staff"
		local saved = ban(t.UserId, reason)
		if t.Parent then
			DataService.markKicked(t)
			t:Kick("Banned: " .. reason)
		end
		notify:FireClient(admin, if saved then `Banned {t.Name}.` else `Kicked {t.Name}, but the ban didn't save. Try again.`)
	elseif command == "unban" then
		local id = tonumber(args[1])
		if id then
			notify:FireClient(admin, if unban(id) then `Unbanned {id}.` else `Couldn't unban {id}.`)
		end
	elseif command == "log" then
		local from = math.max(1, #recentLog - 9)
		for i = from, #recentLog do
			local e = recentLog[i]
			notify:FireClient(admin, `{os.date("!%H:%M", e.t)} {e.admin}: {e.text}`, 8)
		end
	elseif command == "bodycam" then
		if args[1] and not target then
			notify:FireClient(admin, `No player matches "{args[1]}".`)
			return
		end
		local entries = BodyCamService.recent(if target then target.UserId else nil, 10)
		if #entries == 0 then
			notify:FireClient(admin, "No body cam events yet.")
		end
		for _, e in entries do
			local ref = if e.incident then ` [{e.incident}]` else ""
			local reason = if e.reason then ` {e.reason}` else ""
			notify:FireClient(admin, `{os.date("!%H:%M", e.t)} {e.name} {e.event}{ref}{reason}`, 8)
		end
	elseif command == "tp" and need() then
		local a, b = rootOf(admin), rootOf(target :: Player)
		if a and b and admin.Character then
			admin.Character:PivotTo(b.CFrame * CFrame.new(0, 0, 5))
		end
	elseif command == "bring" and need() then
		local a, b = rootOf(admin), rootOf(target :: Player)
		local character = (target :: Player).Character
		if a and b and character then
			character:PivotTo(a.CFrame * CFrame.new(0, 0, -5))
		end
	elseif command == "team" and need() then
		-- Any id from the Jobs menu (GPD, SBI, Trucker...). Skips requirements and agency slot limits.
		for _, entry in JobList.list do
			if string.lower(entry.id) == string.lower(args[2] or "") then
				TeamService.assign(target :: Player, entry, nil)
				return
			end
		end
		notify:FireClient(admin, "Unknown or closed team.")
	elseif command == "arrests" and need() then
		local count = tonumber(args[2])
		if count and ProgressionService.setArrestCredits(target :: Player, count) then
			notify:FireClient(admin, `Set {(target :: Player).DisplayName}'s unlock arrests to {math.max(0, math.floor(count))}.`)
		else
			notify:FireClient(admin, "Usage: :arrests name count")
		end
	elseif command == "jail" and need() then
		local seconds = math.clamp(tonumber(args[2]) or 120, 10, 3600)
		JailService.sentence(target :: Player, seconds, "Admin jail")
		notify:FireClient(admin, `Jailed {(target :: Player).DisplayName} for {seconds}s.`)
	elseif command == "release" and need() then
		JailService.free(target :: Player)
	elseif command == "money" and need() then
		if args[2] == nil then
			-- :money name  -> money log
			showLog(admin, "money", (target :: Player).UserId)
			return
		end
		local amount = tonumber(args[2]) or 0
		DataService.addCash(target :: Player, amount, "admin")
		notify:FireClient(admin, `Gave {(target :: Player).DisplayName} ${amount}.`)
	elseif command == "dmg" and need() then
		showLog(admin, "damage", (target :: Player).UserId)
	elseif command == "reports" then
		showLog(admin, "report", nil)
	elseif command == "flags" then
		showLog(admin, "flag", nil)
	elseif (command == "unwant" or command == "clear") and need() then
		-- Ends the warrant and records "Cleared by staff" in their history
		CrimeService.resolveWarrant(target :: Player, "Cleared by staff")
	elseif command == "rank" and need() then
		-- :rank name Rank Name   (on the agency they're playing now)
		local t = target :: Player
		local teamId = t.Team and t.Team:GetAttribute("TeamId")
		if typeof(teamId) ~= "string" then
			notify:FireClient(admin, "They aren't on a team.")
			return
		end
		local _, result = ProgressionService.appoint(t, teamId, rest)
		notify:FireClient(admin, result, 6)
	elseif command == "hours" and need() then
		-- :hours name minutes  (adjusts duty minutes on the agency they're playing now; logged like every command)
		local t = target :: Player
		local teamId = Util.teamIdOf(t)
		local delta = math.clamp(math.floor(tonumber(args[2]) or 0), -100000, 100000)
		local total = if teamId and delta ~= 0 then ProgressionService.adjustMinutes(t, teamId, delta) else nil
		if total then
			notify:FireClient(admin, `{t.DisplayName} now has {total} duty minutes in {teamId}.`, 6)
		else
			notify:FireClient(admin, "Usage: :hours name minutes (they need to be on an agency).")
		end
	elseif command == "stats" and need() then
		for _, line in ProgressionService.describe(target :: Player) do
			notify:FireClient(admin, line, 10)
		end
	elseif command == "cert" and need() then
		-- :cert name academy
		local t = target :: Player
		local teamId = t.Team and t.Team:GetAttribute("TeamId")
		if typeof(teamId) == "string" and args[2] then
			ProgressionService.grantCert(t, teamId, string.lower(args[2]))
			notify:FireClient(admin, `Gave {t.DisplayName} the {string.lower(args[2])} cert for {teamId}.`)
		end
	elseif command == "weather" then
		-- :weather clear | cloudy | light_rain | heavy_rain | fog | snow | thunderstorm (heavy rain with lightning)
		local kind = string.lower(args[1] or "")
		if kind == "thunderstorm" then
			WeatherService.set("heavy_rain", false, true)
			notify:FireClient(admin, "Weather: thunderstorm.")
		else
			WeatherService.set(kind :: any, false, false)
			notify:FireClient(admin, if workspace:GetAttribute("Weather") == kind then `Weather: {kind}.` else "Use clear, cloudy, light_rain, heavy_rain, thunderstorm, fog or snow.")
		end
	elseif command == "outage" then
		-- :outage [district]  (greenville, millbrook, hardenville, pelican, sandy, dunmore)
		local district = if args[1] and args[1] ~= "" then Districts.find(table.concat(args, " ")) else nil
		if args[1] and args[1] ~= "" and not district then
			notify:FireClient(admin, "Unknown district.")
		else
			local _, outageMessage = PowerService.triggerOutage(if district then district.id else nil)
			notify:FireClient(admin, outageMessage)
		end
	elseif command == "debris" then
		local _, debrisMessage = RoadService.spawnDebris()
		notify:FireClient(admin, debrisMessage)
	elseif command == "snow" then
		WeatherService.set("snow")
		local _, snowMessage = RoadService.applySnow(2)
		notify:FireClient(admin, snowMessage)
	elseif command == "clearweather" then
		WeatherService.set("clear")
		PowerService.restoreAll()
		RoadService.clearAll()
		notify:FireClient(admin, "Weather clear, power restored, roads cleared.")
	elseif command == "time" then
		-- :time 21  (hour of day, 0-23)
		local hour = tonumber(args[1])
		if hour then
			WeatherService.setHour(hour)
			notify:FireClient(admin, `Clock set to {hour}:00.`)
		end
	elseif command == "medical" then
		local ok = MedicalService.spawnCall()
		notify:FireClient(admin, if ok then "Medical call created." else "A medical call is already open (or no spots).")
	elseif command == "fire" then
		-- :fire [brush | vehicle | structure | dumpster]  (unknown or missing = random)
		local opts: FireService.StartOpts? = nil
		if string.lower(args[2] or "") == "victim" then
			if not studioOnly() then
				return
			end
			opts = { forceVictim = true }
		end
		local ok = FireService.startFire(nil, args[1], opts)
		notify:FireClient(admin, if ok then "Fire started." else "A generated fire is already active (or no fire spots).")
	elseif command == "collision" then
		local ok = CollisionService.spawnScene(true) ~= nil
		notify:FireClient(admin, if ok then "Collision scene created." elseif CollisionService.isActive() then "Collision scene created (nobody on duty, AI only)." else "A collision scene is already active (or no free spots).")
	elseif command == "director" then
		for _, line in EventDirector.status() do
			notify:FireClient(admin, line, 8)
		end
	elseif command == "camfine" and need() then
		-- :camfine name amount  (stub until real cameras exist; for testing registration thresholds)
		local t = target :: Player
		local amount = math.clamp(math.floor(tonumber(args[2]) or 0), 0, 10000)
		local model = VehicleService.ownedBy(t)
		if amount <= 0 then
			notify:FireClient(admin, "Usage: :camfine name amount")
		elseif not model then
			notify:FireClient(admin, `{t.DisplayName} doesn't have a vehicle out.`)
		elseif VehicleRecords.addCitation(model, { kind = "Camera test", fine = amount, mailed = true, at = os.time() }) then
			notify:FireClient(admin, `Mailed a ${amount} camera fine to {t.DisplayName}.`)
		else
			notify:FireClient(admin, "That vehicle has no record (only personal cars do).")
		end
	elseif command == "speed" then
		local on = TrafficService.toggleDebug(admin)
		notify:FireClient(admin, if on then "Speed readout on (your car vs the limit, every 2s)." else "Speed readout off.")
	elseif command == "signals" then
		for _, line in SignalService.describe() do
			notify:FireClient(admin, line, 8)
		end
	elseif command == "evidence" then
		local ref = EvidenceService.spawnTest(admin, target or admin)
		notify:FireClient(admin, if ref then `Test evidence spawned for {ref}.` else "Couldn't spawn evidence (no character).")
	elseif command == "towcall" then
		local id = TowService.spawnWreck()
		notify:FireClient(admin, if id then "Tow call created (wreck)." else "A wreck call is already open (or no spots).")
	elseif command == "customer" then
		local id = MechanicService.spawnCustomer()
		notify:FireClient(admin, if id then "Mechanic customer order created." else "No free repair slot.")
	elseif command == "policecall" then
		local id = PoliceCallService.spawnCall()
		notify:FireClient(admin, if id then "Police call created." else "Police call cap reached (or no spots).")
	elseif command == "pwtask" then
		local id = RoadService.spawnRoutine()
		notify:FireClient(admin, if id then "Public Works task created." else "Public Works task cap reached (or no spot).")
	elseif command == "want" and need() then
		local t = target :: Player
		local level = math.clamp(math.floor(tonumber(args[2]) or 1), 1, 4)
		CrimeService.makeWanted(t, "Admin test", level)
		notify:FireClient(admin, `{t.DisplayName} is wanted, level {level}.`)
	elseif (command == "crash" or command == "fuel") then
		local model = VehicleService.ownedBy(admin)
		local attribute = if command == "crash" then "Health" else "Fuel"
		if not model or model:GetAttribute(attribute) == nil then
			notify:FireClient(admin, "Spawn a personal car first (Sedan or a bought car).")
		else
			-- :crash and :fuel take the number as their first argument (args[1] is not a player name here)
			local value = math.clamp(tonumber(args[1]) or (if command == "crash" then 40 else 10), 0, 100)
			model:SetAttribute(attribute, value)
			notify:FireClient(admin, `{attribute} set to {value}.`)
		end
	elseif command == "announce" then
		local text = table.concat(args, " ")
		for _, p in Players:GetPlayers() do
			notify:FireClient(p, `[Announcement] {text}`, 8)
		end
	else
		notify:FireClient(admin, `Unknown command :{command}`)
	end
end

function AdminService.start()
	ModerationService.setAdminCheck(isAdmin)
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore("Bans_v1")
	end)
	if ok then
		banStore = result
	end
	local logOk, logResult = pcall(function()
		return DataStoreService:GetDataStore("AdminLog_v1")
	end)
	if logOk then
		logStore = logResult
	end
	task.spawn(function()
		while true do
			task.wait(30)
			flushLog()
		end
	end)
	game:BindToClose(flushLog)

	local function onPlayerAdded(player: Player)
		if banStore then
			local found, reason = pcall(function()
				return (banStore :: DataStore):GetAsync(tostring(player.UserId))
			end)
			if found and reason then
				player:Kick("Banned: " .. tostring(reason))
				return
			end
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end

	-- Player.Chatted doesn't fire under TextChatService. The AdminChat client script
	-- forwards any chat message starting with ":" here; only admins get a result.
	local adminCommand = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("AdminCommand") :: RemoteEvent
	local last: { [Player]: number } = {}
	adminCommand.OnServerEvent:Connect(function(player, text)
		if typeof(text) ~= "string" or #text > 300 or string.sub(text, 1, 1) ~= ":" or not isAdmin(player) then
			return
		end
		local now = os.clock()
		if last[player] and now - last[player] < 0.3 then
			return
		end
		last[player] = now
		logAction(player, text)
		run(player, text)
	end)
	Players.PlayerRemoving:Connect(function(player)
		last[player] = nil
	end)
end

return AdminService
