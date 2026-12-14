--!strict
-- Handcuffs for police teams: cuff, uncuff, and escort (walk a cuffed player in front of you).

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CustodyState = require(script.Parent.CustodyState)
local Grounds = require(script.Parent.Grounds)
local ModerationService = require(script.Parent.ModerationService)
local Authorization = require(script.Parent.Authorization)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local VehicleService = require(script.Parent.VehicleService)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local TOOL_NAME = "Handcuffs"
local CUFF_RANGE = 10 -- studs between officer and suspect
local CUFFED_WALKSPEED = 8
local ACTION_COOLDOWN = 0.4 -- seconds between actions per officer
local ESCORT_OFFSET = CFrame.new(0, 0, -3) -- suspect sits 3 studs in front of the officer
local ESCORT_GROUP = "Escorted"

type SavedPart = { part: BasePart, massless: boolean, group: string }

type CuffState = {
	officer: Player, -- who cuffed them
	walkSpeed: number,
	jumpPower: number,
	jumpHeight: number,
	connections: { RBXScriptConnection },
	tag: BillboardGui?,
	escortWeld: WeldConstraint?,
	escortedBy: Player?,
	savedParts: { SavedPart }?,
	grounded: boolean, -- server-side only: had real grounds when cuffed (gates the MDT grant and booking)
	cuffedAt: number,
	warnedUngrounded: boolean,
}

local UNCUFF_GRANT_SECONDS = 300
local UNGROUNDED_WARN_SECONDS = 180 -- held this long without grounds: tell the officer once (no auto-release)
local WARN_CHECK_SECONDS = 5

local CuffService = {}

-- Set by JailService: called when a cuffed player leaves the game
CuffService.onLeftWhileCuffed = nil :: ((Player) -> ())?

local states: { [Player]: CuffState } = {}
local lastAction: { [Player]: number } = {}

local remotes = ReplicatedStorage.Remotes
local cuffAction = remotes.CuffAction :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent
local escortUpdate = remotes.EscortUpdate :: RemoteEvent -- fired to the escorting officer only

local isLaw = Util.isLaw

-- Returns the living character's humanoid and root part, or nil.
local function getBody(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
end

local function makeTag(character: Model): BillboardGui?
	local head = character:FindFirstChild("Head")
	if not head then
		return nil
	end
	local tag = Instance.new("BillboardGui")
	tag.Name = "CuffedTag"
	tag.Size = UDim2.fromOffset(90, 24)
	tag.StudsOffset = Vector3.new(0, 2.5, 0)
	tag.MaxDistance = 60
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	label.BackgroundTransparency = 0.2
	label.Text = "CUFFED"
	label.TextColor3 = Color3.fromRGB(255, 200, 80)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.Parent = tag
	tag.Parent = head
	return tag
end

local function stopEscort(target: Player)
	local state = states[target]
	if not state or not state.escortWeld then
		return
	end
	state.escortWeld:Destroy()
	state.escortWeld = nil
	local officer = state.escortedBy
	state.escortedBy = nil
	if officer and officer.Parent == Players then
		escortUpdate:FireClient(officer, false)
	end

	if state.savedParts then
		for _, saved in state.savedParts do
			if saved.part.Parent then
				saved.part.Massless = saved.massless
				saved.part.CollisionGroup = saved.group
			end
		end
		state.savedParts = nil
	end

	local humanoid, root = getBody(target)
	if humanoid and root then
		humanoid.PlatformStand = false
		pcall(function()
			root:SetNetworkOwner(target)
		end)
	end
end

local function startEscort(officer: Player, target: Player): string?
	local state = states[target]
	if not state then
		return "They need to be cuffed first."
	end
	if state.escortWeld then
		return "Someone is already escorting them."
	end
	for _, other in states do
		if other.escortedBy == officer then
			return "You're already escorting someone."
		end
	end

	local _, officerRoot = getBody(officer)
	local humanoid, root = getBody(target)
	local character = target.Character
	if not officerRoot or not humanoid or not root or not character then
		return "Can't escort right now."
	end

	-- Pull them out of a car seat first (VehicleService skips its exit teleport for escorted players)
	state.escortedBy = officer -- set before the seat pull so VehicleService sees them as escorted
	if humanoid.SeatPart then
		local seatWeld = humanoid.SeatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			seatWeld:Destroy()
		end
		humanoid.Sit = false
	end

	-- Make the suspect weightless and non-colliding so they don't drag or fling the officer
	local saved: { SavedPart } = {}
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(saved, { part = part, massless = part.Massless, group = part.CollisionGroup })
			part.Massless = true
			part.CollisionGroup = ESCORT_GROUP
		end
	end
	state.savedParts = saved

	humanoid.PlatformStand = true
	root.CFrame = officerRoot.CFrame * ESCORT_OFFSET

	local weld = Instance.new("WeldConstraint")
	weld.Name = "EscortWeld"
	weld.Part0 = officerRoot
	weld.Part1 = root
	weld.Parent = officerRoot
	state.escortWeld = weld
	escortUpdate:FireClient(officer, true) -- private: only the escorting officer's client needs it

	-- The officer's client drives the physics, so movement stays smooth
	pcall(function()
		root:SetNetworkOwner(officer)
	end)
	return nil
end

local function clearState(target: Player)
	local state = states[target]
	if not state then
		return
	end
	stopEscort(target)
	for _, connection in state.connections do
		connection:Disconnect()
	end
	if state.tag then
		state.tag:Destroy()
	end
	states[target] = nil
	if target.Parent then
		-- Grounds stay open for 5 minutes after the cuffs come off (only if the cuffing was grounded)
		if state.grounded then
			Authorization.grant(state.officer, target, "identity", "cuff", Util.now() + UNCUFF_GRANT_SECONDS)
		end
		target:SetAttribute("Cuffed", nil)
	end
end

local function cuff(officer: Player, target: Player): string?
	local humanoid = getBody(target)
	local character = target.Character
	if not humanoid or not character then
		return "Can't cuff them right now."
	end
	local grounded, groundsReason = Grounds.forDetention(officer, target)

	local state: CuffState = {
		officer = officer,
		walkSpeed = humanoid.WalkSpeed,
		jumpPower = humanoid.JumpPower,
		jumpHeight = humanoid.JumpHeight,
		connections = {},
		tag = makeTag(character),
		grounded = grounded,
		cuffedAt = Util.now(),
		warnedUngrounded = false,
	}
	states[target] = state
	-- Cuffing itself is free RP. Only the legal side (MDT access, booking) needs grounds, and only the server knows.
	if grounded then
		Authorization.grant(officer, target, "identity", "cuff", nil) -- until uncuffed, then +5 min (clearState)
	end
	local label = if grounded then "grounded" else "UNGROUNDED"
	ModerationService.logInteraction(officer, `Cuffed ({label}: {groundsReason or "none"})`, target)

	humanoid:UnequipTools()
	humanoid.WalkSpeed = CUFFED_WALKSPEED
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	target:SetAttribute("Cuffed", true)

	-- No pulling out tools while cuffed
	table.insert(
		state.connections,
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				task.defer(function()
					humanoid:UnequipTools()
				end)
			end
		end)
	)
	-- Dying or respawning clears the cuffs (jail will handle cuff-dodging later)
	table.insert(
		state.connections,
		humanoid.Died:Connect(function()
			clearState(target)
		end)
	)
	table.insert(
		state.connections,
		target.CharacterRemoving:Connect(function()
			clearState(target)
		end)
	)
	return nil
end

local function uncuff(target: Player)
	local state = states[target]
	if not state then
		return
	end
	stopEscort(target)
	local humanoid = getBody(target)
	if humanoid then
		humanoid.WalkSpeed = state.walkSpeed
		humanoid.JumpPower = state.jumpPower
		humanoid.JumpHeight = state.jumpHeight
	end
	clearState(target)
end

-- Officer died, respawned, switched teams or left: drop anyone they were escorting
local function releaseEscortsBy(officer: Player)
	for target, state in states do
		if state.escortedBy == officer then
			stopEscort(target)
		end
	end
end

local function hasCuffsEquipped(officer: Player): boolean
	local character = officer.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool.Name == TOOL_NAME
end

local function onCuffAction(officer: Player, action: unknown, target: unknown)
	if typeof(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[officer] or 0) < ACTION_COOLDOWN then
		return
	end
	lastAction[officer] = now

	if not isLaw(officer) or not hasCuffsEquipped(officer) then
		return
	end

	if action == "release" then
		releaseEscortsBy(officer)
		return
	end

	if action == "seat" then
		-- Put the suspect you're escorting in the back of the nearest car
		local _, officerRoot = getBody(officer)
		for suspect, state in states do
			if state.escortedBy == officer and officerRoot then
				local seat = VehicleService.freeRearSeat(officerRoot.Position, 16 * Vehicles.SCALE)
				local humanoid = getBody(suspect)
				if not seat or not humanoid then
					notify:FireClient(officer, "No free back seat nearby.")
					return
				end
				stopEscort(suspect)
				seat:Sit(humanoid)
				notify:FireClient(officer, `Put {suspect.DisplayName} in the car.`)
				return
			end
		end
		notify:FireClient(officer, "Escort someone first (E).")
		return
	end

	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == officer then
		return
	end
	local suspect = target :: Player

	local _, officerRoot = getBody(officer)
	local _, suspectRoot = getBody(suspect)
	if not officerRoot or not suspectRoot then
		return
	end
	if (officerRoot.Position - suspectRoot.Position).Magnitude > CUFF_RANGE then
		notify:FireClient(officer, "Get closer.")
		return
	end

	local problem: string? = nil
	if action == "cuff" then
		if states[suspect] or CustodyState.isJailed(suspect) then
			return
		end
		if isLaw(suspect) then
			problem = "You can't cuff other officers."
		else
			problem = cuff(officer, suspect)
			if not problem then
				notify:FireClient(officer, `Cuffed {suspect.DisplayName}.`)
				notify:FireClient(suspect, `You've been cuffed by {officer.DisplayName}.`)
			end
		end
	elseif action == "uncuff" then
		if states[suspect] then
			uncuff(suspect)
			notify:FireClient(officer, `Uncuffed {suspect.DisplayName}.`)
			notify:FireClient(suspect, "You've been uncuffed.")
		end
	elseif action == "escort" then
		local state = states[suspect]
		if state and state.escortedBy == officer then
			stopEscort(suspect)
		else
			problem = startEscort(officer, suspect)
		end
	end

	if problem then
		notify:FireClient(officer, problem)
	end
end

local function makeCuffsTool(): Tool
	local tool = Instance.new("Tool")
	tool.Name = TOOL_NAME
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.ToolTip = "Click a player to cuff or uncuff. E to escort."
	tool:SetAttribute("CuffTool", true)
	return tool
end

function CuffService.start()
	-- Escorted suspects don't collide with anything; the weld holds them in place
	PhysicsService:RegisterCollisionGroup(ESCORT_GROUP)
	PhysicsService:CollisionGroupSetCollidable(ESCORT_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(ESCORT_GROUP, ESCORT_GROUP, false)

	-- Every police team's loadout gets cuffs (TeamService hands loadouts out on spawn)
	local loadouts = ServerStorage:FindFirstChild("Loadouts")
	if not loadouts then
		loadouts = Instance.new("Folder")
		loadouts.Name = "Loadouts"
		loadouts.Parent = ServerStorage
	end
	for _, config in TeamConfig.list do
		if config.isLaw then
			local kit = loadouts:FindFirstChild(config.id)
			if not kit then
				kit = Instance.new("Folder")
				kit.Name = config.id
				kit.Parent = loadouts
			end
			if not kit:FindFirstChild(TOOL_NAME) then
				makeCuffsTool().Parent = kit
			end
		end
	end

	cuffAction.OnServerEvent:Connect(onCuffAction)

	-- Held without grounds for a while: one private heads-up to the officer, plus a staff log.
	-- No auto-release, no penalty.
	task.spawn(function()
		while true do
			task.wait(WARN_CHECK_SECONDS)
			local t = Util.now()
			for target, state in states do
				if not state.warnedUngrounded and t - state.cuffedAt >= UNGROUNDED_WARN_SECONDS then
					local officer = state.officer
					state.warnedUngrounded = true -- one check only, whatever the answer
					if officer.Parent == Players and not state.grounded and not Grounds.forDetention(officer, target) then
						notify:FireClient(officer, "No grounds to hold this person.")
						ModerationService.logInteraction(officer, "Ungrounded detention over 3 min", target)
					end
				end
			end
		end
	end)
	VehicleService.isEscorted = CuffService.isEscorted

	local function onPlayerAdded(player: Player)
		player.CharacterRemoving:Connect(function()
			releaseEscortsBy(player)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		if states[player] and CuffService.onLeftWhileCuffed then
			CuffService.onLeftWhileCuffed(player)
		end
		releaseEscortsBy(player)
		clearState(player)
		lastAction[player] = nil
	end)
end

function CuffService.isCuffed(player: Player): boolean
	return states[player] ~= nil
end

-- True while an officer is escorting this player. Server-side only: this used to be an
-- EscortedBy player attribute, which replicated to every client.
function CuffService.isEscorted(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.escortedBy ~= nil
end

-- The officer escorting this player, if any
function CuffService.escortedBy(player: Player): Player?
	local state = states[player]
	return if state then state.escortedBy else nil
end

-- True if this person was cuffed with real grounds (server-side only; JailService booking)
function CuffService.cuffedWithGrounds(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.grounded
end

-- Take the cuffs off (used when someone gets booked)
function CuffService.release(player: Player)
	uncuff(player)
end

return CuffService
