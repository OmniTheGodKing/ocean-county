--!strict
-- 911 calls, the dispatch board for police / fire / EMS, the officer panic button, and MDT lookups.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local DataService = require(script.Parent.DataService)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)

local CALL_LIFETIME = 300
local MAX_CALLS = 12
local CALLER_COOLDOWN = 30

local remotes = ReplicatedStorage.Remotes
local call911 = remotes.Call911 :: RemoteEvent
local dispatchAction = remotes.DispatchAction :: RemoteEvent
local dispatchUpdate = remotes.DispatchUpdate :: RemoteEvent
local mdtLookup = remotes.MDTLookup :: RemoteFunction
local notify = remotes.Notify :: RemoteEvent

export type Kind = "police" | "fire" | "medical"
type Call = {
	id: number,
	kind: Kind,
	text: string,
	position: Vector3,
	caller: string,
	created: number,
	responders: { string },
	priority: boolean,
}

local DispatchService = {}

local calls: { Call } = {}
local nextId = 1
local lastCall: { [Player]: number } = {}

-- Which team hears which calls
local function receives(teamId: string?, kind: Kind): boolean
	if not teamId then
		return false
	end
	local config = TeamConfig.byId[teamId]
	if kind == "police" then
		return config ~= nil and config.isLaw
	elseif kind == "fire" then
		return teamId == "OCFD"
	else
		return teamId == "OCEMS" or teamId == "OCFD"
	end
end

local function teamIdOf(player: Player): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

local function broadcast()
	local t = workspace:GetServerTimeNow()
	for i = #calls, 1, -1 do
		if t - calls[i].created > CALL_LIFETIME then
			table.remove(calls, i)
		end
	end
	for _, player in Players:GetPlayers() do
		local teamId = teamIdOf(player)
		local visible = {}
		for _, c in calls do
			if receives(teamId, c.kind) then
				table.insert(visible, {
					id = c.id,
					kind = c.kind,
					text = c.text,
					position = c.position,
					caller = c.caller,
					created = c.created,
					responders = c.responders,
					priority = c.priority,
				})
			end
		end
		dispatchUpdate:FireClient(player, visible)
	end
end

function DispatchService.createCall(kind: Kind, text: string, position: Vector3, caller: string?, priority: boolean?)
	local c: Call = {
		id = nextId,
		kind = kind,
		text = text,
		position = position,
		caller = caller or "Automatic",
		created = workspace:GetServerTimeNow(),
		responders = {},
		priority = priority == true,
	}
	nextId += 1
	table.insert(calls, 1, c)
	while #calls > MAX_CALLS do
		table.remove(calls)
	end
	for _, player in Players:GetPlayers() do
		if receives(teamIdOf(player), kind) then
			notify:FireClient(player, `{if priority then "PRIORITY: " else ""}{text}`, 5)
		end
	end
	broadcast()
	return c.id
end

local function findCall(id: unknown): Call?
	for _, c in calls do
		if c.id == id then
			return c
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
	DispatchService.createCall(kind :: Kind, clean, root.Position, player.DisplayName)
	notify:FireClient(player, "911: Help is on the way.")
end

local function onDispatchAction(player: Player, action: unknown, id: unknown)
	if not RateLimit.allow(player, "DispatchAction", 5) then
		return
	end
	local teamId = teamIdOf(player)
	if action == "panic" then
		local config = teamId and TeamConfig.byId[teamId]
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if config and config.isLaw and root and root:IsA("BasePart") then
			local t = workspace:GetServerTimeNow()
			if (lastCall[player] or 0) > t - 15 then
				return
			end
			lastCall[player] = t
			DispatchService.createCall("police", `Officer needs assistance: {player.DisplayName}`, root.Position, player.DisplayName, true)
		end
		return
	end
	local c = findCall(id)
	if not c or not receives(teamId, c.kind) then
		return
	end
	local name = player.DisplayName
	local index = table.find(c.responders, name)
	if action == "respond" and not index then
		-- Only respond to one call at a time
		for _, other in calls do
			local i = table.find(other.responders, name)
			if i then
				table.remove(other.responders, i)
			end
		end
		table.insert(c.responders, name)
	elseif action == "unrespond" and index then
		table.remove(c.responders, index)
	elseif action == "clear" then
		-- Only someone working the call can close it (stops people wiping the board)
		if not index then
			notify:FireClient(player, "Respond to the call before clearing it.")
			return
		end
		local i = table.find(calls, c)
		if i then
			table.remove(calls, i)
		end
	end
	broadcast()
end

-- MDT -------------------------------------------------------------------------------

local function fmtTime(t: number): string
	return os.date("!%m/%d %H:%M", t) :: string
end

local function lookupPlayer(target: Player): { string }
	local lines = { `NAME: {target.DisplayName} (@{target.Name})` }
	local team = target.Team
	table.insert(lines, `STATUS: {if team then team.Name else "Unknown"}`)
	local wanted = target:GetAttribute("WantedUntil")
	if typeof(wanted) == "number" and wanted > workspace:GetServerTimeNow() then
		table.insert(lines, `*** WANTED: {target:GetAttribute("WantedReason") or "Unknown"} ***`)
	end
	if target:GetAttribute("JailUntil") then
		table.insert(lines, "IN CUSTODY")
	end
	local profile = DataService.get(target)
	if profile then
		table.insert(lines, `ARRESTS: {profile.arrests}`)
		for _, e in profile.record do
			table.insert(lines, `  {fmtTime(e.t)}  {e.text} ({e.amount}s)`)
		end
		table.insert(lines, `CITATIONS: {#profile.citations}`)
		for _, e in profile.citations do
			table.insert(lines, `  {fmtTime(e.t)}  {e.text} (${e.amount})`)
		end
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
	-- Plate?
	for _, model in game:GetService("CollectionService"):GetTagged("OCVehicle") do
		if model:GetAttribute("Plate") == query then
			local lines = {
				`PLATE: {query}`,
				`VEHICLE: {model.Name}`,
				`REGISTERED TO: {model:GetAttribute("OwnerName")}`,
			}
			local owner = Players:GetPlayerByUserId(model:GetAttribute("Owner") :: number)
			if owner then
				table.insert(lines, "")
				for _, line in lookupPlayer(owner) do
					table.insert(lines, line)
				end
			end
			return lines
		end
	end
	-- Name (partial match on username or display name)
	for _, target in Players:GetPlayers() do
		if string.find(string.upper(target.Name), query, 1, true) or string.find(string.upper(target.DisplayName), query, 1, true) then
			return lookupPlayer(target)
		end
	end
	return { `No record found for "{query}".` }
end

function DispatchService.start()
	call911.OnServerEvent:Connect(on911)
	dispatchAction.OnServerEvent:Connect(onDispatchAction)
	mdtLookup.OnServerInvoke = onLookup
	-- New players and team changes get the current board; expire old calls
	Players.PlayerAdded:Connect(function(player)
		player:GetPropertyChangedSignal("Team"):Connect(broadcast)
	end)
	for _, player in Players:GetPlayers() do
		player:GetPropertyChangedSignal("Team"):Connect(broadcast)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastCall[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(30)
			broadcast()
		end
	end)
end

return DispatchService
