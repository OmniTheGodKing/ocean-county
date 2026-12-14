--!strict
-- Creates the teams, handles the Jobs menu (agencies, units, civilian jobs), spawning, loadouts and respawns.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Teams = game:GetService("Teams")

local JobList = require(ReplicatedStorage.Shared.JobList)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local CallsignService = require(script.Parent.CallsignService)
local CustodyState = require(script.Parent.CustodyState)
local JobService = require(script.Parent.JobService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)

local RESPAWN_DELAY = 5 -- seconds after death
local SWITCH_COOLDOWN = 10 -- seconds between team changes

local TeamService = {}

local teamObjects: { [string]: Team } = {} -- by team id or unit id
local lastSwitch: { [Player]: number } = {}

local function makeTeam(id: string, name: string, color: BrickColor, teamId: string, unitId: string?)
	local team = Instance.new("Team")
	team.Name = name
	team.TeamColor = color
	team.AutoAssignable = false
	team:SetAttribute("TeamId", teamId)
	team:SetAttribute("UnitId", unitId)
	team.Parent = Teams
	teamObjects[id] = team
end

local function createTeams()
	for _, config in TeamConfig.list do
		if config.enabled then
			makeTeam(config.id, config.name, config.color, config.id, nil)
		end
	end
	for _, unit in TeamConfig.units do
		if TeamConfig.byId[unit.agency].enabled then
			makeTeam(unit.id, unit.name, unit.color, unit.agency, unit.id)
		end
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

	-- Units spawn where their agency does. Roblox matches spawns by team color, so give each one an
	-- invisible copy of the agency's spawns.
	for _, unit in TeamConfig.units do
		local agencyColor = TeamConfig.byId[unit.agency].color
		local agencySpawns: { SpawnLocation } = {}
		for _, descendant in workspace:GetDescendants() do
			if descendant:IsA("SpawnLocation") and not descendant.Neutral and descendant.TeamColor == agencyColor then
				table.insert(agencySpawns, descendant)
			end
		end
		for _, original in agencySpawns do
			local pad = Instance.new("SpawnLocation")
			pad.Name = unit.id .. "Spawn"
			pad.Anchored = true
			pad.Transparency = 1
			pad.CanCollide = false
			pad.CanQuery = false
			pad.CanTouch = false
			pad.Size = original.Size
			pad.CFrame = original.CFrame
			pad.TeamColor = unit.color
			pad.Neutral = false
			pad.AllowTeamChangeOnTouch = false
			pad.Duration = original.Duration
			pad.Parent = folder
		end
	end
end

local teamIdOf = Util.teamIdOf

local function giveLoadout(player: Player)
	local teamId = teamIdOf(player)
	if not teamId or CustodyState.isJailed(player) then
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

-- Puts a player on an entry from JobList, no questions asked (callers do the checks). callsign nil = pick one.
-- Everything up to LoadCharacter runs without yielding, so slots and callsigns can't be double-booked.
function TeamService.assign(player: Player, entry: JobList.Entry, callsign: string?)
	lastSwitch[player] = os.clock()
	player.Team = teamObjects[entry.unitId or entry.teamId]
	player.Neutral = false
	if entry.emergency then
		CallsignService.claim(player, callsign or CallsignService.suggest(player))
	else
		CallsignService.release(player)
	end
	if entry.jobId then
		JobService.take(player, entry.jobId)
	else
		JobService.quit(player)
	end
	player:LoadCharacter()
end

local function onChooseTeam(player: Player, entryId: unknown, callsign: unknown): (boolean, string?)
	if not RateLimit.allow(player, "ChooseTeam", 3) then
		return false, "Slow down."
	end
	local entry = if typeof(entryId) == "string" then JobList.byId[entryId] else nil
	if not entry then
		return false, "That job isn't open."
	end
	if player:GetAttribute("Cuffed") or player:GetAttribute("Downed") then
		return false, "You can't switch jobs right now."
	end
	if CustodyState.isJailed(player) then
		if entry.teamId ~= "Civilian" or entry.jobId then
			return false, "You have jail time to serve first."
		end
		if player.Character then
			return false, "You can't switch jobs in jail."
		end
	end

	local current = JobList.entryOf(player)
	local staying = current == entry and player.Character ~= nil
	if staying and not entry.emergency then
		return false, "That's already your job."
	end
	if entry.emergency then
		if not CallsignService.isValid(callsign) then
			return false, "Your callsign needs to be 4 digits."
		end
		if not CallsignService.isFree(player, callsign :: string) then
			return false, `Callsign {callsign} is taken. Try another.`
		end
	end
	if staying then
		-- Same job, new number: no respawn
		if CallsignService.of(player) == callsign then
			return false, "That's already your job."
		end
		CallsignService.claim(player, callsign :: string)
		return true, nil
	end

	if not ProgressionService.requirements(player, entry.requires) then
		return false, "Requirements not met."
	end
	if current ~= entry and JobList.isFull(entry) then
		return false, `{entry.name} is full right now.`
	end

	-- Civilian to civilian job: same person, no respawn
	if entry.teamId == "Civilian" and current and current.teamId == "Civilian" and player.Character then
		if entry.jobId then
			return JobService.take(player, entry.jobId)
		end
		JobService.quit(player)
		return true, nil
	end

	local last = lastSwitch[player]
	local elapsed = if last then os.clock() - last else math.huge
	if player.Team and elapsed < SWITCH_COOLDOWN then
		return false, `Wait {math.ceil(SWITCH_COOLDOWN - elapsed)}s before switching.`
	end
	TeamService.assign(player, entry, if entry.emergency then callsign :: string else nil)
	return true, nil
end

-- What the Jobs menu can't work out for itself: a free callsign, and which of the player's OWN
-- requirements are met. Never counts, never anything about other players.
local function onJobMenu(player: Player): any
	if not RateLimit.allow(player, "JobMenu", 3) then
		return nil
	end
	local locks: { [string]: any } = {}
	for _, entry in JobList.list do
		if entry.requires then
			local met, list = ProgressionService.requirements(player, entry.requires)
			locks[entry.id] = { met = met, list = list }
		end
	end
	return { callsign = CallsignService.suggest(player), locks = locks }
end

function TeamService.start()
	createTeams()
	ensureSpawns()

	-- Players start with no character and pick a job from the menu
	Players.CharacterAutoLoads = false

	local remote = ReplicatedStorage.Remotes.ChooseTeam :: RemoteFunction
	remote.OnServerInvoke = onChooseTeam
	local menuRemote = ReplicatedStorage.Remotes.JobMenu :: RemoteFunction
	menuRemote.OnServerInvoke = onJobMenu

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
