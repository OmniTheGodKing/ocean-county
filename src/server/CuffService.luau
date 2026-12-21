--!strict
-- Handcuffs for police teams. Hold E (server-timed) to cuff, the suspect is then held in front of the
-- officer (escort). Tap E to let go or take hold again. G seats them in a car.
-- A suspect on the move can be cuffed too: stay within range for the whole hold (checked every 0.1s, out of
-- range breaks it) and finish from behind or beside them (see officerInFront). Tased, down and hands up skip that.
--
-- Movement changes (cuffed, surrendering, stunned) all go through setModifier so they can't overwrite
-- each other's saved walk speed.
--
-- Exit paths for a held suspect (all end in stopEscort, which restores parts, collision group,
-- PlatformStand and network owner): let go, uncuff, seat, jail, suspect dies/respawns/leaves/changes
-- team, officer dies/respawns/leaves/changes team, and the 1s watchdog if the weld is ever lost.
-- A suspect who dies or loses their character while still in the game keeps the cuffs: they come back on
-- after the respawn (recuff). Real release (uncuff, booking, admin, team change) never brings them back.
-- No law player near for 180s (none online for 60s) takes the cuffs off, so nobody is stranded.

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local DeathService = require(script.Parent.DeathService)
local Grounds = require(script.Parent.Grounds)
local ModerationService = require(script.Parent.ModerationService)
local Authorization = require(script.Parent.Authorization)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local VehicleService = require(script.Parent.VehicleService)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local TOOL_NAME = "Handcuffs"
local CUFF_RANGE = 8 -- studs to start a cuff
local FINISH_RANGE = 9.5 -- a little slack at the end: the suspect may have shuffled while you held
local HOLD_SECONDS = 1.2
local HOLD_SECONDS_SUBDUED = 0.5 -- tased, downed or hands up
local HOLD_TOLERANCE = 0.08 -- network jitter allowed on the server timer
local HOLD_MAX = 6 -- an unfinished hold is dropped after this long
local HANDLING_RANGE = 10 -- let go / take hold / uncuff
-- Cuffing someone who is moving (not tased, down or hands up). Checked at the enforcement step, never on the attempt.
local MOVING_SPEED = 4 -- studs/s of flat speed that counts as "moving" (a cuffed walk is 8, a normal walk 16)
local FRONT_DOT = 0.5 -- officer inside the suspect's 60 degree front cone (dot above this) can't finish; beside and behind can
local HOLD_CHECK_STEP = 0.1 -- seconds between range checks while an officer holds E
local HOLD_BREAK_MISSES = 2 -- consecutive misses (0.2s) that break the hold, so one lag spike doesn't
local CUFFED_WALKSPEED = 8
local ESCORT_OFFSET = CFrame.new(0, 0, -3) -- suspect sits 3 studs in front of the officer
local ESCORT_GROUP = "Escorted"

type SavedPart = { massless: boolean, group: string }

type CuffState = {
	officer: Player, -- who cuffed them
	connections: { RBXScriptConnection },
	tag: BillboardGui?,
	escortWeld: WeldConstraint?,
	escortedBy: Player?,
	escortConns: { RBXScriptConnection },
	savedParts: { [BasePart]: SavedPart }?,
	grounded: boolean, -- server-side only: had real grounds when cuffed (gates the MDT grant and arrest)
	cuffedAt: number,
	warnedUngrounded: boolean,
	lawNearAt: number, -- last time any law player was within STRAND_RANGE (or driving them)
	lawOnlineAt: number, -- last time any law player was on the server
}

type Modifier = { speed: number?, noJump: boolean }
type BaseMove = { speed: number, jumpPower: number, jumpHeight: number }
type Pending = { target: Player, startedAt: number, misses: number }

local UNCUFF_GRANT_SECONDS = 300
local UNGROUNDED_WARN_SECONDS = 180 -- held this long without grounds: tell the officer once (no auto-release)
local STRAND_RANGE = 100 -- no law player this close for STRAND_SECONDS: the cuffs come off
local STRAND_SECONDS = 180
local NO_LAW_SECONDS = 60 -- no law player on the server at all
local OFFICER_NEAR = 200 -- re-cuff: put them by the officer if the officer is this close to where they were

local CuffService = {}

-- Set by JailService: called when a cuffed player leaves the game
CuffService.onLeftWhileCuffed = nil :: ((Player) -> ())?
-- Set by LessLethalService (it requires this module, so it can't be required back)
CuffService.subdued = nil :: ((Player) -> boolean)? -- tased or hands up
CuffService.clearSubdue = nil :: ((Player) -> ())? -- end a tase ragdoll / surrender right now

local states: { [Player]: CuffState } = {}
-- Cuffs waiting for a respawn (reset, void, forced death, bleed-out). Real release never leaves one behind.
type Recuff = { officer: Player, grounded: boolean, cuffedAt: number, warned: boolean, position: Vector3? }
local recuff: { [Player]: Recuff } = {}
local leaving: { [Player]: boolean } = {} -- set as a player leaves: no post-uncuff grounds for a goner
local pending: { [Player]: Pending } = {}
local modifiers: { [Player]: { [string]: Modifier } } = {}
local baseMove: { [Player]: BaseMove } = {}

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

-- Movement modifiers ------------------------------------------------------

local function refreshMovement(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local mods = modifiers[player]
	local speed: number? = nil
	local noJump = false
	if mods then
		for _, m in mods do
			if m.speed and (speed == nil or m.speed < speed) then
				speed = m.speed
			end
			if m.noJump then
				noJump = true
			end
		end
	end
	if speed == nil and not noJump then
		local base = baseMove[player]
		if base then
			humanoid.WalkSpeed = base.speed
			humanoid.JumpPower = base.jumpPower
			humanoid.JumpHeight = base.jumpHeight
			baseMove[player] = nil
		end
		return
	end
	local base = baseMove[player]
	if not base then
		base = { speed = humanoid.WalkSpeed, jumpPower = humanoid.JumpPower, jumpHeight = humanoid.JumpHeight }
		baseMove[player] = base
	end
	humanoid.WalkSpeed = speed or base.speed
	humanoid.JumpPower = if noJump then 0 else base.jumpPower
	humanoid.JumpHeight = if noJump then 0 else base.jumpHeight
end

-- speed nil = keep walk speed. Lowest speed wins when several modifiers are active.
function CuffService.setModifier(player: Player, key: string, speed: number?, noJump: boolean?)
	local mods = modifiers[player]
	if not mods then
		mods = {}
		modifiers[player] = mods
	end
	mods[key] = { speed = speed, noJump = noJump == true }
	refreshMovement(player)
end

function CuffService.clearModifier(player: Player, key: string)
	local mods = modifiers[player]
	if not mods or not mods[key] then
		return
	end
	mods[key] = nil
	if next(mods) == nil then
		modifiers[player] = nil
	end
	refreshMovement(player)
end

local function isSubdued(player: Player): boolean
	if player:GetAttribute("Downed") == true then
		return true
	end
	local fn = CuffService.subdued
	return fn ~= nil and fn(player)
end

-- Escort -------------------------------------------------------------------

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

-- Single exit for every way a held suspect stops being held. Safe to call twice.
local function stopEscort(target: Player)
	local state = states[target]
	if not state or not state.escortedBy then
		return
	end
	local officer = state.escortedBy
	state.escortedBy = nil
	local weld = state.escortWeld
	state.escortWeld = nil -- cleared first so the weld's own Destroying watcher ignores this
	if weld then
		weld:Destroy()
	end
	for _, connection in state.escortConns do
		connection:Disconnect()
	end
	table.clear(state.escortConns)

	-- Restore every part. Parts that arrived mid-escort and sit in the escort group go back to Default.
	local character = target.Character
	if character then
		local saved = state.savedParts
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") then
				local s = if saved then saved[d] else nil
				if s then
					d.Massless = s.massless
					d.CollisionGroup = s.group
				elseif d.CollisionGroup == ESCORT_GROUP then
					d.CollisionGroup = "Default"
				end
			end
		end
	end
	state.savedParts = nil

	local humanoid, root = getBody(target)
	if humanoid and root then
		-- No inherited speed from the officer: that is what flings people when a weld lets go
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		humanoid.PlatformStand = target:GetAttribute("Downed") == true -- downed people stay down
		pcall(function()
			root:SetNetworkOwner(target)
		end)
	end
	if officer.Parent == Players then
		escortUpdate:FireClient(officer, false, nil)
	end
end

local function startEscort(officer: Player, target: Player): string?
	local state = states[target]
	if not state then
		return "They need to be cuffed first."
	end
	if state.escortedBy then
		return "Someone is already holding them."
	end
	for _, other in states do
		if other.escortedBy == officer then
			return "You're already holding someone."
		end
	end

	local officerHumanoid, officerRoot = getBody(officer)
	local humanoid, root = getBody(target)
	local character = target.Character
	if not officerHumanoid or not officerRoot or not humanoid or not root or not character then
		return "Can't do that right now."
	end

	state.escortedBy = officer -- set before the seat pull so VehicleService sees them as escorted
	if humanoid.SeatPart then
		local seatWeld = humanoid.SeatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			seatWeld:Destroy()
		end
		humanoid.Sit = false
	end

	-- Weightless and non-colliding so they can't drag or fling the officer
	local saved: { [BasePart]: SavedPart } = {}
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			saved[part] = { massless = part.Massless, group = part.CollisionGroup }
			part.Massless = true
			part.CollisionGroup = ESCORT_GROUP
		end
	end
	state.savedParts = saved

	humanoid.PlatformStand = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = officerRoot.CFrame * ESCORT_OFFSET

	local weld = Instance.new("WeldConstraint")
	weld.Name = "EscortWeld"
	weld.Part0 = officerRoot
	weld.Part1 = root
	weld.Parent = officerRoot
	state.escortWeld = weld

	-- Safety nets: anything that ends the hold from the officer's side lets the suspect go
	table.insert(
		state.escortConns,
		weld.Destroying:Connect(function()
			if state.escortWeld == weld then
				task.defer(stopEscort, target)
			end
		end)
	)
	table.insert(
		state.escortConns,
		officerHumanoid.Died:Connect(function()
			stopEscort(target)
		end)
	)
	table.insert(
		state.escortConns,
		officer:GetPropertyChangedSignal("Team"):Connect(function()
			stopEscort(target)
		end)
	)
	table.insert(
		state.escortConns,
		officer.CharacterRemoving:Connect(function()
			stopEscort(target)
		end)
	)

	escortUpdate:FireClient(officer, true, target) -- private: only the officer's client needs it
	pcall(function()
		root:SetNetworkOwner(officer)
	end)
	return nil
end

-- Tears the live cuff state down without deciding what it means (release or suspend)
local function dismantle(target: Player, state: CuffState)
	stopEscort(target)
	for _, connection in state.connections do
		connection:Disconnect()
	end
	if state.tag then
		state.tag:Destroy()
	end
	states[target] = nil
	CuffService.clearModifier(target, "cuff")
end

-- A waiting re-cuff ends for real (uncuffed, booked, admin, team change, left)
local function dropRecuff(target: Player)
	local rec = recuff[target]
	if not rec then
		return
	end
	recuff[target] = nil
	if rec.grounded and rec.officer.Parent == Players and target.Parent == Players and not leaving[target] then
		Authorization.grant(rec.officer, target, "identity", "cuff", Util.now() + UNCUFF_GRANT_SECONDS)
	end
	if target.Parent == Players then
		target:SetAttribute("Cuffed", nil)
	end
end

-- Real release: the cuffs come off and nothing brings them back
local function clearState(target: Player)
	local state = states[target]
	if not state then
		dropRecuff(target)
		return
	end
	dismantle(target, state)
	if target.Parent == Players then
		-- Grounds stay open for 5 minutes after the cuffs come off (only if the cuffing was grounded)
		if state.grounded and not leaving[target] then
			Authorization.grant(state.officer, target, "identity", "cuff", Util.now() + UNCUFF_GRANT_SECONDS)
		end
		target:SetAttribute("Cuffed", nil)
	end
end

-- Death or character removal while still in the game: not a release. The cuffs wait for the next character.
-- The Cuffed attribute stays on so job switching and home spawn stay blocked meanwhile.
local function suspendCuffs(target: Player)
	local state = states[target]
	if not state then
		return
	end
	local root = Util.rootOf(target)
	-- Last safe spot, not the death spot: a hazard death (fire, void) must not repeat after the re-cuff
	local position = DeathService.lastSafe(target)
	if not position and root and not DeathService.isBelowMap(root.Position) then
		position = root.Position
	end
	recuff[target] = {
		officer = state.officer,
		grounded = state.grounded,
		cuffedAt = state.cuffedAt,
		warned = state.warnedUngrounded,
		position = position,
	}
	dismantle(target, state)
end

-- Puts live cuffs on the target's current character (no escort). Used by cuff() and by the respawn restore.
local function applyCuffs(target: Player, officer: Player, grounded: boolean, cuffedAt: number, warned: boolean): CuffState?
	local character = target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return nil
	end
	local t = Util.now()
	local state: CuffState = {
		officer = officer,
		connections = {},
		tag = makeTag(character),
		escortConns = {},
		grounded = grounded,
		cuffedAt = cuffedAt,
		warnedUngrounded = warned,
		lawNearAt = t,
		lawOnlineAt = t,
	}
	states[target] = state

	humanoid:UnequipTools()
	CuffService.setModifier(target, "cuff", CUFFED_WALKSPEED, true)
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
	-- Dying or losing the character keeps the cuffs for the respawn; changing team clears them
	-- (jail handles cuff-dodging by leaving)
	table.insert(
		state.connections,
		humanoid.Died:Connect(function()
			suspendCuffs(target)
		end)
	)
	table.insert(
		state.connections,
		target.CharacterRemoving:Connect(function()
			suspendCuffs(target)
		end)
	)
	table.insert(
		state.connections,
		target:GetPropertyChangedSignal("Team"):Connect(function()
			clearState(target)
		end)
	)
	return state
end

local function cuff(officer: Player, target: Player): string?
	local humanoid = getBody(target)
	local character = target.Character
	if not humanoid or not character then
		return "Can't cuff them right now."
	end
	local grounded, groundsReason = Grounds.forDetention(officer, target)

	-- Hands down, ragdoll over: they go straight from tased or surrendering to cuffed
	local clear = CuffService.clearSubdue
	if clear then
		clear(target)
	end

	if not applyCuffs(target, officer, grounded, Util.now(), false) then
		return "Can't cuff them right now."
	end
	-- Cuffing itself is free RP. Only the legal side (MDT access, arrest) needs grounds, and only the server knows.
	if grounded then
		Authorization.grant(officer, target, "identity", "cuff", nil) -- until uncuffed, then +5 min (clearState)
	end
	DataService.noteDutyAction(officer)
	local label = if grounded then "grounded" else "UNGROUNDED"
	ModerationService.logInteraction(officer, `Cuffed ({label}: {groundsReason or "none"})`, target)

	-- Straight into the held position
	return startEscort(officer, target)
end

-- After a respawn: the same cuffs, the same grounded flag, where they were (or by the officer)
local function restoreCuffs(target: Player, character: Model)
	local rec = recuff[target]
	if not rec then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or recuff[target] ~= rec or target.Character ~= character then
		return
	end
	recuff[target] = nil
	if not applyCuffs(target, rec.officer, rec.grounded, rec.cuffedAt, rec.warned) then
		recuff[target] = rec
		return
	end
	local spot = rec.position
	local _, officerRoot = getBody(rec.officer)
	if spot and officerRoot and (officerRoot.Position - spot).Magnitude <= OFFICER_NEAR then
		spot = officerRoot.Position + officerRoot.CFrame.RightVector * 3
	end
	local root = character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 5)
	if spot and root and root:IsA("BasePart") and target.Character == character then
		character:PivotTo(CFrame.new(spot + Vector3.new(0, 3, 0)))
		root.AssemblyLinearVelocity = Vector3.zero
	end
end

local function uncuff(target: Player)
	clearState(target)
end

local function hasCuffsEquipped(officer: Player): boolean
	local character = officer.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool.Name == TOOL_NAME
end

-- Common checks for starting or finishing a cuff. Returns a message for the officer, or nil if ok.
local function checkCuffable(officer: Player, suspect: Player, range: number): (boolean, string?)
	if suspect == officer or not isLaw(officer) or not hasCuffsEquipped(officer) then
		return false, nil
	end
	local _, officerRoot = getBody(officer)
	local _, suspectRoot = getBody(suspect)
	if not officerRoot or not suspectRoot then
		return false, nil
	end
	if officer:GetAttribute("Cuffed") or CustodyState.isJailed(officer) then
		return false, nil
	end
	if states[suspect] or CustodyState.isJailed(suspect) then
		return false, nil
	end
	if isLaw(suspect) then
		return false, "You can't cuff other officers."
	end
	if (officerRoot.Position - suspectRoot.Position).Magnitude > range then
		return false, "Get closer."
	end
	return true, nil
end

local function lineOfSight(officer: Player, suspect: Player): boolean
	local officerCharacter = officer.Character
	local suspectCharacter = suspect.Character
	local _, a = getBody(officer)
	local _, b = getBody(suspect)
	if not officerCharacter or not suspectCharacter or not a or not b then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { officerCharacter }
	local result = workspace:Raycast(a.Position, b.Position - a.Position, params)
	return result == nil or result.Instance:IsDescendantOf(suspectCharacter)
end

-- True when the suspect is on the move (flat speed) and the officer is in front of them. Tased, down, hands up,
-- standing still and seated suspects are never blocked by this. Server-side only.
local function officerInFront(officer: Player, suspect: Player): boolean
	if isSubdued(suspect) then
		return false
	end
	local humanoid, suspectRoot = getBody(suspect)
	local _, officerRoot = getBody(officer)
	if not humanoid or not suspectRoot or not officerRoot or humanoid.SeatPart then
		return false
	end
	local velocity = suspectRoot.AssemblyLinearVelocity
	if Vector3.new(velocity.X, 0, velocity.Z).Magnitude < MOVING_SPEED then
		return false
	end
	local toOfficer = officerRoot.Position - suspectRoot.Position
	local flat = Vector3.new(toOfficer.X, 0, toOfficer.Z)
	local look = suspectRoot.CFrame.LookVector
	local facing = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 or facing.Magnitude < 0.01 then
		return false
	end
	return facing.Unit:Dot(flat.Unit) > FRONT_DOT
end

local function requiredHold(target: Player): number
	return if isSubdued(target) then HOLD_SECONDS_SUBDUED else HOLD_SECONDS
end

local function onCuffAction(officer: Player, action: unknown, target: unknown)
	if not RateLimit.allow(officer, "CuffAction", 8) then
		return
	end
	if typeof(action) ~= "string" then
		return
	end

	if action == "cancel" then
		pending[officer] = nil
		return
	end

	if not isLaw(officer) then
		return
	end

	if action == "release" then
		-- Letting go works whatever is in your hands; the suspect stays cuffed and standing
		for suspect, state in states do
			if state.escortedBy == officer then
				stopEscort(suspect)
			end
		end
		return
	end

	if not hasCuffsEquipped(officer) then
		return
	end

	if action == "seat" then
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
		notify:FireClient(officer, "Hold someone first (E).")
		return
	end

	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == officer then
		return
	end
	local suspect = target :: Player

	if action == "start" then
		local ok, problem = checkCuffable(officer, suspect, CUFF_RANGE)
		if not ok then
			pending[officer] = nil
			if problem then
				notify:FireClient(officer, problem)
			end
			return
		end
		pending[officer] = { target = suspect, startedAt = os.clock(), misses = 0 }
		return
	end

	if action == "finish" then
		local hold = pending[officer]
		pending[officer] = nil
		if not hold or hold.target ~= suspect then
			return
		end
		local elapsed = os.clock() - hold.startedAt
		if elapsed > HOLD_MAX then
			return
		end
		if elapsed < requiredHold(suspect) - HOLD_TOLERANCE then
			notify:FireClient(officer, "Keep holding.")
			return
		end
		local ok, problem = checkCuffable(officer, suspect, FINISH_RANGE)
		if not ok then
			if problem then
				notify:FireClient(officer, problem)
			end
			return
		end
		if not lineOfSight(officer, suspect) then
			notify:FireClient(officer, "Something is in the way.")
			return
		end
		if officerInFront(officer, suspect) then
			notify:FireClient(officer, "They're facing you. Get behind or beside them.")
			return
		end
		local failure = cuff(officer, suspect)
		if failure then
			notify:FireClient(officer, failure)
			return
		end
		notify:FireClient(officer, `Cuffed {suspect.DisplayName}.`)
		notify:FireClient(suspect, `You've been cuffed by {officer.DisplayName}.`)
		return
	end

	local _, officerRoot = getBody(officer)
	local _, suspectRoot = getBody(suspect)
	if not officerRoot or not suspectRoot then
		return
	end
	if (officerRoot.Position - suspectRoot.Position).Magnitude > HANDLING_RANGE then
		notify:FireClient(officer, "Get closer.")
		return
	end

	if action == "uncuff" then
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
			local problem = startEscort(officer, suspect)
			if problem then
				notify:FireClient(officer, problem)
			end
		end
	end
end

local function makeCuffsTool(): Tool
	local tool = Instance.new("Tool")
	tool.Name = TOOL_NAME
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.ToolTip = "Hold E near someone to cuff them. E on a cuffed person: let go or take hold."
	tool:SetAttribute("CuffTool", true)
	return tool
end

-- Is a law player close to this cuffed person, or driving the car they sit in?
local function lawNear(target: Player): boolean
	local _, targetRoot = getBody(target)
	if not targetRoot then
		return false
	end
	local humanoid = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat then
		local car = seat:FindFirstAncestorWhichIsA("Model")
		local driverSeat = car and car:FindFirstChildWhichIsA("VehicleSeat", true)
		local occupant = driverSeat and driverSeat.Occupant
		local driver = occupant and Players:GetPlayerFromCharacter(occupant.Parent)
		if driver and driver ~= target and isLaw(driver) then
			return true
		end
	end
	for _, other in Players:GetPlayers() do
		if other ~= target and isLaw(other) then
			local _, root = getBody(other)
			if root and (root.Position - targetRoot.Position).Magnitude <= STRAND_RANGE then
				return true
			end
		end
	end
	return false
end

-- Watchdog: a held suspect never stays stuck if the officer or the weld disappears without an event
local function watchdog()
	local t = Util.now()
	local clock = os.clock()
	for officer, hold in pending do
		if officer.Parent ~= Players or clock - hold.startedAt > HOLD_MAX then
			pending[officer] = nil
		end
	end
	local lawOnline = false
	for _, p in Players:GetPlayers() do
		if isLaw(p) then
			lawOnline = true
			break
		end
	end
	for target, state in states do
		-- Nobody gets stranded in cuffs: no law player near for a while, or none on the server at all
		if lawNear(target) then
			state.lawNearAt = t
		end
		if lawOnline then
			state.lawOnlineAt = t
		end
		if t - state.lawNearAt >= STRAND_SECONDS or t - state.lawOnlineAt >= NO_LAW_SECONDS then
			clearState(target)
			notify:FireClient(target, "The cuffs came off. No officers were around.")
			continue
		end
		local officer = state.escortedBy
		if officer then
			local weld = state.escortWeld
			local humanoid, root = getBody(officer)
			if
				officer.Parent ~= Players
				or not humanoid
				or not root
				or not isLaw(officer)
				or not weld
				or weld.Parent == nil
				or (weld.Part1 :: BasePart?) == nil
				or weld.Part1.Parent ~= target.Character
			then
				stopEscort(target)
			end
		end
		-- Held without grounds for a while: one private heads-up to the officer, plus a staff log.
		-- No auto-release, no penalty.
		if not state.warnedUngrounded and t - state.cuffedAt >= UNGROUNDED_WARN_SECONDS then
			local officerOfCuff = state.officer
			state.warnedUngrounded = true -- one check only, whatever the answer
			if officerOfCuff.Parent == Players and not state.grounded and not Grounds.forDetention(officerOfCuff, target) then
				notify:FireClient(officerOfCuff, "No grounds to hold this person.")
				ModerationService.logInteraction(officerOfCuff, "Ungrounded detention over 3 min", target)
			end
		end
	end
end

function CuffService.start()
	-- Held suspects don't collide with anything; the weld holds them in place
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

	-- A hold in progress is checked the whole way, not just at the ends: get out of range (or the cuffs
	-- come away, or someone else cuffs them) and it breaks. Cheap: `pending` holds a few entries at most.
	task.spawn(function()
		while true do
			task.wait(HOLD_CHECK_STEP)
			for officer, hold in pending do
				local ok, problem = checkCuffable(officer, hold.target, FINISH_RANGE)
				if ok then
					hold.misses = 0
				else
					hold.misses += 1
					if hold.misses >= HOLD_BREAK_MISSES then
						pending[officer] = nil
						if problem and officer.Parent == Players then
							notify:FireClient(officer, "They got away.")
						end
					end
				end
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok = pcall(watchdog)
			if not ok then
				warn("[CuffService] watchdog errored")
			end
		end
	end)
	VehicleService.isEscorted = CuffService.isEscorted

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character)
			restoreCuffs(player, character)
		end)
		-- A server-side team change while waiting to respawn ends the cuffs for real
		player:GetPropertyChangedSignal("Team"):Connect(function()
			dropRecuff(player)
		end)
		player.CharacterRemoving:Connect(function()
			-- Anyone this officer is holding is let go; speed changes belonged to the old character
			for target, state in states do
				if state.escortedBy == player then
					stopEscort(target)
				end
			end
			pending[player] = nil
			modifiers[player] = nil
			baseMove[player] = nil
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		leaving[player] = true
		task.delay(10, function()
			leaving[player] = nil
		end)
		-- CharacterRemoving can run first and leave a waiting re-cuff: that still counts as cuffed
		if (states[player] or recuff[player]) and CuffService.onLeftWhileCuffed then
			CuffService.onLeftWhileCuffed(player)
		end
		for target, state in states do
			if state.escortedBy == player then
				stopEscort(target)
			end
		end
		clearState(player)
		pending[player] = nil
		modifiers[player] = nil
		baseMove[player] = nil
	end)
end

function CuffService.isCuffed(player: Player): boolean
	return states[player] ~= nil or recuff[player] ~= nil
end

-- True while an officer is holding this player. Server-side only: this used to be an
-- EscortedBy player attribute, which replicated to every client.
function CuffService.isEscorted(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.escortedBy ~= nil
end

-- The officer holding this player, if any
function CuffService.escortedBy(player: Player): Player?
	local state = states[player]
	return if state then state.escortedBy else nil
end

-- True if this person was cuffed with real grounds (server-side only; JailService arrest)
function CuffService.cuffedWithGrounds(player: Player): boolean
	local state = states[player]
	if state then
		return state.grounded
	end
	local rec = recuff[player] -- dead window: the cuffs are waiting for the respawn
	return rec ~= nil and rec.grounded
end

-- Take the cuffs off (used when someone is sent to jail)
function CuffService.release(player: Player)
	uncuff(player)
end

return CuffService
