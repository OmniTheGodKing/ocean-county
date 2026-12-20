--!strict
-- Basic housing (blueprint 9.2). Players own a property TIER (saved in profile.home), not a plot.
-- Each server has plots (models tagged "Property", attributes Tier and PropertyId). When an
-- owner loads in or buys, the server claims a free plot of their tier for the session and
-- frees it when they leave. Rent, buying, door lock, guests and spawn choice are all decided here.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local DeathService = require(script.Parent.DeathService)
local RateLimit = require(script.Parent.RateLimit)
local Housing = require(ReplicatedStorage.Shared.Housing)
local Util = require(ReplicatedStorage.Shared.Util)

local remotes = ReplicatedStorage.Remotes
local housingRemote = remotes.Housing :: RemoteFunction
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

type Plot = {
	id: string,
	tier: string,
	model: Model,
	door: BasePart,
	homeSpawn: BasePart,
	inside: BasePart,
	pad: BasePart,
	label: TextLabel?,
	owner: Player?,
}

local HousingService = {}

local RENT_CHECK_SECONDS = 60
local ENTER_RANGE = 20 -- studs from the door when the prompt fires

local plots: { Plot } = {}
local plotOf: { [Player]: Plot } = {}

-- Helpers ------------------------------------------------------------------

local function tierName(tierId: string): string
	local tier = Housing.byId[tierId]
	return if tier then tier.name else tierId
end

local function homeOf(player: Player): DataService.Home?
	local profile = DataService.get(player)
	return if profile then profile.home else nil
end

local function isGuest(home: DataService.Home, player: Player): boolean
	return home.guests[tostring(player.UserId)] == true
end

local function setSign(plot: Plot)
	local owner = plot.owner
	if plot.label then
		plot.label.Text = if owner then owner.DisplayName else if plot.tier == "apartment" then "For rent" else "For sale"
	end
end

local function setDoorLook(plot: Plot)
	local owner = plot.owner
	local home = if owner then homeOf(owner) else nil
	local locked = home ~= nil and home.locked
	plot.door.Color = if locked then Color3.fromRGB(150, 50, 45) else Color3.fromRGB(110, 75, 45)
end

local function releasePlot(plot: Plot)
	plot.owner = nil
	plot.model:SetAttribute("OwnerId", nil)
	plot.pad:SetAttribute("Owner", nil)
	setSign(plot)
	setDoorLook(plot)
end

local function release(player: Player)
	local plot = plotOf[player]
	if plot then
		plotOf[player] = nil
		if plot.owner == player then
			releasePlot(plot)
		end
	end
end

-- Gives the player a free plot of their tier (does nothing if they have none or already hold one).
local function claim(player: Player, announce: boolean)
	local home = homeOf(player)
	if not home or home.tier == "" then
		release(player)
		return
	end
	local current = plotOf[player]
	if current and current.tier == home.tier then
		return
	end
	release(player)
	for _, plot in plots do
		if plot.tier == home.tier and plot.owner == nil then
			plot.owner = player
			plotOf[player] = plot
			plot.model:SetAttribute("OwnerId", player.UserId)
			plot.pad:SetAttribute("Owner", player.UserId)
			setSign(plot)
			setDoorLook(plot)
			return
		end
	end
	if announce then
		notify:FireClient(player, `No free {string.lower(tierName(home.tier))} in this server right now`, 4)
	end
end

local function isBlocked(player: Player): boolean
	return player:GetAttribute("Cuffed") ~= nil or CustodyState.isJailed(player)
end

local function isSeated(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.SeatPart ~= nil
end

-- Rent -------------------------------------------------------------------------

local function checkRent(player: Player)
	local home = homeOf(player)
	if home and home.tier == "apartment" and home.rentUntil < os.time() then
		home.tier = ""
		home.rentUntil = 0
		release(player)
		notify:FireClient(player, "Your apartment lease ran out.", 4)
	end
end

-- Remote -----------------------------------------------------------------------

local function nearRealty(player: Player): boolean
	local root = Util.rootOf(player)
	if not root then
		return false
	end
	for _, item in CollectionService:GetTagged("Realty") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) and (item.Position - root.Position).Magnitude <= Housing.BUY_RANGE then
			return true
		end
	end
	return false
end

local function info(player: Player): { [string]: any }
	local home = homeOf(player)
	local tiers = {}
	for _, tier in Housing.list do
		table.insert(tiers, { id = tier.id, name = tier.name, price = tier.price, rentDays = tier.rentDays })
	end
	local guests = {}
	if home then
		for key in home.guests do
			local id = tonumber(key)
			local guest = if id then Players:GetPlayerByUserId(id) else nil
			if guest then
				table.insert(guests, { userId = guest.UserId, name = guest.DisplayName })
			end
		end
	end
	return {
		now = os.time(),
		tiers = tiers,
		nearRealty = nearRealty(player),
		claimed = plotOf[player] ~= nil,
		home = if home
			then {
				tier = home.tier,
				name = if home.tier ~= "" then tierName(home.tier) else "",
				rentUntil = home.rentUntil,
				locked = home.locked,
				spawnAtHome = home.spawnAtHome,
				guests = guests,
			}
			else nil,
	}
end

local function buy(player: Player, tierId: unknown): (boolean, string)
	if typeof(tierId) ~= "string" then
		return false, "Pick a home."
	end
	local tier = Housing.byId[tierId]
	local home = homeOf(player)
	if not tier or not home then
		return false, "Pick a home."
	end
	if isBlocked(player) then
		return false, "Not right now."
	end
	if not nearRealty(player) then
		return false, "Go to the Realty office."
	end
	local rentDays = tier.rentDays
	if not rentDays and home.tier == tier.id then
		return false, `You already own a {string.lower(tier.name)}.`
	end
	if not DataService.takeCash(player, tier.price, "purchase") then
		return false, `You need ${tier.price}.`
	end

	local now = os.time()
	if rentDays then
		-- Renting again while the lease is still running adds to the end of it
		local base = if home.tier == tier.id and home.rentUntil > now then home.rentUntil else now
		home.rentUntil = base + rentDays * Housing.SECONDS_PER_DAY
	else
		home.rentUntil = 0
	end
	home.tier = tier.id
	claim(player, true)
	local message = if rentDays then `Rented an apartment for {rentDays} days.` else `Bought a {string.lower(tier.name)}.`
	notify:FireClient(player, message)
	return true, message
end

local function onInvoke(player: Player, action: unknown, a: unknown, b: unknown): any
	if not RateLimit.allow(player, "Housing", 5) then
		return { ok = false, message = "Slow down." }
	end
	if action == "info" then
		return info(player)
	end
	local home = homeOf(player)
	if not home then
		return { ok = false, message = "Still loading." }
	end

	if action == "buy" then
		if not RateLimit.allow(player, "HousingBuy", 2) then
			return { ok = false, message = "Slow down." }
		end
		local ok, message = buy(player, a)
		return { ok = ok, message = message }
	end

	if home.tier == "" then
		return { ok = false, message = "You don't have a home." }
	end
	if action == "setSpawn" and typeof(a) == "boolean" then
		home.spawnAtHome = a
		return { ok = true }
	elseif action == "lock" and typeof(a) == "boolean" then
		home.locked = a
		local plot = plotOf[player]
		if plot then
			setDoorLook(plot)
		end
		return { ok = true }
	elseif action == "guest" and typeof(a) == "number" and typeof(b) == "boolean" then
		if a ~= a or a <= 0 or a ~= math.floor(a) or a == player.UserId then
			return { ok = false, message = "Invalid player." }
		end
		local key = tostring(a)
		if b then
			if Players:GetPlayerByUserId(a) == nil then
				return { ok = false, message = "They need to be in this server." }
			end
			local count = 0
			for _ in home.guests do
				count += 1
			end
			if count >= Housing.MAX_GUESTS and not home.guests[key] then
				return { ok = false, message = "Guest list is full." }
			end
			home.guests[key] = true
		else
			home.guests[key] = nil
		end
		return { ok = true }
	end
	return { ok = false, message = "Invalid request." }
end

-- Doors and spawning ---------------------------------------------------------------

local function enter(player: Player, plot: Plot)
	local root = Util.rootOf(player)
	if not root or isBlocked(player) or isSeated(player) or (root.Position - plot.door.Position).Magnitude > ENTER_RANGE then
		return
	end
	local owner = plot.owner
	if owner and owner ~= player and not Util.isLaw(player) then
		local home = homeOf(owner)
		if home and home.locked and not isGuest(home, player) then
			notify:FireClient(player, "Locked.")
			return
		end
	end
	(player.Character :: Model):PivotTo(plot.inside.CFrame * CFrame.new(0, 3.5, 0))
end

local function leave(player: Player, plot: Plot)
	local root = Util.rootOf(player)
	if not root or isBlocked(player) or isSeated(player) or (root.Position - plot.inside.Position).Magnitude > 40 then
		return
	end
	(player.Character :: Model):PivotTo(plot.homeSpawn.CFrame * CFrame.new(0, 4, 0))
end

local function addPrompt(parent: BasePart, text: string, callback: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = text
	prompt.ObjectText = "Home"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt.Parent = parent
	prompt.Triggered:Connect(function(player)
		if RateLimit.allow(player, "HousingDoor", 3) then
			callback(player)
		end
	end)
end

local function registerPlot(model: Model)
	local tier = model:GetAttribute("Tier")
	local id = model:GetAttribute("PropertyId")
	local door = model:FindFirstChild("Door")
	local exit = model:FindFirstChild("Exit")
	local homeSpawn = model:FindFirstChild("HomeSpawn")
	local inside = model:FindFirstChild("Inside")
	local pad = model:FindFirstChild("ParkingPad")
	local signPart = model:FindFirstChild("Sign")
	if typeof(tier) ~= "string" or not Housing.byId[tier] or typeof(id) ~= "string"
		or not (door and door:IsA("BasePart")) or not (exit and exit:IsA("BasePart"))
		or not (homeSpawn and homeSpawn:IsA("BasePart")) or not (inside and inside:IsA("BasePart"))
		or not (pad and pad:IsA("BasePart")) then
		warn(`[Housing] Skipping {model:GetFullName()}: needs Tier, PropertyId and parts Door, Exit, HomeSpawn, Inside, ParkingPad`)
		return
	end
	local gui = if signPart then signPart:FindFirstChildOfClass("BillboardGui") else nil
	local label = if gui then gui:FindFirstChildOfClass("TextLabel") else nil
	local plot: Plot = {
		id = id,
		tier = tier,
		model = model,
		door = door,
		homeSpawn = homeSpawn,
		inside = inside,
		pad = pad,
		label = label,
		owner = nil,
	}
	table.insert(plots, plot)
	addPrompt(door, "Enter", function(player)
		enter(player, plot)
	end)
	addPrompt(exit, "Leave", function(player)
		leave(player, plot)
	end)
	releasePlot(plot) -- sets the sign and door to unclaimed
end

local function goHome(player: Player, character: Model)
	task.wait() -- let TeamService / JailService finish placing the character first
	if player.Parent ~= Players or player.Character ~= character then
		return
	end
	local home = homeOf(player)
	local plot = plotOf[player]
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not home or not home.spawnAtHome or not plot or not humanoid or humanoid.Health <= 0 then
		return
	end
	if Util.teamIdOf(player) ~= "Civilian" or isBlocked(player) or DeathService.isWanted(player) then
		return
	end
	character:PivotTo(plot.homeSpawn.CFrame * CFrame.new(0, 4, 0))
end

function HousingService.start()
	for _, model in CollectionService:GetTagged("Property") do
		if model:IsA("Model") then
			registerPlot(model)
		end
	end
	housingRemote.OnServerInvoke = onInvoke

	for _, desk in CollectionService:GetTagged("Realty") do
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Buy or rent a home"
		prompt.ObjectText = "Ocean County Realty"
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.Parent = desk
		prompt.Triggered:Connect(function(player)
			if RateLimit.allow(player, "RealtyPrompt", 2) then
				openMenu:FireClient(player, "Realty")
			end
		end)
	end

	DataService.onLoaded(function(player)
		checkRent(player)
		claim(player, true)
	end)

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character)
			goHome(player, character)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(release)

	task.spawn(function()
		while true do
			task.wait(RENT_CHECK_SECONDS)
			for _, player in Players:GetPlayers() do
				checkRent(player)
			end
		end
	end)
end

return HousingService
