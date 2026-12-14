--!strict
-- Weapon and equipment store (system 8). One remote, Store (RemoteFunction):
--   Store:InvokeServer("list")        -> { items = { Entry }, cash, near, law }
--   Store:InvokeServer("buy", id)     -> { ok, message }   costs money (firearms, spike strips, ...)
--   Store:InvokeServer("take", id)    -> { ok, message }   free items, or a once-bought item you don't have on you
-- The client never sends a price. Everything is checked here: team, distance to a counter, price, ownership, duplicates.
--
-- Counters: parts tagged "GunStore" (civilians) and "Armory" (police). If the map has no Armory at all, police can
-- use the store at their own team spawn instead. Each counter gets an "Open store" prompt the client listens for.
-- profile.gear holds the "once" items (bought and kept). Everything else lives in the backpack and is lost on death;
-- civilians' guns also go on arrest (JailService clears the backpack).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local EquipmentService = require(script.Parent.EquipmentService)
local RateLimit = require(script.Parent.RateLimit)
local WeaponService = require(script.Parent.WeaponService)
local StoreItems = require(ReplicatedStorage.Shared.StoreItems)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local SPAWN_STORE_RANGE = 30 -- studs from a team's spawn pad, for teams with no armory in the map
local PAD_STORE_RANGE = 20 -- studs from a vehicle pad

local storeRemote = ReplicatedStorage.Remotes.Store :: RemoteFunction

export type Entry = {
	id: string,
	price: number,
	state: string, -- "buy" | "take" | "owned"
	can: boolean,
	reason: string?,
}

local StoreService = {}

local isLaw = Util.isLaw
local padCache: { [string]: { BasePart } } = {}
local padCacheAt = -1000

local function money(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return "$" .. formatted
end

-- Spawn pads of this team's color (cached: a full workspace walk is not something to do per click)
local function padsFor(teamId: string): { BasePart }
	local t = os.clock()
	if t - padCacheAt > 20 then
		padCacheAt = t
		padCache = {}
		for _, d in workspace:GetDescendants() do
			if d:IsA("SpawnLocation") and not d.Neutral then
				local list = padCache[d.TeamColor.Name]
				if not list then
					list = {}
					padCache[d.TeamColor.Name] = list
				end
				table.insert(list, d)
			end
		end
	end
	local config = TeamConfig.byId[teamId]
	return if config then padCache[config.color.Name] or {} else {}
end

local function within(part: BasePart, position: Vector3, range: number): boolean
	local reach = range + math.max(part.Size.X, part.Size.Z) / 2
	return (part.Position - position).Magnitude <= reach
end

-- Teams = "GPD,OCSO" on a part limits it to those teams. No attribute means everyone
local function forTeam(part: Instance, teamId: string): boolean
	local teams = part:GetAttribute("Teams")
	return typeof(teams) ~= "string" or table.find(string.split(teams, ","), teamId) ~= nil
end

local function atCounter(player: Player): boolean
	local root = Util.rootOf(player)
	local teamId = Util.teamIdOf(player)
	if not root or not teamId then
		return false
	end
	local law = isLaw(player)
	local hasOwn = false
	for _, counter in CollectionService:GetTagged(if law then "Armory" else "GunStore") do
		if counter:IsA("BasePart") and counter:IsDescendantOf(workspace) and (not law or forTeam(counter, teamId)) then
			hasOwn = true
			if within(counter, root.Position, StoreItems.BUY_RANGE) then
				return true
			end
		end
	end
	if not law then
		return false
	end
	-- "Select Weapons" on their own vehicle pads
	for _, pad in CollectionService:GetTagged("VehicleSpawn") do
		if pad:IsA("BasePart") and pad:GetAttribute("Teams") ~= nil and forTeam(pad, teamId) and within(pad, root.Position, PAD_STORE_RANGE) then
			return true
		end
	end
	if not hasOwn then
		for _, pad in padsFor(teamId) do
			if within(pad, root.Position, SPAWN_STORE_RANGE) then
				return true
			end
		end
	end
	return false
end

local function holds(player: Player, itemId: string): boolean
	local containers: { Instance } = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, child in container:GetChildren() do
			if child:GetAttribute("ItemId") == itemId then
				return true
			end
		end
	end
	return false
end

local function canUseStore(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil
		and humanoid.Health > 0
		and not (player:GetAttribute("Cuffed") or player:GetAttribute("Downed") or player:GetAttribute("Surrendered") or CustodyState.isJailed(player))
end

local function entryFor(player: Player, item: StoreItems.Item, law: boolean, near: boolean, cash: number, gear: { [string]: boolean }): Entry
	local price, rule = StoreItems.priceFor(item, law)
	local have = holds(player, item.id)
	local state, can, reason = "buy", true, nil :: string?
	if rule == "free" then
		state = if have then "owned" else "take"
		if have then
			can, reason = false, "You already have one."
		end
	elseif rule == "once" and gear[item.id] then
		state = if have then "owned" else "take"
		if have then
			can, reason = false, "You own this and have it on you."
		end
	elseif have then
		state, can, reason = "owned", false, "You're already carrying one."
	elseif cash < price then
		can, reason = false, `You need {money(price - cash)} more.`
	end
	if can and not near then
		can, reason = false, if law then "Go to the armory counter." else "Go to the gun counter."
	end
	return { id = item.id, price = price, state = state, can = can, reason = reason }
end

local function list(player: Player): { [string]: any }
	local law = isLaw(player)
	local profile = DataService.get(player)
	local near = atCounter(player)
	local cash = if profile then profile.cash else 0
	local entries: { Entry } = {}
	for _, item in StoreItems.list do
		if StoreItems.visibleTo(item, law) then
			table.insert(entries, entryFor(player, item, law, near, cash, if profile then profile.gear else {}))
		end
	end
	return { items = entries, cash = cash, near = near, law = law }
end

local function give(player: Player, item: StoreItems.Item): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	local tool = if item.kind == "gun" then WeaponService.makeTool(item.id) else EquipmentService.makeTool(item.id)
	if not backpack or not tool then
		return false
	end
	tool.Parent = backpack
	return true
end

-- mode "buy" charges; "take" is free items and once-bought items you already own
local function transact(player: Player, mode: string, itemId: unknown): { ok: boolean, message: string }
	local item = if typeof(itemId) == "string" then StoreItems.byId[itemId] else nil
	local profile = DataService.get(player)
	if not item or not profile or not DataService.isLoaded(player) then
		return { ok = false, message = "That isn't for sale." }
	end
	local law = isLaw(player)
	if not StoreItems.visibleTo(item, law) then
		return { ok = false, message = "That isn't for sale." }
	end
	if not canUseStore(player) then
		return { ok = false, message = "You can't shop right now." }
	end
	if not atCounter(player) then
		return { ok = false, message = if law then "Go to the armory counter." else "Go to the gun counter." }
	end
	local price, rule = StoreItems.priceFor(item, law)
	if holds(player, item.id) then
		return { ok = false, message = "You're already carrying one." }
	end

	if mode == "take" then
		if rule == "free" or (rule == "once" and profile.gear[item.id] == true) then
			if give(player, item) then
				return { ok = true, message = `Took {item.name}.` }
			end
		end
		return { ok = false, message = "You can't take that." }
	end

	-- buy
	if rule == "free" or (rule == "once" and profile.gear[item.id] == true) then
		return { ok = false, message = "You don't need to buy that." }
	end
	if not DataService.takeCash(player, price, "purchase") then
		return { ok = false, message = `You need {money(price)}.` }
	end
	if rule == "once" then
		profile.gear[item.id] = true
	end
	if not give(player, item) then
		DataService.addCash(player, price, "purchase refund")
		if rule == "once" then
			profile.gear[item.id] = nil
		end
		return { ok = false, message = "Couldn't hand that over. You were refunded." }
	end
	local note = if rule == "once" then " It's yours for good." elseif rule == "life" and not law then " You lose it if you die or get arrested." else " You lose it if you die."
	return { ok = true, message = `Bought {item.name} for {money(price)}.{note}` }
end

local function onInvoke(player: Player, action: unknown, itemId: unknown): any
	if not RateLimit.allow(player, "Store", 4, 1) then
		return { ok = false, message = "Slow down." }
	end
	if action == "list" then
		return list(player)
	elseif action == "buy" or action == "take" then
		return transact(player, action :: string, itemId)
	end
	return { ok = false, message = "Unknown request." }
end

local function addPrompt(part: BasePart, text: string)
	if part:GetAttribute("StoreCounter") then
		return
	end
	part:SetAttribute("StoreCounter", true)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "StorePrompt"
	prompt.ActionText = "Open store"
	prompt.ObjectText = text
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.MaxActivationDistance = StoreItems.BUY_RANGE
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("StorePrompt", true)
	prompt.Parent = part
end

function StoreService.start()
	storeRemote.OnServerInvoke = onInvoke

	for _, counter in CollectionService:GetTagged("GunStore") do
		if counter:IsA("BasePart") then
			addPrompt(counter, "Carolina Arms")
		end
	end
	CollectionService:GetInstanceAddedSignal("GunStore"):Connect(function(counter)
		if counter:IsA("BasePart") then
			addPrompt(counter, "Carolina Arms")
		end
	end)
	for _, counter in CollectionService:GetTagged("Armory") do
		if counter:IsA("BasePart") then
			addPrompt(counter, "Armory")
		end
	end
	CollectionService:GetInstanceAddedSignal("Armory"):Connect(function(counter)
		if counter:IsA("BasePart") then
			addPrompt(counter, "Armory")
		end
	end)

	-- Police with no armory of their own (SBI, or a map without any) get the store at their team spawn pads (they spawn after this runs, so look later)
	task.delay(5, function()
		for _, config in TeamConfig.list do
			local covered = false
			for _, counter in CollectionService:GetTagged("Armory") do
				covered = covered or forTeam(counter, config.id)
			end
			if config.isLaw and not covered then
				for _, pad in padsFor(config.id) do
					addPrompt(pad, config.shortName .. " armory")
				end
			end
		end
	end)
end

return StoreService
