--!strict
-- Creates the teams, handles picking a side, spawning, loadouts and respawns.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Teams = game:GetService("Teams")

local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local RateLimit = require(script.Parent.RateLimit)

local RESPAWN_DELAY = 5 -- seconds after death
local SWITCH_COOLDOWN = 10 -- seconds between team changes

local TeamService = {}

local teamObjects: { [string]: Team } = {}
local lastSwitch: { [Player]: number } = {}

local function createTeams()
	for _, config in TeamConfig.list do
		if not config.enabled then
			continue
		end
		local team = Instance.new("Team")
		team.Name = config.name
		team.TeamColor = config.color
		team.AutoAssignable = false
		team:SetAttribute("TeamId", config.id)
		team.Parent = Teams
		teamObjects[config.id] = team
	end
end

-- Builders place SpawnLocations with the team's TeamColor in the map.
-- Until they exist, drop a placeholder pad so the team can still spawn.
local function ensureSpawns()
	local folder = workspace:FindFirstChild("Spawns")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Spawns"
		folder.Parent = workspace
	end

	local hasSpawn: { [string]: boolean } = {}
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("SpawnLocation") and not descendant.Neutral then
			hasSpawn[descendant.TeamColor.Name] = true
		end
	end

	for _, config in TeamConfig.list do
		if config.enabled and not hasSpawn[config.color.Name] then
			local pad = Instance.new("SpawnLocation")
			pad.Name = config.id .. "Spawn"
			pad.Anchored = true
			pad.Size = Vector3.new(12, 1, 12)
			pad.Position = config.fallbackSpawn
			pad.BrickColor = config.color
			pad.TeamColor = config.color
			pad.Neutral = false
			pad.AllowTeamChangeOnTouch = false
			pad.Duration = 0
			pad.Parent = folder
			warn(`[TeamService] No spawn in the map for {config.id}, using a placeholder pad`)
		end
	end
end

local function teamIdOf(player: Player): string?
	local team = player.Team
	if team then
		return team:GetAttribute("TeamId") :: string?
	end
	return nil
end

local function giveLoadout(player: Player)
	local teamId = teamIdOf(player)
	if not teamId or player:GetAttribute("JailUntil") then
		return
	end
	local loadouts = ServerStorage:FindFirstChild("Loadouts")
	local kit = loadouts and loadouts:FindFirstChild(teamId)
	if not kit then
		return
	end
	local backpack = player:WaitForChild("Backpack")
	for _, item in kit:GetChildren() do
		if item:IsA("Tool") then
			item:Clone().Parent = backpack
		end
	end
end

local function onCharacterAdded(player: Player, character: Model)
	giveLoadout(player)

	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		task.wait(RESPAWN_DELAY)
		-- Only respawn if they haven't already respawned or left
		if player.Parent == Players and player.Character == character then
			player:LoadCharacter()
		end
	end)
end

local function onChooseTeam(player: Player, teamId: unknown): (boolean, string?)
	if not RateLimit.allow(player, "ChooseTeam", 3) then
		return false, "Slow down."
	end
	if typeof(teamId) ~= "string" then
		return false, "Invalid team."
	end
	local config = TeamConfig.byId[teamId]
	if not config or not config.enabled then
		return false, "That team isn't open yet."
	end
	if config.whitelisted and not RunService:IsStudio() and player.UserId ~= game.CreatorId
		and not table.find(TeamConfig.WHITELIST, player.UserId) then
		return false, "That team is whitelisted."
	end
	if player:GetAttribute("Cuffed") or player:GetAttribute("Downed") then
		return false, "You can't switch teams right now."
	end
	if player:GetAttribute("JailUntil") then
		if config.isLaw then
			return false, "You have jail time to serve first."
		end
		if player.Character then
			return false, "You can't switch teams in jail."
		end
	end
	if teamIdOf(player) == teamId and player.Character then
		return false, "You're already on that team."
	end

	local now = os.clock()
	local last = lastSwitch[player]
	if last and player.Team and now - last < SWITCH_COOLDOWN then
		return false, `Wait {math.ceil(SWITCH_COOLDOWN - (now - last))}s before switching.`
	end

	lastSwitch[player] = now
	player.Team = teamObjects[teamId]
	player.Neutral = false
	player:LoadCharacter()
	return true, nil
end

function TeamService.start()
	createTeams()
	ensureSpawns()

	-- Players start with no character and pick a side from the menu
	Players.CharacterAutoLoads = false

	local remote = ReplicatedStorage.Remotes.ChooseTeam :: RemoteFunction
	remote.OnServerInvoke = onChooseTeam

	local function onPlayerAdded(player: Player)
		player.Neutral = true
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		lastSwitch[player] = nil
	end)
end

return TeamService
