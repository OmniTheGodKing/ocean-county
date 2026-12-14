--!strict
-- Taser, baton and surrender (system 5).
--
-- Taser: 2 shots then a 12s reload, 18 studs, server raycast, 5s constraint ragdoll that always recovers
--   (timer, plus a watchdog). 3s immunity after recovering so nobody gets chain tased. Works with both
--   Motor6D rigs and the newer AnimationConstraint rigs.
-- Baton: 6 studs, 1.5s stun (can't move), 2s cooldown, no damage.
-- Surrender: anyone, hands up (the pose is drawn client side in LessLethal.client), slower walking,
--   tools put away, ends on toggle, respawn, drawing a tool, being cuffed or tased.
-- Using the taser or baton without grounds is allowed; it is only logged (player freedom).
-- Attributes set: Tased, Surrendered. Both are things anyone can see.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CuffService = require(script.Parent.CuffService)
local CustodyState = require(script.Parent.CustodyState)
local Grounds = require(script.Parent.Grounds)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local TASER_RANGE = 18
local TASER_SHOTS = 2
local TASER_RELOAD = 12
local TASER_DOWN = 5
local TASER_IMMUNITY = 3
local RAGDOLL_HARD_LIMIT = TASER_DOWN + 3 -- watchdog: nothing stays ragdolled longer than this
local BATON_RANGE = 6
local BATON_STUN = 1.5
local BATON_COOLDOWN = 2
local SURRENDER_SPEED = 6

local lessLethal = ReplicatedStorage.Remotes.LessLethal :: RemoteEvent
local surrenderRemote = ReplicatedStorage.Remotes.Surrender :: RemoteEvent
local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local LessLethalService = {}

type Session = {
	startedAt: number,
	undo: { () -> () },
	connections: { RBXScriptConnection },
}

local ragdolls: { [Player]: Session } = {}
local immuneUntil: { [Player]: number } = {}
local ammo: { [Player]: number } = {}
local reloadEndsAt: { [Player]: number } = {} -- os.clock
local lastBaton: { [Player]: number } = {}
local stunToken: { [Player]: number } = {}
local surrendering: { [Player]: { RBXScriptConnection } } = {}

local isLaw = Util.isLaw
local rootOf = Util.rootOf

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

-- Surrender ------------------------------------------------------------------

local function cancelSurrender(player: Player)
	local connections = surrendering[player]
	if not connections then
		return
	end
	surrendering[player] = nil
	for _, c in connections do
		c:Disconnect()
	end
	CuffService.clearModifier(player, "surrender")
	if player.Parent then
		player:SetAttribute("Surrendered", nil)
	end
end

-- Taser ragdoll -------------------------------------------------------------------

local function findBallSocket(character: Model, a0: Attachment, a1: Attachment): BallSocketConstraint?
	for _, d in character:GetDescendants() do
		if d:IsA("BallSocketConstraint") then
			if (d.Attachment0 == a0 and d.Attachment1 == a1) or (d.Attachment0 == a1 and d.Attachment1 == a0) then
				return d
			end
		end
	end
	return nil
end

-- Turns every limb joint (Motor6D or AnimationConstraint) into a ball socket. The root joint stays,
-- so the body falls as one piece. Everything done is recorded in `undo`.
local function applyRagdoll(character: Model, undo: { () -> () })
	for _, d in character:GetDescendants() do
		local isMotor = d:IsA("Motor6D")
		if not isMotor and not d:IsA("AnimationConstraint") then
			continue
		end
		local joint = d :: any
		local p0: BasePart? = joint.Part0
		local p1: BasePart? = joint.Part1
		if not p0 or not p1 or p0.Name == "HumanoidRootPart" or p1.Name == "HumanoidRootPart" then
			continue
		end
		local a0: Attachment? = nil
		local a1: Attachment? = nil
		if isMotor then
			-- Motor6Ds have no attachments: make ones at C0 and C1
			local m = joint :: Motor6D
			local n0 = Instance.new("Attachment")
			n0.Name = "TaseA0"
			n0.CFrame = m.C0
			n0.Parent = p0
			local n1 = Instance.new("Attachment")
			n1.Name = "TaseA1"
			n1.CFrame = m.C1
			n1.Parent = p1
			table.insert(undo, function()
				n0:Destroy()
				n1:Destroy()
			end)
			a0, a1 = n0, n1
		else
			a0, a1 = joint.Attachment0, joint.Attachment1
		end
		if a0 and a1 then
			local existing = findBallSocket(character, a0, a1)
			if existing then
				local prev = existing.Enabled
				existing.Enabled = true
				table.insert(undo, function()
					existing.Enabled = prev
				end)
			else
				local ball = Instance.new("BallSocketConstraint")
				ball.Name = "TaseSocket"
				ball.Attachment0 = a0
				ball.Attachment1 = a1
				ball.LimitsEnabled = true
				ball.UpperAngle = 70
				ball.TwistLimitsEnabled = true
				ball.TwistLowerAngle = -45
				ball.TwistUpperAngle = 45
				ball.Parent = p0
				table.insert(undo, function()
					ball:Destroy()
				end)
			end
			-- Neighbouring limbs shouldn't fight each other
			local noCollide = Instance.new("NoCollisionConstraint")
			noCollide.Name = "TaseNoCollide"
			noCollide.Part0 = p0
			noCollide.Part1 = p1
			noCollide.Parent = p0
			table.insert(undo, function()
				noCollide:Destroy()
			end)
			local prevEnabled: boolean = joint.Enabled
			joint.Enabled = false
			table.insert(undo, function()
				joint.Enabled = prevEnabled
			end)
		end
	end
	-- Limbs collide with the floor while they flop (they don't by default)
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") and child.Name ~= "HumanoidRootPart" then
			local prev = child.CanCollide
			child.CanCollide = true
			table.insert(undo, function()
				child.CanCollide = prev
			end)
		end
	end
end

local function endRagdoll(player: Player, stand: boolean)
	local session = ragdolls[player]
	if not session then
		return
	end
	ragdolls[player] = nil
	for _, c in session.connections do
		c:Disconnect()
	end
	-- Undo in reverse; one failure must not stop the rest
	for i = #session.undo, 1, -1 do
		pcall(session.undo[i])
	end
	if player.Parent then
		player:SetAttribute("Tased", nil)
	end
	if not stand then
		return
	end
	immuneUntil[player] = os.clock() + TASER_IMMUNITY
	local humanoid = humanoidOf(player)
	local root = rootOf(player)
	local character = player.Character
	if humanoid and root and character then
		-- Stand them up where they fell, facing the way their body points along the ground
		local look = root.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude < 0.25 then
			local up = root.CFrame.UpVector
			flat = Vector3.new(up.X, 0, up.Z)
		end
		local yaw = if flat.Magnitude > 0.05 then math.atan2(-flat.X, -flat.Z) else 0
		character:PivotTo(CFrame.new(root.Position + Vector3.new(0, 2.5, 0)) * CFrame.Angles(0, yaw, 0))
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") then
				d.AssemblyLinearVelocity = Vector3.zero
				d.AssemblyAngularVelocity = Vector3.zero
			end
		end
		humanoid.PlatformStand = player:GetAttribute("Downed") == true
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end

local function startRagdoll(target: Player, humanoid: Humanoid, character: Model)
	cancelSurrender(target)
	if humanoid.SeatPart then
		local seatWeld = humanoid.SeatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			seatWeld:Destroy()
		end
		humanoid.Sit = false
	end
	local session: Session = { startedAt = os.clock(), undo = {}, connections = {} }
	ragdolls[target] = session
	target:SetAttribute("Tased", true)
	local ok = pcall(applyRagdoll, character, session.undo)
	if not ok then
		warn("[LessLethal] ragdoll setup failed, it will still recover")
	end
	humanoid.PlatformStand = true
	humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	-- Dying or respawning: nothing to stand up, just forget the state
	table.insert(
		session.connections,
		humanoid.Died:Connect(function()
			endRagdoll(target, false)
		end)
	)
	table.insert(
		session.connections,
		target.CharacterRemoving:Connect(function()
			endRagdoll(target, false)
		end)
	)
	task.delay(TASER_DOWN, function()
		if ragdolls[target] == session then
			endRagdoll(target, true)
		end
	end)
	notify:FireClient(target, "You've been tased!")
end

-- Using the gear -------------------------------------------------------------------

local function equippedTool(player: Player, kind: string): Tool?
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool and tool:GetAttribute("LessLethal") == kind then
		return tool
	end
	return nil
end

local function actorReady(officer: Player): boolean
	return isLaw(officer)
		and humanoidOf(officer) ~= nil
		and rootOf(officer) ~= nil
		and officer:GetAttribute("Cuffed") ~= true
		and officer:GetAttribute("Downed") ~= true
		and not CustodyState.isJailed(officer)
		and ragdolls[officer] == nil
end

-- Targets nobody may hit with either tool
local function badTarget(target: Player): boolean
	return isLaw(target) or CustodyState.isJailed(target) or CuffService.isCuffed(target) or humanoidOf(target) == nil
end

local function sendAmmo(officer: Player)
	local ends = reloadEndsAt[officer]
	lessLethal:FireClient(officer, "taser", ammo[officer] or TASER_SHOTS, if ends then ends - os.clock() else nil)
end

local function refreshAmmo(officer: Player)
	local ends = reloadEndsAt[officer]
	if ends and os.clock() >= ends then
		reloadEndsAt[officer] = nil
		ammo[officer] = TASER_SHOTS
	end
	if ammo[officer] == nil then
		ammo[officer] = TASER_SHOTS
	end
end

local function logUse(officer: Player, what: string, target: Player)
	local grounded, reason = Grounds.forDetention(officer, target)
	local label = if grounded then "grounded" else "no grounds"
	ModerationService.logInteraction(officer, `{what} ({label}: {reason or "none"})`, target)
end

local function useTaser(officer: Player, target: Player)
	if not equippedTool(officer, "taser") or not actorReady(officer) or target == officer then
		return
	end
	refreshAmmo(officer)
	if (ammo[officer] or 0) <= 0 then
		sendAmmo(officer)
		notify:FireClient(officer, "Taser reloading.")
		return
	end
	if badTarget(target) then
		return
	end
	local a, b = rootOf(officer), rootOf(target)
	local officerCharacter, targetCharacter = officer.Character, target.Character
	if not a or not b or not officerCharacter or not targetCharacter then
		return
	end
	if (a.Position - b.Position).Magnitude > TASER_RANGE then
		notify:FireClient(officer, "Out of taser range.")
		return
	end
	local head = officerCharacter:FindFirstChild("Head")
	local origin = if head and head:IsA("BasePart") then head.Position else a.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { officerCharacter }
	local result = workspace:Raycast(origin, b.Position - origin, params)
	if result and not result.Instance:IsDescendantOf(targetCharacter) then
		notify:FireClient(officer, "No clear shot.")
		return
	end

	-- The shot is fired: spend it
	ammo[officer] = (ammo[officer] or TASER_SHOTS) - 1
	if ammo[officer] <= 0 then
		reloadEndsAt[officer] = os.clock() + TASER_RELOAD
	end
	sendAmmo(officer)

	local a0 = Instance.new("Attachment")
	a0.Parent = a
	local a1 = Instance.new("Attachment")
	a1.Parent = b
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 230, 60))
	beam.Width0 = 0.15
	beam.Width1 = 0.15
	beam.FaceCamera = true
	beam.Parent = a
	Debris:AddItem(beam, 0.4)
	Debris:AddItem(a0, 0.4)
	Debris:AddItem(a1, 0.4)

	local humanoid = humanoidOf(target)
	local immune = (immuneUntil[target] or 0) > os.clock()
	local hit = humanoid ~= nil and ragdolls[target] == nil and not immune
	logUse(officer, if hit then "Taser hit" else "Taser shot (no effect)", target)
	if hit and humanoid then
		startRagdoll(target, humanoid, targetCharacter)
	end
end

local function useBaton(officer: Player, target: Player)
	if not equippedTool(officer, "baton") or not actorReady(officer) or target == officer then
		return
	end
	if os.clock() - (lastBaton[officer] or 0) < BATON_COOLDOWN then
		return
	end
	if badTarget(target) then
		return
	end
	local a, b = rootOf(officer), rootOf(target)
	if not a or not b or (a.Position - b.Position).Magnitude > BATON_RANGE then
		notify:FireClient(officer, "Too far for the baton.")
		return
	end
	lastBaton[officer] = os.clock()
	logUse(officer, "Baton", target)
	if ragdolls[target] then
		return -- already down
	end
	cancelSurrender(target)
	local token = (stunToken[target] or 0) + 1
	stunToken[target] = token
	CuffService.setModifier(target, "stun", 0, true)
	task.delay(BATON_STUN, function()
		if stunToken[target] == token then
			CuffService.clearModifier(target, "stun")
		end
	end)
end

local function onLessLethal(player: Player, action: unknown, target: unknown)
	if not RateLimit.allow(player, "LessLethal", 4) then
		return
	end
	if typeof(action) ~= "string" or typeof(target) ~= "Instance" or not target:IsA("Player") then
		return
	end
	if action == "taser" then
		useTaser(player, target)
	elseif action == "baton" then
		useBaton(player, target)
	end
end

-- Surrender entry --------------------------------------------------------------------

local function setSurrender(player: Player, on: boolean)
	if not on then
		cancelSurrender(player)
		return
	end
	local humanoid = humanoidOf(player)
	local character = player.Character
	if
		surrendering[player]
		or not humanoid
		or not character
		or player:GetAttribute("Cuffed") == true
		or player:GetAttribute("Downed") == true
		or CustodyState.isJailed(player)
		or ragdolls[player]
	then
		return
	end
	humanoid:UnequipTools()
	local connections: { RBXScriptConnection } = {}
	surrendering[player] = connections
	-- Drawing something is going on the attack: hands come down
	table.insert(
		connections,
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				cancelSurrender(player)
			end
		end)
	)
	table.insert(
		connections,
		humanoid.Died:Connect(function()
			cancelSurrender(player)
		end)
	)
	table.insert(
		connections,
		player.CharacterRemoving:Connect(function()
			cancelSurrender(player)
		end)
	)
	CuffService.setModifier(player, "surrender", SURRENDER_SPEED, false)
	player:SetAttribute("Surrendered", true)
end

local function onSurrender(player: Player, desired: unknown)
	if not RateLimit.allow(player, "Surrender", 3) then
		return
	end
	local on = if typeof(desired) == "boolean" then desired else surrendering[player] == nil
	setSurrender(player, on)
end

-- Loadouts --------------------------------------------------------------------------

local function makeTool(name: string, kind: string, tip: string): Tool
	local tool = Instance.new("Tool")
	tool.Name = name
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.ToolTip = tip
	tool:SetAttribute("LessLethal", kind)
	return tool
end

function LessLethalService.start()
	local loadouts = ServerStorage:FindFirstChild("Loadouts")
	if not loadouts then
		loadouts = Instance.new("Folder")
		loadouts.Name = "Loadouts"
		loadouts.Parent = ServerStorage
	end
	for _, config in TeamConfig.list do
		if not config.isLaw then
			continue
		end
		local kit = loadouts:FindFirstChild(config.id)
		if not kit then
			kit = Instance.new("Folder")
			kit.Name = config.id
			kit.Parent = loadouts
		end
		-- CrimeService still adds its old click-to-tase tool: swap it for this one
		local old = kit:FindFirstChild("Taser")
		if old and old:GetAttribute("LessLethal") == nil then
			old:Destroy()
		end
		if not kit:FindFirstChild("Taser") then
			makeTool("Taser", "taser", "Click to fire (18 studs, 2 shots, 12s reload)").Parent = kit
		end
		if not kit:FindFirstChild("Baton") then
			makeTool("Baton", "baton", "Click to stun someone close (6 studs)").Parent = kit
		end
	end

	CuffService.subdued = LessLethalService.isSubdued
	CuffService.clearSubdue = function(player: Player)
		endRagdoll(player, true)
		cancelSurrender(player)
	end

	lessLethal.OnServerEvent:Connect(onLessLethal)
	surrenderRemote.OnServerEvent:Connect(onSurrender)

	local function onPlayerAdded(player: Player)
		player.CharacterRemoving:Connect(function()
			endRagdoll(player, false)
			cancelSurrender(player)
			stunToken[player] = (stunToken[player] or 0) + 1
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		endRagdoll(player, false)
		cancelSurrender(player)
		immuneUntil[player] = nil
		ammo[player] = nil
		reloadEndsAt[player] = nil
		lastBaton[player] = nil
		stunToken[player] = nil
	end)

	-- Watchdog: no ragdoll outlives its time, whatever went wrong with its timer
	task.spawn(function()
		while true do
			task.wait(1)
			for player, session in ragdolls do
				if player.Parent ~= Players or os.clock() - session.startedAt > RAGDOLL_HARD_LIMIT then
					endRagdoll(player, player.Parent == Players)
				end
			end
		end
	end)
end

-- Tased or hands up: the cuff timer is shorter for these people
function LessLethalService.isSubdued(player: Player): boolean
	return ragdolls[player] ~= nil or surrendering[player] ~= nil
end

return LessLethalService
