--!strict
-- Clothing Locker (system 6). The Locker remote: list, buy, equip, remove. The client never sends prices,
-- ownership or requirements, only an action and an outfit id. What each outfit looks like lives in
-- Shared/Outfits (it also builds the gear, the same code the menu preview uses).
--
-- Rules:
--   Nothing is worn on job select. Equip is the only way on. Once equipped it comes back after a respawn on
--   the same job, and comes off (the avatar's own clothes return) on remove, or when the team or civilian job changes.
--   Equip and buy need a team or job match, requirements met (SWAT, SERT, ERT go through ProgressionService.requirements)
--   and, for paid outfits, a one-time purchase with DataService.takeCash. Saved: profile.outfits (owned), profile.outfit
--   (last worn, keyed by team id, or job id for work clothes). A saved "last worn" only pre-selects the list, it never auto-wears.
--   Range: near a part tagged "Locker" (optional attribute Teams = "GPD,OCSO"). A team with no tagged locker at all can use
--   its own spawn instead. Civilians can also use the job board or their spawn.
--   ProximityPrompts are made on those parts, the menu opens from the prompt on the client (LockerController).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local CustodyState = require(script.Parent.CustodyState)
local JobList = require(ReplicatedStorage.Shared.JobList)
local Outfits = require(ReplicatedStorage.Shared.Outfits)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local RANGE = 22 -- studs from the nearest edge of a locker, board or spawn pad
local SPAWN_RANGE = 40 -- spawn pads are big and the prompt sits in the middle
local PROMPT_TAG = "LockerPrompt"
local APPEARANCE_WAIT = 5 -- seconds to wait for the avatar's own clothes before dressing over them

local WardrobeService = {}

local active: { [Player]: string } = {} -- outfit id each player has asked to wear

-- Where players can reach a locker ---------------------------------------------------------

local function teamsOf(part: Instance): { [string]: boolean }?
	local value = part:GetAttribute("Teams")
	if typeof(value) ~= "string" or value == "" then
		return nil
	end
	local set: { [string]: boolean } = {}
	for id in string.gmatch(value, "[^,%s]+") do
		set[id] = true
	end
	return set
end

local function lockersFor(teamId: string): { BasePart }
	local found: { BasePart } = {}
	for _, item in CollectionService:GetTagged("Locker") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			local teams = teamsOf(item)
			if teams == nil or teams[teamId] then
				table.insert(found, item)
			end
		end
	end
	return found
end

local function spawnsFor(teamId: string): { BasePart }
	local config = TeamConfig.byId[teamId]
	local found: { BasePart } = {}
	if not config then
		return found
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") and not d.Neutral and d.TeamColor == config.color then
			table.insert(found, d)
		end
	end
	return found
end

local function boards(): { BasePart }
	local found: { BasePart } = {}
	for _, item in CollectionService:GetTagged("JobBoard") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			table.insert(found, item)
		end
	end
	return found
end

-- Every part a player on this team could open the locker at
local function sourcesFor(teamId: string): { { part: BasePart, range: number } }
	local out: { { part: BasePart, range: number } } = {}
	local lockers = lockersFor(teamId)
	for _, part in lockers do
		table.insert(out, { part = part, range = RANGE })
	end
	if teamId == "Civilian" then
		for _, part in boards() do
			table.insert(out, { part = part, range = RANGE })
		end
	end
	if #lockers == 0 or teamId == "Civilian" then
		for _, part in spawnsFor(teamId) do
			table.insert(out, { part = part, range = SPAWN_RANGE })
		end
	end
	return out
end

-- Distance from a point to the nearest point of a part's box
local function distanceTo(position: Vector3, part: BasePart): number
	local local_ = part.CFrame:PointToObjectSpace(position)
	local half = part.Size / 2
	local clamped = Vector3.new(math.clamp(local_.X, -half.X, half.X), math.clamp(local_.Y, -half.Y, half.Y), math.clamp(local_.Z, -half.Z, half.Z))
	return (local_ - clamped).Magnitude
end

local function nearLocker(player: Player, teamId: string): boolean
	local root = Util.rootOf(player)
	if not root then
		return false
	end
	for _, source in sourcesFor(teamId) do
		if distanceTo(root.Position, source.part) <= source.range then
			return true
		end
	end
	return false
end

-- Prompts ------------------------------------------------------------------------------------

local function ensurePrompt(part: BasePart, teams: string, stacked: boolean)
	local existing = part:FindFirstChild("LockerPrompt")
	if existing then
		existing:SetAttribute("LockerTeams", teams)
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LockerPrompt"
	prompt.ActionText = "Open locker"
	prompt.ObjectText = "Clothing Locker"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	if stacked then
		prompt.UIOffset = Vector2.new(0, 70) -- sits under the job board's own prompt
	end
	prompt:SetAttribute("LockerTeams", teams)
	prompt.Parent = part
	CollectionService:AddTag(prompt, PROMPT_TAG)
end

-- Tagged lockers get a prompt for the teams they list. Teams with no locker at all get one on their spawn pads.
local function refreshPrompts()
	for _, item in CollectionService:GetTagged("Locker") do
		if item:IsA("BasePart") then
			local teams = teamsOf(item)
			local ids: { string } = {}
			if teams then
				for id in teams do
					table.insert(ids, id)
				end
			else
				for _, config in TeamConfig.list do
					table.insert(ids, config.id)
				end
			end
			ensurePrompt(item, table.concat(ids, ","), false)
		end
	end
	local onBoard: { [BasePart]: boolean } = {}
	for _, config in TeamConfig.list do
		if not config.enabled then
			continue
		end
		if config.id == "Civilian" then
			for _, part in boards() do
				onBoard[part] = true
				ensurePrompt(part, "Civilian", true)
			end
		end
		if #lockersFor(config.id) == 0 or config.id == "Civilian" then
			for _, pad in spawnsFor(config.id) do
				if not onBoard[pad] then
					ensurePrompt(pad, config.id, false)
				end
			end
		end
	end
end

-- Wearing ------------------------------------------------------------------------------------

local function currentEntry(player: Player): JobList.Entry?
	return JobList.entryOf(player)
end

local function slotMatches(player: Player, outfit: Outfits.Outfit): boolean
	local entry = currentEntry(player)
	return entry ~= nil and Outfits.slotOf(outfit) == entry.id
end

local function takeOff(player: Player)
	local character = player.Character
	if character then
		Outfits.clear(character)
	end
end

local function putOn(player: Player, outfit: Outfits.Outfit): boolean
	local character = player.Character
	if not character then
		return false
	end
	return Outfits.apply(character, outfit)
end

-- Same job after a death: the chosen outfit comes back once the avatar's own clothes have loaded
local function onCharacterAdded(player: Player, character: Model)
	local id = active[player]
	if not id then
		return
	end
	local done = false
	local function go()
		if done or player.Character ~= character or not character.Parent then
			return
		end
		done = true
		local outfit = Outfits.byId[id]
		if not outfit or active[player] ~= id or not slotMatches(player, outfit) or CustodyState.isJailed(player) then
			return
		end
		Outfits.apply(character, outfit)
	end
	player.CharacterAppearanceLoaded:Once(function(loaded)
		if loaded == character then
			go()
		end
	end)
	task.delay(APPEARANCE_WAIT, go)
end

-- A different team or civilian job takes the outfit off. Never wears the next one by itself.
local function checkStillValid(player: Player)
	local id = active[player]
	if not id then
		return
	end
	local outfit = Outfits.byId[id]
	if not outfit or not slotMatches(player, outfit) then
		active[player] = nil
		takeOff(player)
	end
end

-- Remote -------------------------------------------------------------------------------------

type Reply = { ok: boolean, message: string?, state: any? }

local function fail(message: string): Reply
	return { ok = false, message = message }
end

-- What the menu needs about this player and nobody else
local function stateFor(player: Player, entry: JobList.Entry): any
	local profile = DataService.get(player)
	local ids: { string } = {}
	local owned: { [string]: boolean } = {}
	local locks: { [string]: any } = {}
	for _, outfit in Outfits.forEntry(entry.id) do
		table.insert(ids, outfit.id)
		if profile and profile.outfits[outfit.id] then
			owned[outfit.id] = true
		end
		local unit = Outfits.unitOf(outfit)
		if unit then
			local met, requirements = ProgressionService.requirements(player, unit.requires)
			locks[outfit.id] = { met = met, list = requirements }
		end
	end
	local equipped = active[player]
	local last = if profile then profile.outfit[entry.id] else nil
	return {
		entry = entry.id,
		entryName = entry.name,
		ids = ids,
		owned = owned,
		locks = locks,
		equipped = equipped,
		last = last,
		cash = DataService.cash(player),
	}
end

local function handle(player: Player, action: unknown, arg: unknown): Reply
	if not RateLimit.allow(player, "Locker", 4, 2) then
		return fail("Slow down.")
	end
	if typeof(action) ~= "string" then
		return fail("That didn't work.")
	end
	local entry = currentEntry(player)
	local teamId = Util.teamIdOf(player)
	if not entry or not teamId then
		return fail("Pick a job first.")
	end
	if not nearLocker(player, teamId) then
		return fail("Walk up to a locker to change clothes.")
	end

	if action == "list" then
		return { ok = true, state = stateFor(player, entry) }
	end

	if action == "remove" then
		active[player] = nil
		takeOff(player)
		local profile = DataService.get(player)
		if profile then
			profile.outfit[entry.id] = nil
		end
		return { ok = true, message = "Back in your own clothes.", state = stateFor(player, entry) }
	end

	if action ~= "buy" and action ~= "equip" then
		return fail("That didn't work.")
	end
	if typeof(arg) ~= "string" then
		return fail("That didn't work.")
	end
	local outfit = Outfits.byId[arg]
	if not outfit or Outfits.slotOf(outfit) ~= entry.id then
		return fail("That isn't in your locker.")
	end
	local profile = DataService.get(player)
	if not profile then
		return fail("Your save is still loading.")
	end
	local unit = Outfits.unitOf(outfit)
	if unit then
		local met = ProgressionService.requirements(player, unit.requires)
		if not met then
			return fail("Requirements not met.")
		end
	end

	if action == "buy" then
		if outfit.price <= 0 or profile.outfits[outfit.id] then
			return fail("You already have that.")
		end
		if not DataService.takeCash(player, outfit.price, `Clothing Locker: {outfit.name}`) then
			return fail("Not enough cash.")
		end
		profile.outfits[outfit.id] = true
		return { ok = true, message = `Bought {outfit.name}.`, state = stateFor(player, entry) }
	end

	-- equip
	if outfit.price > 0 and not profile.outfits[outfit.id] then
		return fail("Buy it first.")
	end
	if player:GetAttribute("Cuffed") or player:GetAttribute("Downed") or CustodyState.isJailed(player) then
		return fail("You can't change clothes right now.")
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return fail("You can't change clothes right now.")
	end
	if not putOn(player, outfit) then
		return fail("Your character can't wear that.")
	end
	active[player] = outfit.id
	profile.outfit[entry.id] = outfit.id
	return { ok = true, message = `Wearing {outfit.name}.`, state = stateFor(player, entry) }
end

function WardrobeService.start()
	local remote = ReplicatedStorage.Remotes.Locker :: RemoteFunction
	remote.OnServerInvoke = function(player: Player, action: unknown, arg: unknown): any
		local ok, result = pcall(handle, player, action, arg)
		if ok then
			return result
		end
		warn(`[WardrobeService] {result}`)
		return fail("That didn't work.")
	end

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			checkStillValid(player)
		end)
		player:GetAttributeChangedSignal("Job"):Connect(function()
			checkStillValid(player)
		end)
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		active[player] = nil
	end)

	-- TeamService makes the fallback spawn pads after us, so look again once things have settled
	CollectionService:GetInstanceAddedSignal("Locker"):Connect(refreshPrompts)
	task.defer(refreshPrompts)
	task.delay(2, refreshPrompts)
	task.delay(10, refreshPrompts)
end

return WardrobeService
