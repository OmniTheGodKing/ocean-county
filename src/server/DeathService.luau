--!strict
-- Who died and why, and the one respawn path. Leaf module: requires no gameplay service.
-- WeaponService approves its own kills (bleed-out) before dealing them; any other death
-- (reset, void, forced Health 0) is cause "other".
--
--   DeathService.approve(player)        -- call right before a server-approved kill
--   DeathService.onDeath(fn(player, cause, position))
--   DeathService.respawn(player)        -- every LoadCharacter goes through here
--   Main wires DeathService.setWantedCheck(CrimeService.isWanted); others read DeathService.isWanted.
--
-- A wanted player who dies without approval respawns at the nearest valid spawn to where they died
-- (not home, not a chosen spawn). Wanted keeps running; nothing is added to it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Shared.Util)

export type Cause = "combat" | "other"

local APPROVAL_SECONDS = 2
local DEATH_MEMORY = 60 -- an old death doesn't steer a later spawn
local NO_LIFE_SECONDS = 15 -- on a team with no living character this long: respawn
local FLOOR_MARGIN = 50 -- above FallenPartsDestroyHeight by this much counts as on the map

local DeathService = {}

local approvedAt: { [Player]: number } = {}
local lastDeath: { [Player]: { position: Vector3, cause: Cause, at: number } } = {}
local lastSafePos: { [Player]: Vector3 } = {}
local noLifeSince: { [Player]: number } = {}
local deathCallbacks: { (Player, Cause, Vector3?) -> () } = {}
local pendingSpawn: { [Player]: CFrame } = {} -- server only: where the next character is moved (Player properties replicate)
local respawning: { [Player]: boolean } = {}
local spawnList: { [SpawnLocation]: boolean } = {} -- cached; kept current by workspace signals

local wantedCheck: (Player) -> boolean = function(_player)
	return false
end

function DeathService.setWantedCheck(fn: (Player) -> boolean)
	wantedCheck = fn
end

function DeathService.isWanted(player: Player): boolean
	return wantedCheck(player)
end

function DeathService.approve(player: Player)
	approvedAt[player] = os.clock()
end

function DeathService.isApproved(player: Player): boolean
	local t = approvedAt[player]
	return t ~= nil and os.clock() - t <= APPROVAL_SECONDS
end

function DeathService.onDeath(fn: (Player, Cause, Vector3?) -> ())
	table.insert(deathCallbacks, fn)
end

function DeathService.isBelowMap(position: Vector3): boolean
	return position.Y < workspace.FallenPartsDestroyHeight + FLOOR_MARGIN
end

-- Last place this player stood on the map (nil if unknown)
function DeathService.lastSafe(player: Player): Vector3?
	return lastSafePos[player]
end

local function livingBody(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return humanoid, root
	end
	return nil, nil
end

local function nearestSpawn(player: Player, position: Vector3): SpawnLocation?
	local best: SpawnLocation? = nil
	local bestDistance = math.huge
	for d in spawnList do
		if d.Parent and d.Enabled and (d.Neutral or d.TeamColor == player.TeamColor) then
			local distance = (d.Position - position).Magnitude
			if distance < bestDistance then
				bestDistance = distance
				best = d
			end
		end
	end
	return best
end

-- The only place that loads a character. A wanted player's hazard/reset death moves the new character to the nearest spawn.
function DeathService.respawn(player: Player)
	if player.Parent ~= Players or respawning[player] then
		return
	end
	respawning[player] = true
	local info = lastDeath[player]
	pendingSpawn[player] = nil
	if info and info.cause == "other" and os.clock() - info.at <= DEATH_MEMORY and wantedCheck(player) then
		local spawn = nearestSpawn(player, info.position)
		if spawn then
			pendingSpawn[player] = spawn.CFrame * CFrame.new(0, spawn.Size.Y / 2 + 3, 0)
		end
	end
	lastDeath[player] = nil
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	respawning[player] = nil
	pendingSpawn[player] = nil
	if not ok then
		warn(`[DeathService] respawn failed for {player.Name}: {err}`)
	end
end

local function onDied(player: Player)
	local cause: Cause = if DeathService.isApproved(player) then "combat" else "other"
	approvedAt[player] = nil
	local root = Util.rootOf(player)
	local position = if root and not DeathService.isBelowMap(root.Position) then root.Position else lastSafePos[player]
	if position then
		lastDeath[player] = { position = position, cause = cause, at = os.clock() }
	end
	for _, fn in deathCallbacks do
		task.spawn(fn, player, cause, position)
	end
end

function DeathService.start()
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") then
			spawnList[d] = true
		end
	end
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("SpawnLocation") then
			spawnList[d] = true
		end
	end)
	workspace.DescendantRemoving:Connect(function(d)
		if d:IsA("SpawnLocation") then
			spawnList[d] = nil
		end
	end)
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			lastDeath[player] = nil
			local at = pendingSpawn[player]
			pendingSpawn[player] = nil
			if at then
				pcall(function()
					character:PivotTo(at)
				end)
			end
			noLifeSince[player] = nil
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid.Died:Once(function()
					onDied(player)
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		approvedAt[player] = nil
		lastDeath[player] = nil
		lastSafePos[player] = nil
		pendingSpawn[player] = nil
		respawning[player] = nil
		noLifeSince[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local t = os.clock()
			for _, player in Players:GetPlayers() do
				local humanoid, root = livingBody(player)
				if humanoid and root then
					noLifeSince[player] = nil
					local grounded = humanoid.FloorMaterial ~= Enum.Material.Air or humanoid.SeatPart ~= nil
					if grounded and not DeathService.isBelowMap(root.Position) then
						lastSafePos[player] = root.Position
					end
				elseif player.Team ~= nil and not player.Neutral then
					-- On a team but not alive and not at the job menu: bring them back
					local since = noLifeSince[player] or t
					noLifeSince[player] = since
					if t - since >= NO_LIFE_SECONDS then
						noLifeSince[player] = nil
						task.spawn(DeathService.respawn, player)
					end
				else
					noLifeSince[player] = nil
				end
			end
		end
	end)
end

return DeathService
