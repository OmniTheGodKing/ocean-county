--!strict
-- Pistols (police loadout, or buy at Carolina Arms), the downed state, and EMS revives.
-- All gun damage goes through here: instead of dying you go down, and EMS has 60 seconds to revive you.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CustodyState = require(script.Parent.CustodyState)
local CuffService = require(script.Parent.CuffService)
local CrimeService = require(script.Parent.CrimeService)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EvidenceService = require(script.Parent.EvidenceService)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local ModerationService = require(script.Parent.ModerationService)
local Crime = require(ReplicatedStorage.Shared.Crime)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local DAMAGE = 22
local RANGE = 250
local FIRE_DELAY = 0.3
local BLEED_OUT = 90 -- blueprint 10.7
local GUN_PRICE = 1200

local remotes = ReplicatedStorage.Remotes
local weaponFire = remotes.WeaponFire :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local WeaponService = {}
local lastShot: { [Player]: number } = {}

local teamIdOf = Util.teamIdOf

local isLaw = Util.isLaw

local isMedic = Util.isMedic

local function makePistol(): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Pistol"
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.ToolTip = "Click to shoot"
	tool:SetAttribute("WeaponTool", true)
	return tool
end

local function revive(victim: Player)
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
	task.delay(BLEED_OUT, function()
		if victim:GetAttribute("Downed") and victim.Character == character and humanoid.Parent then
			victim:SetAttribute("Downed", nil)
			humanoid.Health = 0
			local call = IncidentService.findBySubject(victim, "person_down")
			if call then
				IncidentService.resolve(call.id, "Patient died", true)
			end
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
	local beam = Instance.new("Part")
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.Material = Enum.Material.Neon
	beam.Color = Color3.fromRGB(255, 220, 120)
	beam.Size = Vector3.new(0.08, 0.08, length)
	beam.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2)
	beam.Parent = workspace
	Debris:AddItem(beam, 0.06)
end

local function onFire(shooter: Player, direction: unknown)
	if not RateLimit.allow(shooter, "WeaponFire", 5) then
		return
	end
	if typeof(direction) ~= "Vector3" or direction.Magnitude < 0.5 then
		return
	end
	local character = shooter.Character
	local head = character and character:FindFirstChild("Head")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local tool = character and character:FindFirstChildOfClass("Tool")
	if not head or not head:IsA("BasePart") or not humanoid or humanoid.Health <= 0 or not tool or not tool:GetAttribute("WeaponTool") then
		return
	end
	if shooter:GetAttribute("Downed") or shooter:GetAttribute("Cuffed") then
		return
	end
	local t = os.clock()
	if (lastShot[shooter] or 0) > t - FIRE_DELAY then
		return
	end
	lastShot[shooter] = t

	local origin = head.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Instance }
	local result = workspace:Raycast(origin, direction.Unit * RANGE, params)
	local hitPoint = if result then result.Position else origin + direction.Unit * RANGE
	tracer(origin, hitPoint)
	if not result then
		return
	end
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	local victim = model and Players:GetPlayerFromCharacter(model)
	if victim and victim ~= shooter then
		local amount = if result.Instance.Name == "Head" then DAMAGE * 1.5 else DAMAGE
		WeaponService.damage(victim, amount, shooter)
	end
end

function WeaponService.start()
	weaponFire.OnServerEvent:Connect(onFire)

	local loadouts = ServerStorage:WaitForChild("Loadouts")
	for _, config in TeamConfig.list do
		if config.isLaw then
			local kit = loadouts:FindFirstChild(config.id)
			if kit and not kit:FindFirstChild("Pistol") then
				makePistol().Parent = kit
			end
		end
	end

	for _, counter in CollectionService:GetTagged("GunStore") do
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = `Buy pistol (${GUN_PRICE})`
		prompt.ObjectText = "Carolina Arms"
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.Parent = counter
		prompt.Triggered:Connect(function(player)
			if teamIdOf(player) ~= "Civilian" then
				return
			end
			local backpack = player:FindFirstChildOfClass("Backpack")
			if not backpack or backpack:FindFirstChild("Pistol") or (player.Character and player.Character:FindFirstChild("Pistol")) then
				notify:FireClient(player, "You already have one.")
				return
			end
			if DataService.takeCash(player, GUN_PRICE, "purchase") then
				makePistol().Parent = backpack
				notify:FireClient(player, "Bought a pistol. You lose it if you die or get arrested.")
			else
				notify:FireClient(player, `You need ${GUN_PRICE}.`)
			end
		end)
	end

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function()
			player:SetAttribute("Downed", nil)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		lastShot[p] = nil
	end)
end

return WeaponService
