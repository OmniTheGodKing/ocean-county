--!strict
-- Booking, sentences, cells and release. Jail time is saved so leaving doesn't dodge it.
--
-- Map setup (Workspace > Jail folder). If it's missing, a placeholder jail gets built.
--   BookingZone  - any number of see-through boxes. Officers book suspects while standing inside one.
--   CellSpawn    - any number of parts inside the cells. Jailed players get sent to a random one.
--   ReleasePoint - one part outside the jail where people go when their time is up.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Authorization = require(script.Parent.Authorization)
local Charges = require(ReplicatedStorage.Shared.Charges)
local CrimeService = require(script.Parent.CrimeService)
local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local Grounds = require(script.Parent.Grounds)
local IdentificationService = require(script.Parent.IdentificationService)
local IncidentService = require(script.Parent.IncidentService)
local ModerationService = require(script.Parent.ModerationService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local TrafficService = require(script.Parent.TrafficService)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local BOOKING_RANGE = 12 -- studs between officer and suspect when booking
local BOOKING_GRANT_SECONDS = 600 -- MDT identity grounds after booking someone
local ESCAPE_RADIUS = 50 -- farther than this from every cell = escaped, gets sent back
local PLACEHOLDER_ORIGIN = Vector3.new(0, 0, 160)

type Hooks = {
	release: (Player) -> (), -- CuffService: take the cuffs off
	isCuffed: (Player) -> boolean,
	cuffedWithGrounds: (Player) -> boolean, -- CuffService: was this person cuffed with real grounds
}

local JailService = {}

local remotes = ReplicatedStorage.Remotes
local jailAction = remotes.JailAction :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local store: DataStore? = nil
local hooks: Hooks? = nil
local jailUntil: { [Player]: number } = {} -- server time when they get out
local jailReason: { [Player]: string } = {}
local leftCuffed: { [Player]: boolean } = {} -- set by CuffService as a cuffed player leaves

local now = Util.now

-- Map --------------------------------------------------------------------

local function block(parent: Instance, name: string, size: Vector3, position: Vector3, color: Color3, transparency: number?)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = Enum.Material.Concrete
	part.Transparency = transparency or 0
	part.Parent = parent
	return part
end

local function buildPlaceholderJail(): Folder
	warn("[JailService] No Workspace.Jail in the map, building a placeholder jail")
	local folder = Instance.new("Folder")
	folder.Name = "Jail"

	local o = PLACEHOLDER_ORIGIN
	local grey = Color3.fromRGB(120, 120, 125)
	local w, h = 30, 12
	block(folder, "Floor", Vector3.new(w, 1, w), o + Vector3.new(0, 0.5, 0), grey)
	block(folder, "Roof", Vector3.new(w, 1, w), o + Vector3.new(0, h + 1, 0), grey, 0.6)
	block(folder, "Wall", Vector3.new(w, h, 1), o + Vector3.new(0, h / 2 + 1, -w / 2), grey)
	block(folder, "Wall", Vector3.new(w, h, 1), o + Vector3.new(0, h / 2 + 1, w / 2), grey)
	block(folder, "Wall", Vector3.new(1, h, w), o + Vector3.new(-w / 2, h / 2 + 1, 0), grey)
	block(folder, "Wall", Vector3.new(1, h, w), o + Vector3.new(w / 2, h / 2 + 1, 0), grey)

	local cell = block(folder, "CellSpawn", Vector3.new(4, 1, 4), o + Vector3.new(0, 1.1, 0), Color3.fromRGB(255, 170, 0))
	cell.CanCollide = false

	local release = block(folder, "ReleasePoint", Vector3.new(6, 1, 6), o + Vector3.new(0, 0.5, -w / 2 - 12), Color3.fromRGB(80, 200, 120))
	release.CanCollide = true

	-- Booking zone next to the GPD placeholder spawn
	local gpd = TeamConfig.byId.GPD
	local booking = block(folder, "BookingZone", Vector3.new(16, 10, 16), gpd.fallbackSpawn + Vector3.new(0, 4.5, 20), Color3.fromRGB(60, 120, 255), 0.85)
	booking.CanCollide = false
	booking.CanQuery = false
	booking.CanTouch = false
	booking.Material = Enum.Material.ForceField

	folder.Parent = workspace
	return folder
end

local function jailFolder(): Instance
	return workspace:FindFirstChild("Jail") or buildPlaceholderJail()
end

local function partsNamed(name: string): { BasePart }
	local found = {}
	for _, child in jailFolder():GetDescendants() do
		if child.Name == name and child:IsA("BasePart") then
			table.insert(found, child)
		end
	end
	return found
end

local function inBookingZone(position: Vector3): boolean
	for _, zone in partsNamed("BookingZone") do
		local p = zone.CFrame:PointToObjectSpace(position)
		local half = zone.Size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
			return true
		end
	end
	return false
end

local rootOf = Util.rootOf

local function sendTo(player: Player, part: BasePart?)
	local character = player.Character
	if character and part then
		character:PivotTo(part.CFrame + Vector3.new(0, 3.5, 0))
	end
end

local function randomCell(): BasePart?
	local cells = partsNamed("CellSpawn")
	return if #cells > 0 then cells[math.random(1, #cells)] else nil
end

-- Saving -----------------------------------------------------------------

-- Jail time lives in the player's profile (DataService), so it saves with everything else.
-- The old JailTime_v1 store is only read once per player, to carry over sentences from before.
local function save(player: Player, seconds: number, reason: string?)
	local profile = DataService.get(player)
	if profile then
		profile.jail = { seconds = math.max(0, math.ceil(seconds)), reason = reason or "Unserved jail time" }
	end
end

local function loadLegacy(player: Player): number
	if not store then
		return 0
	end
	local ok, result = pcall(function()
		return (store :: DataStore):GetAsync(tostring(player.UserId))
	end)
	if ok and typeof(result) == "number" then
		return result
	end
	return 0
end

-- Jailing ----------------------------------------------------------------

local function stripTools(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:UnequipTools()
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		backpack:ClearAllChildren()
	end
end

local function jail(player: Player, seconds: number, reason: string)
	local untilTime = now() + seconds
	jailUntil[player] = untilTime
	jailReason[player] = reason
	CustodyState.set(player, { untilTime = untilTime, reason = reason })
	CrimeService.pushStatus(player)
	stripTools(player)
	-- Out of any car seat first, or the teleport would drag the car along
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart then
		local seatWeld = humanoid.SeatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			seatWeld:Destroy()
		end
		humanoid.Sit = false
	end
	sendTo(player, randomCell())
	save(player, seconds, reason)
end

local function release(player: Player)
	jailUntil[player] = nil
	jailReason[player] = nil
	CustodyState.set(player, nil)
	CrimeService.pushStatus(player)
	local releasePoints = partsNamed("ReleasePoint")
	sendTo(player, releasePoints[1])
	notify:FireClient(player, "You've been released. Stay out of trouble.")
	save(player, 0)
end

function JailService.isJailed(player: Player): boolean
	return CustodyState.isJailed(player)
end

-- Private: for server code and the jailed player's own PrivateStatus only
function JailService.jailInfo(player: Player): CustodyState.JailInfo?
	return CustodyState.get(player)
end

-- For admin commands
function JailService.sentence(player: Player, seconds: number, reason: string)
	if hooks and hooks.isCuffed(player) then
		hooks.release(player)
	end
	jail(player, seconds, reason)
end

function JailService.free(player: Player)
	if jailUntil[player] then
		release(player)
	end
end

local function onBook(officer: Player, suspect: Player, chargeIds: { any })
	local h = hooks :: Hooks
	local officerRoot = rootOf(officer)
	local suspectRoot = rootOf(suspect)
	if not officerRoot or not suspectRoot then
		return
	end
	if not inBookingZone(officerRoot.Position) then
		notify:FireClient(officer, "You need to be in a booking area.")
		return
	end
	if (officerRoot.Position - suspectRoot.Position).Magnitude > BOOKING_RANGE then
		notify:FireClient(officer, "Bring them closer.")
		return
	end
	if not h.isCuffed(suspect) then
		notify:FireClient(officer, "They need to be cuffed.")
		return
	end
	if jailUntil[suspect] then
		return
	end
	-- Booking is enforcement: it needs grounds now, or grounds at cuff time. Same text whatever the reason.
	if not Grounds.forDetention(officer, suspect) and not h.cuffedWithGrounds(suspect) then
		notify:FireClient(officer, "No grounds to book this person.")
		ModerationService.logInteraction(officer, "Booking refused (no grounds)", suspect)
		return
	end

	-- Add up the charges, ignoring anything unknown or repeated
	local seen: { [string]: boolean } = {}
	local names = {}
	local total = 0
	for _, id in chargeIds do
		if typeof(id) == "string" and not seen[id] then
			local charge = Charges.byId[id]
			local supported = true
			if charge and id == "SuspendedReg" and not TrafficService.droveSuspendedRecently(suspect) then
				notify:FireClient(officer, `Charge not supported: {charge.name}.`)
				supported = false
			end
			if charge and id == "FailToID" and not IdentificationService.refusedRecently(suspect) then
				notify:FireClient(officer, `Charge not supported: {charge.name}.`)
				supported = false
			end
			if charge and supported then
				seen[id] = true
				total += charge.seconds
				table.insert(names, charge.name)
			end
		end
	end
	if total == 0 then
		notify:FireClient(officer, "Pick at least one charge.")
		return
	end
	total = math.min(total, Charges.MAX_SENTENCE)

	local reason = table.concat(names, ", ")
	h.release(suspect)
	jail(suspect, total, reason)

	CrimeService.resolveWarrant(suspect, "Booked")
	Authorization.grant(officer, suspect, "identity", "booking", Util.now() + BOOKING_GRANT_SECONDS)
	DataService.addArrest(suspect, reason, total)
	-- Close any open robbery this suspect set off
	local robbery = IncidentService.findBySubject(suspect, "robbery")
	if robbery then
		IncidentService.resolve(robbery.id, `Suspect booked by {officer.DisplayName}`)
	end
	DataService.addBooking(officer)
	ProgressionService.recordStat(officer, nil, "arrests")
	-- Cash plus the unlock count (Addendum s5 amendment). 0 = a farming guard stopped it.
	local paid = ProgressionService.creditArrest(officer, suspect)

	local minutes = string.format("%d:%02d", total // 60, total % 60)
	notify:FireClient(officer, `Booked {suspect.DisplayName} for {minutes}.{if paid > 0 then ` +${paid}` else " No arrest pay: same person too soon, or your hourly limit."}`)
	notify:FireClient(suspect, `Booked by {officer.DisplayName}: {reason}`, 5)
	print(`[Jail] {officer.Name} booked {suspect.Name} for {total}s: {reason}`)
end

local function onJailAction(officer: Player, action: unknown, target: unknown, chargeIds: unknown)
	if not RateLimit.allow(officer, "JailAction", 2) then
		return
	end
	if action ~= "book" then
		return
	end
	local team = officer.Team
	local teamId = team and team:GetAttribute("TeamId")
	local config = if typeof(teamId) == "string" then TeamConfig.byId[teamId] else nil
	if not config or not config.isLaw then
		return
	end
	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == officer then
		return
	end
	if typeof(chargeIds) ~= "table" then
		return
	end
	onBook(officer, target :: Player, chargeIds :: { any })
end

-- Called by CuffService right before a cuffed player leaves the game
-- Called by CuffService as a cuffed player leaves. Roblox doesn't promise which PlayerRemoving
-- handler runs first, so the leaving hook below checks both this flag and the live cuff state.
function JailService.onLeftWhileCuffed(player: Player)
	leftCuffed[player] = true
end

function JailService.start(cuffHooks: Hooks)
	hooks = cuffHooks
	jailFolder()

	local ok, result = pcall(function()
		return DataStoreService:GetDataStore("JailTime_v1")
	end)
	if ok then
		store = result
	else
		warn("[JailService] DataStores unavailable, jail time won't save. In Studio: Game Settings > Security > Enable Studio Access to API Services.")
	end

	jailAction.OnServerEvent:Connect(onJailAction)

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function()
			if jailUntil[player] then
				-- Respawned while jailed: back to a cell
				CrimeService.pushStatus(player)
				task.defer(function()
					stripTools(player)
					sendTo(player, randomCell())
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Saved jail time comes back when the profile loads
	DataService.onLoaded(function(player, profile)
		if not profile.legacyJailChecked then
			local old = loadLegacy(player)
			if old > profile.jail.seconds then
				profile.jail = { seconds = old, reason = "Unserved jail time" }
			end
			profile.legacyJailChecked = true
		end
		local remaining = profile.jail.seconds
		if remaining > 0 and player.Parent and not jailUntil[player] then
			jailUntil[player] = now() + remaining
			jailReason[player] = if profile.jail.reason ~= "" then profile.jail.reason else "Unserved jail time"
			CustodyState.set(player, { untilTime = jailUntil[player], reason = jailReason[player] })
			CrimeService.pushStatus(player)
			if player.Character then
				stripTools(player)
				sendTo(player, randomCell())
			end
		end
	end)

	-- Leaving: freeze what's left. Leaving while cuffed means at least LEFT_WHILE_CUFFED.
	DataService.onLeaving(function(player, profile)
		local untilTime = jailUntil[player]
		jailUntil[player] = nil
		local remaining = if untilTime then untilTime - now() else 0
		local reason = jailReason[player] or "Unserved jail time"
		local wasCuffed = leftCuffed[player] or (hooks ~= nil and hooks.isCuffed(player))
		leftCuffed[player] = nil
		if wasCuffed and remaining < Charges.LEFT_WHILE_CUFFED then
			remaining = Charges.LEFT_WHILE_CUFFED
			reason = "Left the game while cuffed"
		end
		profile.jail = { seconds = math.max(0, math.ceil(remaining)), reason = reason }
	end)
	Players.PlayerRemoving:Connect(function(player)
		-- Not cleared right away: the leaving hook may run after this and still needs it
		task.delay(10, function()
			jailUntil[player] = nil
			jailReason[player] = nil
			CustodyState.forget(player)
			leftCuffed[player] = nil
		end)
	end)

	-- Once a second: let out anyone whose time is up, send escapees back
	task.spawn(function()
		while true do
			task.wait(1)
			local t = now()
			for player, untilTime in jailUntil do
				if player.Parent ~= Players then
					continue -- left; the leaving hook already saved their time
				end
				if t >= untilTime then
					release(player)
				else
					local root = rootOf(player)
					if root then
						local closest = math.huge
						for _, cell in partsNamed("CellSpawn") do
							closest = math.min(closest, (cell.Position - root.Position).Magnitude)
						end
						if closest > ESCAPE_RADIUS then
							sendTo(player, randomCell())
							notify:FireClient(player, "Nice try.")
						end
					end
				end
			end
		end
	end)

	-- When a server shuts down, give the PlayerRemoving saves a moment to finish
	game:BindToClose(function()
		if not RunService:IsStudio() then
			task.wait(3)
		end
	end)
end

return JailService
