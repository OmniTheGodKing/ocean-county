--!strict
-- Moderation tools (blueprint 13, and 8 for damage logs). Three parts:
--   1. Session event logs (ring buffers, 500 each): damage, money, interaction, plus flags and reports.
--   2. Detection, NOT punishment: simple flags (RDM suspicion, money spike) go to the flags log and
--      pop up as a toast for online admins. Nothing here ever kicks, bans or takes anything away.
--   3. Player reports: Report:FireServer("report", targetUserId, category, text). Reports are kept for
--      the session and appended to the Reports_v1 DataStore (last 300) with a snapshot of the recent
--      damage log for both players, so staff have evidence.
--
-- Other services call ModerationService.logDamage / logMoney / logInteraction. DataService can't
-- require this (it stays low-level): DataService.onMoney feeds logMoney instead.
-- This module must not require AdminService; AdminService passes its admin check to setAdminCheck.
--
-- Not hooked up: VDM logging. There is no vehicle-hits-player damage anywhere (VehicleService never
-- touches Humanoids), so there is nothing to log yet. Players can still report VDM by hand.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent
local reportRemote = ReplicatedStorage.Remotes.Report :: RemoteEvent

local MAX_ENTRIES = 500
local REPORTS_KEEP = 300
local TEXT_MAX = 200
local REPORT_COOLDOWN = 60 -- any report, per reporter
local REPORT_TARGET_COOLDOWN = 600 -- same target, per reporter
local FLAG_COOLDOWN = 600 -- per player per flag kind
local RDM_WINDOW = 300
local RDM_VICTIMS = 3
local RETALIATION_WINDOW = 120 -- victim hit the attacker this recently = not RDM
local MONEY_WINDOW = 600
local MONEY_LIMIT = 5000
local MONEY_IGNORED = { purchase = true, refund = true, admin = true } -- reasons that don't count as "earned"

local CATEGORIES = { "RDM", "VDM", "Fail-RP", "Harassment", "Exploiting", "Combat logging", "Agency abuse", "Reward farming", "Other" }

export type DamageEntry = {
	t: number,
	attackerId: number,
	attacker: string,
	victimId: number,
	victim: string,
	amount: number,
	weapon: string,
	attackerTeam: string,
	victimTeam: string,
	incident: string?,
	downed: boolean,
}
export type MoneyEntry = { t: number, userId: number, name: string, delta: number, reason: string, balance: number }
export type InteractionEntry = { t: number, userId: number, name: string, text: string, otherId: number?, other: string? }
export type FlagEntry = { t: number, userId: number, name: string, kind: string, text: string }
export type ReportEntry = {
	t: number,
	reporterId: number,
	reporter: string,
	targetId: number,
	target: string,
	category: string,
	text: string,
	evidence: { string },
}

local ModerationService = {}

local buffers: { [string]: { any } } = { damage = {}, money = {}, interaction = {}, flag = {}, report = {} }
local pendingReports: { ReportEntry } = {}
local reportStore: DataStore? = nil
local adminChecks: { (Player) -> boolean } = {}

local function push(kind: string, entry: any)
	local buffer = buffers[kind]
	table.insert(buffer, entry)
	while #buffer > MAX_ENTRIES do
		table.remove(buffer, 1)
	end
end

local function teamOf(player: Player): string
	return Util.teamIdOf(player) or "none"
end

local function hhmm(t: number): string
	return os.date("!%H:%M", t) :: string
end

function ModerationService.setAdminCheck(fn: (Player) -> boolean)
	adminChecks[1] = fn
end

function ModerationService.isAdmin(player: Player): boolean
	local check = adminChecks[1]
	return check ~= nil and check(player)
end

local function notifyAdmins(text: string)
	local check = adminChecks[1]
	if not check then
		return
	end
	for _, p in Players:GetPlayers() do
		if check(p) then
			notify:FireClient(p, text, 8)
		end
	end
end

-- Detection ---------------------------------------------------------------------------------

local lastFlag: { [string]: number } = {}

local function flag(player: Player, kind: string, text: string)
	local key = `{player.UserId}:{kind}`
	local now = os.clock()
	if (lastFlag[key] or -math.huge) + FLAG_COOLDOWN > now then
		return
	end
	lastFlag[key] = now
	push("flag", { t = os.time(), userId = player.UserId, name = player.Name, kind = kind, text = text } :: FlagEntry)
	notifyAdmins(`Flag ({kind}): {player.Name} {text}`)
end

type Down = { t: number, victimId: number, justified: boolean }
local downs: { [number]: { Down } } = {}

-- Did the victim hit the attacker first/recently, or are they working the same incident?
local function justified(attacker: Player, victim: Player, now: number): boolean
	local buffer = buffers.damage
	for i = #buffer, 1, -1 do
		local e: DamageEntry = buffer[i]
		if now - e.t > RETALIATION_WINDOW then
			break
		end
		if e.attackerId == victim.UserId and e.victimId == attacker.UserId then
			return true
		end
	end
	local mine = IncidentService.assignedTo(attacker)
	if mine and (mine.subject == victim or mine == IncidentService.assignedTo(victim)) then
		return true
	end
	return false
end

local function checkRdm(attacker: Player, victim: Player)
	if Util.isLaw(attacker) then
		return
	end
	local now = os.time()
	local list = downs[attacker.UserId]
	if not list then
		list = {}
		downs[attacker.UserId] = list
	end
	table.insert(list, { t = now, victimId = victim.UserId, justified = justified(attacker, victim, now) })
	local seen: { [number]: boolean } = {}
	local count = 0
	for i = #list, 1, -1 do
		local d = list[i]
		if now - d.t > RDM_WINDOW then
			table.remove(list, i)
		elseif not d.justified and not seen[d.victimId] then
			seen[d.victimId] = true
			count += 1
		end
	end
	if count >= RDM_VICTIMS then
		flag(attacker, "RDM suspicion", `downed {count} different players in 5 min with no incident or retaliation`)
	end
end

local gains: { [number]: { { t: number, amount: number } } } = {}

local function checkMoney(player: Player, delta: number, reason: string)
	if delta <= 0 or MONEY_IGNORED[reason] then
		return
	end
	local now = os.time()
	local list = gains[player.UserId]
	if not list then
		list = {}
		gains[player.UserId] = list
	end
	table.insert(list, { t = now, amount = delta })
	local total = 0
	for i = #list, 1, -1 do
		if now - list[i].t > MONEY_WINDOW then
			table.remove(list, i)
		else
			total += list[i].amount
		end
	end
	if total > MONEY_LIMIT then
		flag(player, "money spike", `gained ${total} in 10 min`)
	end
end

-- Logging API -------------------------------------------------------------------------------

function ModerationService.logDamage(attacker: Player?, victim: Player, amount: number, weapon: string?, downed: boolean)
	local incident = if attacker then IncidentService.assignedTo(attacker) else nil
	push("damage", {
		t = os.time(),
		attackerId = if attacker then attacker.UserId else 0,
		attacker = if attacker then attacker.Name else "environment",
		victimId = victim.UserId,
		victim = victim.Name,
		amount = math.floor(amount),
		weapon = weapon or "unknown",
		attackerTeam = if attacker then teamOf(attacker) else "none",
		victimTeam = teamOf(victim),
		incident = if incident then incident.ref else nil,
		downed = downed,
	} :: DamageEntry)
	if downed and attacker and attacker ~= victim then
		checkRdm(attacker, victim)
	end
end

function ModerationService.logMoney(player: Player, delta: number, reason: string, balance: number?)
	push("money", {
		t = os.time(),
		userId = player.UserId,
		name = player.Name,
		delta = delta,
		reason = reason,
		balance = balance or DataService.cash(player),
	} :: MoneyEntry)
	checkMoney(player, delta, reason)
end

function ModerationService.logInteraction(player: Player, text: string, other: Player?)
	push("interaction", {
		t = os.time(),
		userId = player.UserId,
		name = player.Name,
		text = string.sub(text, 1, 120),
		otherId = if other then other.UserId else nil,
		other = if other then other.Name else nil,
	} :: InteractionEntry)
end

-- kind: "damage" | "money" | "interaction" | "flag" | "report". Newest last. userId filters to one
-- player (either side for damage and reports).
function ModerationService.recent(kind: string, userId: number?, count: number): { any }
	local buffer = buffers[kind]
	local out: { any } = {}
	if not buffer then
		return out
	end
	for i = #buffer, 1, -1 do
		if #out >= count then
			break
		end
		local e = buffer[i]
		local match = userId == nil
			or e.userId == userId
			or e.attackerId == userId
			or e.victimId == userId
			or e.reporterId == userId
			or e.targetId == userId
		if match then
			table.insert(out, 1, e)
		end
	end
	return out
end

-- One-line text for admin toasts
function ModerationService.describe(kind: string, e: any): string
	if kind == "damage" then
		local ref = if e.incident then ` [{e.incident}]` else ""
		local down = if e.downed then " DOWNED" else ""
		return `{hhmm(e.t)} {e.attacker}({e.attackerTeam}) -> {e.victim}({e.victimTeam}) {e.amount} {e.weapon}{down}{ref}`
	elseif kind == "money" then
		local sign = if e.delta >= 0 then "+" else ""
		return `{hhmm(e.t)} {e.name} {sign}{e.delta} {e.reason} (bal {e.balance})`
	elseif kind == "flag" then
		return `{hhmm(e.t)} {e.name} {e.kind}: {e.text}`
	elseif kind == "report" then
		local text = if e.text ~= "" then `: {e.text}` else ""
		return `{hhmm(e.t)} {e.reporter} -> {e.target} ({e.category}){text}`
	end
	return `{hhmm(e.t)} {e.name} {e.text}`
end

-- Reports -----------------------------------------------------------------------------------

local lastReport: { [number]: number } = {}
local lastReportOn: { [string]: number } = {}

local function filterText(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

local function flushReports()
	if not reportStore or #pendingReports == 0 or RunService:IsStudio() then
		pendingReports = {}
		return
	end
	local batch = pendingReports
	pendingReports = {}
	local ok, err = pcall(function()
		(reportStore :: DataStore):UpdateAsync("reports", function(old: any)
			local list = if typeof(old) == "table" then old else {}
			for _, e in batch do
				table.insert(list, e)
			end
			while #list > REPORTS_KEEP do
				table.remove(list, 1)
			end
			return list
		end)
	end)
	if not ok then
		warn(`[ModerationService] couldn't save reports: {err}`)
		for i, e in batch do
			table.insert(pendingReports, i, e)
		end
	end
end

local function evidenceFor(a: number, b: number): { string }
	local out: { string } = {}
	local buffer = buffers.damage
	for i = #buffer, 1, -1 do
		if #out >= 10 then
			break
		end
		local e: DamageEntry = buffer[i]
		if e.attackerId == a or e.victimId == a or e.attackerId == b or e.victimId == b then
			table.insert(out, 1, ModerationService.describe("damage", e))
		end
	end
	return out
end

local function onReport(player: Player, kind: unknown, targetUserId: unknown, category: unknown, text: unknown)
	if not RateLimit.allow(player, "Report", 3, 10) then
		return
	end
	if kind ~= "report" or typeof(targetUserId) ~= "number" or typeof(category) ~= "string" or typeof(text) ~= "string" then
		return
	end
	if #text > 1000 or targetUserId ~= targetUserId or targetUserId % 1 ~= 0 then
		return
	end
	if not table.find(CATEGORIES, category) then
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target or target == player then
		notify:FireClient(player, "That player isn't in the server.")
		return
	end

	local now = os.clock()
	local wait = (lastReport[player.UserId] or -math.huge) + REPORT_COOLDOWN - now
	if wait > 0 then
		notify:FireClient(player, `You can send another report in {math.ceil(wait)}s.`)
		return
	end
	local pairKey = `{player.UserId}:{target.UserId}`
	if (lastReportOn[pairKey] or -math.huge) + REPORT_TARGET_COOLDOWN > now then
		notify:FireClient(player, "You already reported that player recently.")
		return
	end
	lastReport[player.UserId] = now
	lastReportOn[pairKey] = now

	local clean = string.gsub(text, "%c", " ")
	clean = string.match(clean, "^%s*(.-)%s*$") or ""
	if utf8.len(clean) == nil then
		clean = ""
	elseif (utf8.len(clean) :: number) > TEXT_MAX then
		clean = string.sub(clean, 1, (utf8.offset(clean, TEXT_MAX + 1) :: number) - 1)
	end
	if clean ~= "" then
		clean = filterText(clean, player) or "[text removed by filter]"
	end

	local entry: ReportEntry = {
		t = os.time(),
		reporterId = player.UserId,
		reporter = player.Name,
		targetId = targetUserId,
		target = target.Name,
		category = category,
		text = clean,
		evidence = evidenceFor(player.UserId, targetUserId),
	}
	push("report", entry)
	table.insert(pendingReports, entry)
	print(`[Report] {player.Name} -> {target.Name} ({category})`)
	notifyAdmins(`Report: {player.Name} -> {target.Name} ({category})`)
	notify:FireClient(player, "Report sent. Thanks.")
end

function ModerationService.start()
	local ok, store = pcall(function()
		return DataStoreService:GetDataStore("Reports_v1")
	end)
	if ok then
		reportStore = store
	end
	task.spawn(function()
		while true do
			task.wait(30)
			flushReports()
		end
	end)
	game:BindToClose(flushReports)

	DataService.onMoney(function(player, delta, reason, balance)
		ModerationService.logMoney(player, delta, reason, balance)
	end)

	reportRemote.OnServerEvent:Connect(onReport)

	Players.PlayerRemoving:Connect(function(player)
		downs[player.UserId] = nil
		gains[player.UserId] = nil
		lastReport[player.UserId] = nil
	end)
end

return ModerationService
