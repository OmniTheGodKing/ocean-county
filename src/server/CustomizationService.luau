--!strict
-- Mod Shop (blueprint 9.3 / 11): paint, wheels and custom plates for civilian cars.
-- One RemoteFunction, Customize:
--   ("get")                          -> { ok, cash, nearShop, vehicles = { {id, name, paint, wheels, plate} } }
--   ("paint", vehicleId, paintId)    -> { ok, message }
--   ("wheels", vehicleId, wheelId)   -> { ok, message }
--   ("plate", vehicleId, text)       -> { ok, message }
-- The server checks ownership, distance to a ModShop spot, and takes the cash all-or-nothing.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Customization = require(ReplicatedStorage.Shared.Customization)
local DataService = require(script.Parent.DataService)
local PlateRegistry = require(script.Parent.PlateRegistry)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)
local VehicleService = require(script.Parent.VehicleService)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local remotes = ReplicatedStorage.Remotes
local customizeRemote = remotes.Customize :: RemoteFunction
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local CustomizationService = {}

local busy: { [Player]: boolean } = {} -- a plate purchase is waiting on the text filter or the plate registry

local function fail(message: string): { [string]: any }
	return { ok = false, message = message }
end

local function nearShop(player: Player): boolean
	local root = Util.rootOf(player)
	if not root then
		return false
	end
	for _, item in CollectionService:GetTagged("ModShop") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) and (item.Position - root.Position).Magnitude <= Customization.SHOP_RANGE then
			return true
		end
	end
	return false
end

local function canModify(player: Player, config: Vehicles.VehicleConfig): boolean
	return Vehicles.customizable(config) and (config.price == 0 or DataService.ownsVehicle(player, config.id))
end

local function listVehicles(player: Player): { any }
	local result = {}
	for _, config in Vehicles.list do
		if canModify(player, config) then
			local mods = DataService.getVehicleMods(player, config.id)
			table.insert(result, {
				id = config.id,
				name = config.name,
				paint = mods.paint or "factory",
				wheels = mods.wheels or "stock",
				plate = mods.plate or "",
			})
		end
	end
	return result
end

local function info(player: Player): { [string]: any }
	return { ok = true, cash = DataService.cash(player), nearShop = nearShop(player), vehicles = listVehicles(player) }
end

-- Shared checks for every purchase. Returns the vehicle config or an error reply.
local function checkAccess(player: Player, vehicleId: unknown): (Vehicles.VehicleConfig?, { [string]: any }?)
	if typeof(vehicleId) ~= "string" then
		return nil, fail("Pick a vehicle.")
	end
	local config = Vehicles.byId[vehicleId]
	if not config or not canModify(player, config) then
		return nil, fail("You can't modify that vehicle.")
	end
	if not DataService.isLoaded(player) then
		return nil, fail("Still loading.")
	end
	if not nearShop(player) then
		return nil, fail("Go to the Mod Shop at Greenville Auto Repair.")
	end
	return config, nil
end

local function charge(player: Player, price: number): boolean
	return DataService.takeCash(player, price, "purchase")
end

local function done(player: Player, config: Vehicles.VehicleConfig, message: string): { [string]: any }
	VehicleService.refreshMods(player, config.id)
	notify:FireClient(player, message)
	return { ok = true, message = message }
end

local function buyPaint(player: Player, vehicleId: unknown, paintId: unknown): { [string]: any }
	local config, err = checkAccess(player, vehicleId)
	if not config then
		return err :: { [string]: any }
	end
	if typeof(paintId) ~= "string" or not Customization.paintById[paintId] then
		return fail("Unknown paint.")
	end
	local mods = DataService.getVehicleMods(player, config.id)
	if (mods.paint or "factory") == paintId then
		return { ok = true, message = "Already that color." }
	end
	local price = Customization.PRICES.paint
	if not charge(player, price) then
		return fail(`You need ${price}.`)
	end
	DataService.setVehicleMod(player, config.id, "paint", if paintId == "factory" then nil else paintId)
	return done(player, config, `Painted your {config.name} {Customization.paintById[paintId].name}.`)
end

local function buyWheels(player: Player, vehicleId: unknown, wheelId: unknown): { [string]: any }
	local config, err = checkAccess(player, vehicleId)
	if not config then
		return err :: { [string]: any }
	end
	if typeof(wheelId) ~= "string" or not Customization.wheelById[wheelId] then
		return fail("Unknown wheels.")
	end
	local mods = DataService.getVehicleMods(player, config.id)
	if (mods.wheels or "stock") == wheelId then
		return { ok = true, message = "Already on those wheels." }
	end
	local price = Customization.PRICES.wheels
	if not charge(player, price) then
		return fail(`You need ${price}.`)
	end
	DataService.setVehicleMod(player, config.id, "wheels", if wheelId == "stock" then nil else wheelId)
	return done(player, config, `Fitted {Customization.wheelById[wheelId].name} wheels on your {config.name}.`)
end

-- Runs the text through Roblox's filter. True only if nothing was changed.
local function plateIsClean(player: Player, text: string): boolean
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return ok and typeof(result) == "string" and result == text
end

-- True if another of this player's own vehicles already wears this plate
local function wornOnOtherVehicle(player: Player, plate: string, vehicleId: string): boolean
	local profile = DataService.get(player)
	if not profile then
		return false
	end
	local key = PlateRegistry.keyFor(plate)
	for _, record in profile.vehicleRecords do
		local worn = record.mods.plate
		if record.type ~= vehicleId and worn ~= nil and PlateRegistry.keyFor(worn) == key then
			return true
		end
	end
	return false
end

-- Order: filter, claim the plate worldwide, charge, save. Everything after a yield is checked again.
-- A claim made here is released if anything after it fails. Runs with busy[player] set.
local function purchasePlate(player: Player, config: Vehicles.VehicleConfig, plate: string, price: number): { [string]: any }
	-- Re-checks everything that could have changed while we waited. Returns an error reply, or nil if fine.
	local function stale(): { [string]: any }?
		if player.Parent ~= Players or not DataService.isLoaded(player) then
			return fail("Cancelled.")
		end
		if not canModify(player, config) then
			return fail("You can't modify that vehicle.")
		end
		if not nearShop(player) then
			return fail("Go to the Mod Shop at Greenville Auto Repair.")
		end
		if DataService.getVehicleMods(player, config.id).plate == plate then
			return { ok = true, message = "That's already your plate." }
		end
		local spawned = VehicleService.ownedBy(player)
		local mine = if spawned and spawned:GetAttribute("VehicleId") == config.id then spawned else nil
		if VehicleService.plateTaken(plate, mine) then
			return fail("That plate is in use right now. Try another.")
		end
		if DataService.cash(player) < price then
			return fail(`You need ${price}.`)
		end
		return nil
	end

	local clean = plateIsClean(player, plate)
	local problem = stale()
	if problem then
		return problem
	end
	if not clean then
		return fail("That plate isn't allowed.")
	end

	local userId = player.UserId
	local claim = PlateRegistry.claim(plate, userId)
	if claim == "error" then
		return fail("Plate registry is unavailable right now, so nothing was charged. Try again in a minute.")
	elseif claim == "taken" then
		return fail("That plate is already registered to another driver. Try another.")
	end
	local newClaim = claim == "claimed" -- "owned" was ours before this purchase: don't undo it on failure
	local function undo()
		if newClaim then
			PlateRegistry.release(plate, userId) -- waits: still busy, so a quick re-buy can't race it
		end
	end

	problem = stale()
	if problem then
		undo()
		return problem
	end
	local oldPlate = DataService.getVehicleMods(player, config.id).plate
	if not charge(player, price) then
		undo()
		return fail(`You need ${price}.`)
	end
	local saved = pcall(function()
		DataService.setVehicleMod(player, config.id, "plate", plate)
	end)
	if not saved then
		DataService.addCash(player, price, "refund")
		undo()
		return fail("Couldn't save the plate. You weren't charged.")
	end
	if oldPlate and PlateRegistry.keyFor(oldPlate) ~= PlateRegistry.keyFor(plate) then
		PlateRegistry.release(oldPlate, userId) -- only removes a key this player holds; waits, so a quick re-buy can't race it
	end
	return done(player, config, `Your {config.name} now wears plate {plate}.`)
end

local function buyPlate(player: Player, vehicleId: unknown, text: unknown): { [string]: any }
	local config, err = checkAccess(player, vehicleId)
	if not config then
		return err :: { [string]: any }
	end
	if typeof(text) ~= "string" or #text > 40 then
		return fail("Enter a plate.")
	end
	local plate, reason = Customization.checkPlate(text)
	if not plate then
		return fail(reason or "Bad plate.")
	end
	local mods = DataService.getVehicleMods(player, config.id)
	if mods.plate == plate then
		return { ok = true, message = "That's already your plate." } -- keeping your own plate is free
	end
	if wornOnOtherVehicle(player, plate, config.id) then
		return fail("Another one of your vehicles already wears that plate.")
	end
	local spawned = VehicleService.ownedBy(player)
	local mine = if spawned and spawned:GetAttribute("VehicleId") == config.id then spawned else nil
	if VehicleService.plateTaken(plate, mine) then
		return fail("That plate is in use right now. Try another.")
	end
	local price = Customization.PRICES.plate
	if DataService.cash(player) < price then
		return fail(`You need ${price}.`)
	end

	busy[player] = true -- set before the first yield; onInvoke refuses everything else until it clears
	local ok, result = pcall(purchasePlate, player, config, plate, price)
	busy[player] = nil
	if not ok then
		warn(`[CustomizationService] plate purchase errored: {result}`)
		return fail("Something went wrong. Try again.")
	end
	return result
end

local function onInvoke(player: Player, action: unknown, vehicleId: unknown, value: unknown): any
	if not RateLimit.allow(player, "Customize", 5) then
		return fail("Slow down.")
	end
	if action == "get" then
		return info(player)
	end
	if action ~= "paint" and action ~= "wheels" and action ~= "plate" then
		return fail("Unknown action.")
	end
	if not RateLimit.allow(player, "CustomizeBuy", 2) then
		return fail("Slow down.")
	end
	if busy[player] then
		return fail("One thing at a time.")
	end
	if action == "paint" then
		return buyPaint(player, vehicleId, value)
	elseif action == "wheels" then
		return buyWheels(player, vehicleId, value)
	end
	return buyPlate(player, vehicleId, value)
end

-- Saved custom plates bought before the registry existed: claim them quietly.
-- Never blocks anything and never takes a plate away; if someone else holds it, nothing changes.
local function backfillClaims(player: Player, profile: DataService.Profile)
	local plates: { string } = {}
	for _, record in profile.vehicleRecords do
		if record.mods.plate ~= nil then
			table.insert(plates, record.mods.plate)
		end
	end
	for _, plate in plates do
		if player.Parent ~= Players then
			return
		end
		local ok, result = pcall(PlateRegistry.claim, plate, player.UserId)
		if ok and result == "taken" then
			warn(`[CustomizationService] {player.Name}'s saved plate {plate} is registered to another player; left as is`)
		end
	end
end

function CustomizationService.start()
	customizeRemote.OnServerInvoke = onInvoke
	DataService.onLoaded(backfillClaims)

	for _, spot in CollectionService:GetTagged("ModShop") do
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Customize vehicle"
		prompt.ObjectText = "Mod Shop"
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.Parent = spot
		prompt.Triggered:Connect(function(player)
			openMenu:FireClient(player, "ModShop")
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
end

return CustomizationService
