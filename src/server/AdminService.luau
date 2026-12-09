--!strict
-- Chat commands for admins. Type them in chat, e.g. "/bring kendrick" or "/money kendrick 5000"
-- (":" works too, but the new chat box can eat a leading ":" as an emoji shortcut).
-- Admins: the game's owner, anyone in ADMINS, and everyone while testing in Studio.
--
--   :kick name [reason]       :ban name [reason]      :unban userId
--   :tp name (go to them)     :bring name             :team name teamId
--   :jail name seconds        :release name           :money name amount
--   :unwant name              :fire (start a fire)     :announce message
--   :rank name Rank Name      :xp name amount          :cert name academy

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Teams = game:GetService("Teams")

local DataService = require(script.Parent.DataService)
local FireService = require(script.Parent.FireService)
local JailService = require(script.Parent.JailService)
local ProgressionService = require(script.Parent.ProgressionService)

local ADMINS: { number } = {
	-- Add Roblox user ids here, e.g. 12345678,
}

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local AdminService = {}
local banStore: DataStore? = nil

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

local function rootOf(player: Player): BasePart?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function run(admin: Player, message: string)
	local args = string.split(message, " ")
	local command = string.lower(string.sub(table.remove(args, 1) or "", 2))
	local target = find(args[1])
	local rest = table.concat(args, " ", 2)

	local function need(): Player?
		if not target then
			notify:FireClient(admin, `No player matches "{args[1] or ""}".`)
		end
		return target
	end

	if command == "kick" and need() then
		(target :: Player):Kick(if rest ~= "" then rest else "Kicked by an admin.")
	elseif command == "ban" and need() then
		local t = target :: Player
		if banStore then
			pcall(function()
				(banStore :: DataStore):SetAsync(tostring(t.UserId), if rest ~= "" then rest else "Banned")
			end)
		end
		t:Kick("Banned: " .. (if rest ~= "" then rest else "no reason given"))
	elseif command == "unban" then
		local id = tonumber(args[1])
		if id and banStore then
			pcall(function()
				(banStore :: DataStore):RemoveAsync(tostring(id))
			end)
			notify:FireClient(admin, `Unbanned {id}.`)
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
		for _, team in Teams:GetTeams() do
			if string.lower(tostring(team:GetAttribute("TeamId"))) == string.lower(args[2] or "") then
				(target :: Player).Team = team;
				(target :: Player):LoadCharacter()
				return
			end
		end
		notify:FireClient(admin, "Unknown or closed team.")
	elseif command == "jail" and need() then
		local seconds = math.clamp(tonumber(args[2]) or 120, 10, 3600)
		JailService.sentence(target :: Player, seconds, "Admin jail")
		notify:FireClient(admin, `Jailed {(target :: Player).DisplayName} for {seconds}s.`)
	elseif command == "release" and need() then
		JailService.free(target :: Player)
	elseif command == "money" and need() then
		local amount = tonumber(args[2]) or 0
		DataService.addCash(target :: Player, amount)
		notify:FireClient(admin, `Gave {(target :: Player).DisplayName} ${amount}.`)
	elseif command == "unwant" and need() then
		(target :: Player):SetAttribute("WantedUntil", nil);
		(target :: Player):SetAttribute("WantedReason", nil)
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
	elseif command == "xp" and need() then
		local amount = math.clamp(tonumber(args[2]) or 0, 0, 100000)
		ProgressionService.award(target :: Player, amount, `given by {admin.DisplayName}`)
		notify:FireClient(admin, `Gave {(target :: Player).DisplayName} {amount} XP.`)
	elseif command == "cert" and need() then
		-- :cert name academy
		local t = target :: Player
		local teamId = t.Team and t.Team:GetAttribute("TeamId")
		if typeof(teamId) == "string" and args[2] then
			ProgressionService.grantCert(t, teamId, string.lower(args[2]))
			notify:FireClient(admin, `Gave {t.DisplayName} the {string.lower(args[2])} cert for {teamId}.`)
		end
	elseif command == "fire" then
		local ok = FireService.startFire(nil)
		notify:FireClient(admin, if ok then "Fire started." else "No free fire spots.")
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
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore("Bans_v1")
	end)
	if ok then
		banStore = result
	end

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
		run(player, text)
	end)
	Players.PlayerRemoving:Connect(function(player)
		last[player] = nil
	end)
end

return AdminService
