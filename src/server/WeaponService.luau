--!strict
-- Guns (stats from Shared/StoreItems), the downed state, and EMS revives.
-- All gun damage goes through here: instead of dying you go down, and EMS has 60 seconds to revive you.
-- The server owns fire rate, ammo and reload. Guns are bought through StoreService; WeaponService.makeTool builds them.
-- Riot shields block shots from the front here (shieldBlocks).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CustodyState = require(script.Parent.CustodyState)
local CuffService = require(script.Parent.CuffService)
local CrimeService = require(script.Parent.CrimeService)
local DataService = require(script.Parent.DataService)
local DeathService = require(script.Parent.DeathService)
local DispatchService = require(script.Parent.DispatchService)
local EvidenceService = require(script.Parent.EvidenceService)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local ModerationService = require(script.Parent.ModerationService)
local Crime = require(ReplicatedStorage.Shared.Crime)
local RateLimit = require(script.Parent.RateLimit)
local StoreItems = require(ReplicatedStorage.Shared.StoreItems)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local BLEED_OUT = 90 -- blueprint 10.7
local HEADSHOT = 1.5
local FIRE_SLACK = 0.92 -- network jitter: a shot may land this fraction early
local SHIELD_HALF_ANGLE = 65 -- degrees either side of straight ahead that a riot shield covers
local SHOT_FLASH = 0.05

local remotes = ReplicatedStorage.Remotes
local weaponFire = remotes.WeaponFire :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local WeaponService = {}
local lastShot: { [Player]: number } = {}
local downToken: { [Player]: number } = {} -- one per downing, so an old bleed-out timer can't kill a later downing
local reloadToken: { [Tool]: number } = InstanceMap() :: any

local isLaw = Util.isLaw

local isMedic = Util.isMedic

-- A gun tool for a StoreItems firearm. The pistol keeps its old name "Pistol" so older checks still match.
function WeaponService.makeTool(itemId: string): Tool?
	local item = StoreItems.byId[itemId]
	local stats = item and item.stats
	if not item or not stats then
		return nil
	end
	local model = StoreItems.build(itemId)
	local tool = Instance.new("Tool")
	tool.Name = if itemId == "pistol" then "Pistol" else item.name
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool.ToolTip = "Click to shoot, R to reload"
	tool:SetAttribute("WeaponTool", true)
	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute("Mag", stats.magazine)
	tool:SetAttribute("Ammo", stats.magazine)
	tool:SetAttribute("Reloading", false)
	for _, child in model:GetChildren() do
		child.Parent = tool
	end
	model:Destroy()
	tool.Unequipped:Connect(function()
		reloadToken[tool] = (reloadToken[tool] or 0) + 1 -- cancels a reload in progress
		if tool:GetAttribute("Reloading") then
			tool:SetAttribute("Reloading", false)
		end
	end)
	return tool
end

-- Old tools without an ItemId behave like the pistol
local function itemOf(tool: Tool): StoreItems.Item?
	local id = tool:GetAttribute("ItemId")
	return StoreItems.byId[if typeof(id) == "string" then id else "pistol"]
end

-- Stands a downed player back up (revive, or booking into a cell). Ends the "person down" call when asked.
local function standUp(victim: Player, callResolution: string?)
	downToken[victim] = (downToken[victim] or 0) + 1 -- any pending bleed-out is void
	local character = victim.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	victim:SetAttribute("Downed", nil)
	if humanoid and humanoid.Health > 0 then
		humanoid.Health = 50
		if not CuffService.isEscorted(victim) then
			humanoid.PlatformStand = false
		end
	end
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local prompt = root and root:FindFirstChild("RevivePrompt")
	if prompt then
		prompt:Destroy()
	end
	if callResolution then
		local call = IncidentService.findBySubject(victim, "person_down")
		if call then
			IncidentService.resolve(call.id, callResolution, true)
		end
	end
end

local function revive(victim: Player)
	standUp(victim, nil)
end

-- JailService (via Main): a booked suspect who was down is stood up and the call closed
function WeaponService.clearDowned(victim: Player)
	if victim:GetAttribute("Downed") then
		standUp(victim, "Patient booked")
	end
end

local function down(victim: Player, humanoid: Humanoid)
	if victim:GetAttribute("Downed") then
		return
	end
	victim:SetAttribute("Downed", true)
	humanoid.Health = 1
	humanoid:UnequipTools()
	humanoid.PlatformStand = true
	notify:FireClient(victim, `You're down. EMS has {BLEED_OUT} seconds to reach you.`, 5)

	local root = victim.Character and victim.Character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		DispatchService.open({
			audience = "medical",
			category = "person_down",
			priority = 1,
			text = "Person down",
			position = root.Position,
			subject = victim,
			origin = "report",
		})
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RevivePrompt"
		prompt.ActionText = "Revive"
		prompt.ObjectText = victim.DisplayName
		prompt.HoldDuration = 4
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("MedicOnly", true)
		prompt.Parent = root
		prompt.Triggered:Connect(function(medic)
			if not isMedic(medic) or medic == victim then
				notify:FireClient(medic, "Only EMS and fire can revive.")
				return
			end
			revive(victim)
			ProgressionService.recordStat(medic, nil, "treatments") -- service stat only
			local call = IncidentService.findBySubject(victim, "person_down")
			if call then
				IncidentService.assign(medic, call.id)
				IncidentService.setStatus(medic, "onscene")
				IncidentService.resolve(call.id, `Revived by {medic.DisplayName}`)
			end
			notify:FireClient(medic, `Revived {victim.DisplayName}.`)
			notify:FireClient(victim, `{medic.DisplayName} got you back up.`)
		end)
	end

	local character = victim.Character
	local token = (downToken[victim] or 0) + 1
	downToken[victim] = token
	task.delay(BLEED_OUT, function()
		if downToken[victim] == token and victim:GetAttribute("Downed") and victim.Character == character and humanoid.Parent then
			victim:SetAttribute("Downed", nil)
			DeathService.approve(victim) -- the one server-approved kill
			humanoid.Health = 0 -- the death callback below closes the "person down" call
		end
	end)
end

function WeaponService.damage(victim: Player, amount: number, attacker: Player?)
	local character = victim.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or victim:GetAttribute("Downed") or CustodyState.isJailed(victim) then
		return
	end
	if humanoid.Health - amount <= 1 then
		down(victim, humanoid)
	else
		humanoid.Health -= amount
	end
	local tool = if attacker and attacker.Character then attacker.Character:FindFirstChildOfClass("Tool") else nil
	ModerationService.logDamage(attacker, victim, amount, if tool then tool.Name else nil, victim:GetAttribute("Downed") == true)
	-- Shooting people makes civilians wanted
	if attacker and not isLaw(attacker) then
		CrimeService.makeWanted(attacker, "Assault with a deadly weapon", Crime.ASSAULT_LEVEL)
		-- Someone shot down: a police call and scene evidence. No subject on the incident, so the victim
		-- can never read as a suspect; the shooter is only recorded server-side as evidence (casings).
		local attackerRoot = Util.rootOf(attacker)
		if victim:GetAttribute("Downed") and attackerRoot then
			local incident = DispatchService.open({
				audience = "police",
				category = "assault",
				priority = 1,
				text = "Shots fired, person down",
				position = attackerRoot.Position,
				caller = "Witness",
				origin = "report",
			})
			EvidenceService.onAssault(attacker, incident, attackerRoot.Position)
		end
	end
end

local function tracer(from: Vector3, to: Vector3)
	local length = (to - from).Magnitude
	if length < 0.5 then
		return
	end
	local beam = Instance.new("Part")
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Material = Enum.Material.Neon
	beam.Color = Color3.fromRGB(255, 220, 120)
	beam.Size = Vector3.new(0.06, 0.06, length)
	beam.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2)
	beam.Parent = workspace
	Debris:AddItem(beam, 0.06)
end

-- Blinks the flash part built into the gun model (everyone sees it: it replicates)
local function muzzleFlash(tool: Tool)
	local flash = tool:FindFirstChild("Flash")
	if flash and flash:IsA("BasePart") then
		flash.Transparency = 0.2
		local light = flash:FindFirstChildOfClass("PointLight")
		if light then
			light.Enabled = true
		end
		task.delay(SHOT_FLASH, function()
			flash.Transparency = 1
			if light then
				light.Enabled = false
			end
		end)
	end
end

-- Can this player pull the trigger at all? Cuffed, down, jailed, hands up or tased: no.
local function canShoot(player: Player): boolean
	return not (
		player:GetAttribute("Cuffed")
		or player:GetAttribute("Downed")
		or player:GetAttribute("Surrendered")
		or player:GetAttribute("Tased")
		or CustodyState.isJailed(player)
	)
end

-- A held riot shield stops a shot coming from its front arc. travel = the direction the bullet moves.
local function shieldBlocks(victim: Player, travel: Vector3): boolean
	local character = victim.Character
	local root = Util.rootOf(victim)
	if not character or not root then
		return false
	end
	local held = character:FindFirstChildOfClass("Tool")
	if not held or held:GetAttribute("ItemId") ~= "riot_shield" then
		return false
	end
	local flat = Vector3.new(-travel.X, 0, -travel.Z) -- toward the shooter
	local facing = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if flat.Magnitude < 0.01 or facing.Magnitude < 0.01 then
		return false
	end
	return flat.Unit:Dot(facing.Unit) >= math.cos(math.rad(SHIELD_HALF_ANGLE))
end

local function pelletDirection(direction: Vector3, spread: number): Vector3
	if spread <= 0 then
		return direction
	end
	local angle = math.rad(spread) * math.sqrt(math.random())
	local roll = math.random() * math.pi * 2
	return (CFrame.lookAt(Vector3.zero, direction) * CFrame.Angles(0, 0, roll) * CFrame.Angles(angle, 0, 0)).LookVector
end

local function startReload(shooter: Player, tool: Tool, item: StoreItems.Item)
	local stats = item.stats
	if not stats or tool:GetAttribute("Reloading") or tool:GetAttribute("Ammo") == stats.magazine then
		return
	end
	local token = (reloadToken[tool] or 0) + 1
	reloadToken[tool] = token
	tool:SetAttribute("Reloading", true)
	tool:SetAttribute("ReloadStart", workspace:GetServerTimeNow())
	tool:SetAttribute("ReloadEnd", workspace:GetServerTimeNow() + stats.reload)
	task.delay(stats.reload, function()
		-- Still the same reload, same owner, still in their hand
		if reloadToken[tool] ~= token or tool.Parent ~= shooter.Character then
			return
		end
		tool:SetAttribute("Ammo", stats.magazine)
		tool:SetAttribute("Reloading", false)
	end)
end

-- The client sends an aim direction to shoot, or the string "reload"
local function onFire(shooter: Player, direction: unknown)
	if not RateLimit.allow(shooter, "WeaponFire", 8) then
		return
	end
	local character = shooter.Character
	local head = character and character:FindFirstChild("Head")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local tool = character and character:FindFirstChildOfClass("Tool")
	if not head or not head:IsA("BasePart") or not humanoid or humanoid.Health <= 0 or not tool or not tool:GetAttribute("WeaponTool") then
		return
	end
	local item = itemOf(tool)
	local stats = item and item.stats
	if not item or not stats or not canShoot(shooter) then
		return
	end
	if direction == "reload" then
		startReload(shooter, tool, item)
		return
	end
	if typeof(direction) ~= "Vector3" or direction.Magnitude < 0.5 or direction.Magnitude ~= direction.Magnitude then
		return
	end
	local ammo = tool:GetAttribute("Ammo")
	if tool:GetAttribute("Reloading") or typeof(ammo) ~= "number" or ammo <= 0 then
		return
	end
	local t = os.clock()
	if (lastShot[shooter] or 0) > t - stats.fireDelay * FIRE_SLACK then
		return
	end
	lastShot[shooter] = t
	tool:SetAttribute("Ammo", ammo - 1)
	muzzleFlash(tool)

	local muzzle = tool:FindFirstChild("Muzzle")
	local origin = head.Position
	local from = if muzzle and muzzle:IsA("BasePart") and (muzzle.Position - origin).Magnitude < 8 then muzzle.Position else origin
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Instance }

	local aim = direction.Unit
	local damageBy: { [Player]: number } = {}
	for _ = 1, stats.pellets do
		local dir = pelletDirection(aim, stats.spread)
		local result = workspace:Raycast(origin, dir * stats.range, params)
		tracer(from, if result then result.Position else origin + dir * stats.range)
		if result then
			local model = result.Instance:FindFirstAncestorOfClass("Model")
			local victim = model and Players:GetPlayerFromCharacter(model)
			if victim and victim ~= shooter and not shieldBlocks(victim, dir) then
				local amount = if result.Instance.Name == "Head" then stats.damage * HEADSHOT else stats.damage
				damageBy[victim] = (damageBy[victim] or 0) + amount
			end
		end
	end
	for victim, amount in damageBy do
		WeaponService.damage(victim, amount, shooter)
	end
end

-- Officers get their bought long guns back every spawn. Civilians never keep guns past death or arrest.
function WeaponService.giveOwnedGuns(player: Player)
	local profile = DataService.get(player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not profile or not backpack or not isLaw(player) or CustodyState.isJailed(player) then
		return
	end
	for _, item in StoreItems.list do
		if item.kind == "gun" and item.buy == "once" and profile.gear[item.id] == true then
			local held = false
			local containers: { Instance } = { backpack }
			if player.Character then
				table.insert(containers, player.Character)
			end
			for _, container in containers do
				for _, child in container:GetChildren() do
					held = held or child:GetAttribute("ItemId") == item.id
				end
			end
			local tool = if held then nil else WeaponService.makeTool(item.id)
			if tool then
				tool.Parent = backpack
			end
		end
	end
end

function WeaponService.start()
	weaponFire.OnServerEvent:Connect(onFire)

	-- Dying or resetting while down ends the "person down" call
	DeathService.onDeath(function(player)
		downToken[player] = (downToken[player] or 0) + 1
		local call = IncidentService.findBySubject(player, "person_down")
		if call then
			IncidentService.resolve(call.id, "Patient died", true)
		end
	end)

	-- Police are issued the pistol with every loadout (TeamService hands kits out on spawn)
	local loadouts = ServerStorage:WaitForChild("Loadouts")
	for _, config in TeamConfig.list do
		if config.isLaw then
			local kit = loadouts:FindFirstChild(config.id)
			if kit and not kit:FindFirstChild("Pistol") then
				local pistol = WeaponService.makeTool("pistol")
				if pistol then
					pistol.Parent = kit
				end
			end
		end
	end

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function()
			player:SetAttribute("Downed", nil)
			-- The kit lands in the backpack on the same event; wait a beat so we don't race it
			task.delay(0.5, function()
				if player.Parent == Players then
					WeaponService.giveOwnedGuns(player)
				end
			end)
		end)
	end
	DataService.onLoaded(function(player)
		WeaponService.giveOwnedGuns(player)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		lastShot[p] = nil
		downToken[p] = nil
	end)
end

return WeaponService
