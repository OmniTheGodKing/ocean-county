--!strict
-- Car keys: an owner lends their spawned personal car to other players for the rest of the session.
-- Nothing is saved. Keys end when the owner revokes, the car despawns (owner left, new spawn, team change,
-- impound, tow), or the holder leaves.
--
--   grant(owner, holder, model)   -> boolean, string?   (reason on failure)
--   revoke(owner, holder, model)  -> boolean
--   holders(model)                -> { Player }
--   hasKey(player, model)         -> boolean
--
-- Require direction: KeyService requires VehicleService; VehicleService never requires KeyService. It exposes a
-- `hasKey` hook that KeyService.start() fills in, and canDrive calls it (same pattern as VehicleService.isEscorted).
-- Rules: personal cars only (a record id exists), so agency and job vehicles can't be lent. Owners always drive.
-- Keys only open the driver seat; every enforcement path (camera fines to the registered owner, citations and
-- observed speeding to the seated driver) is untouched.
--
-- State for the V menu and phone goes to the involved players over CarKeys ("state", { mine, borrowed }).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local RateLimit = require(script.Parent.RateLimit)
local VehicleService = require(script.Parent.VehicleService)

local remotes = ReplicatedStorage.Remotes
local carKeys = remotes.CarKeys :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local MAX_HOLDERS = 3

local KeyService = {}

-- model -> holder userId -> holder
local keys: { [Model]: { [number]: Player } } = {}
local watching: { [Model]: boolean } = InstanceMap() :: any

local function carLabel(model: Model): string
	local plate = model:GetAttribute("Plate")
	return `{model.Name} ({if typeof(plate) == "string" then plate else "no plate"})`
end

local function ownerName(model: Model): string
	local owner = VehicleService.ownerOf(model)
	return if owner then owner.DisplayName else "Someone"
end

function KeyService.holders(model: Model): { Player }
	local list = {}
	local set = keys[model]
	if set then
		for _, holder in set do
			if holder.Parent == Players then
				table.insert(list, holder)
			end
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

function KeyService.hasKey(player: Player, model: Model): boolean
	local set = keys[model]
	return set ~= nil and set[player.UserId] == player and model:GetAttribute("Police") ~= true
end

-- Sends one player their lent-out car (if any) and the cars lent to them
local function pushState(player: Player)
	if player.Parent ~= Players then
		return
	end
	local mine: { any } = {}
	local car = VehicleService.ownedBy(player)
	if car and car.Parent and keys[car] then
		for _, holder in KeyService.holders(car) do
			table.insert(mine, { userId = holder.UserId, name = holder.DisplayName })
		end
	end
	local borrowed: { any } = {}
	for model, set in keys do
		if set[player.UserId] == player and model.Parent then
			table.insert(borrowed, { name = model.Name, plate = model:GetAttribute("Plate"), owner = ownerName(model) })
		end
	end
	carKeys:FireClient(player, "state", { mine = mine, borrowed = borrowed })
end

local function pushAll(model: Model)
	local owner = VehicleService.ownerOf(model)
	if owner then
		pushState(owner)
	end
	for _, holder in KeyService.holders(model) do
		pushState(holder)
	end
end

-- Takes a holder out of the driver seat if they're driving this car
local function ejectDriver(holder: Player, model: Model)
	local character = holder.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if humanoid and seat and seat:IsA("VehicleSeat") and seat:IsDescendantOf(model) then
		humanoid.Sit = false
	end
end

local function dropAll(model: Model, why: string)
	local set = keys[model]
	if not set then
		return
	end
	keys[model] = nil
	for _, holder in set do
		if holder.Parent == Players then
			notify:FireClient(holder, `Your keys to {carLabel(model)} are gone: {why}.`, 5)
			pushState(holder)
		end
	end
	local owner = VehicleService.ownerOf(model)
	if owner then
		pushState(owner)
	end
end

local function watch(model: Model)
	if watching[model] then
		return
	end
	watching[model] = true
	model.Destroying:Connect(function()
		dropAll(model, "the car was put away")
	end)
end

function KeyService.grant(owner: Player, holder: Player, model: Model): (boolean, string?)
	if owner == holder then
		return false, "You already have your own keys."
	end
	if holder.Parent ~= Players or owner.Parent ~= Players then
		return false, "That player isn't here."
	end
	if VehicleService.ownedBy(owner) ~= model or not model.Parent then
		return false, "Spawn your car first."
	end
	if VehicleService.recordIdOf(model) == nil or model:GetAttribute("Police") == true then
		return false, "Only your personal car can be lent."
	end
	local set = keys[model]
	if set and set[holder.UserId] then
		return false, `{holder.DisplayName} already has keys.`
	end
	local count = 0
	if set then
		for _ in set do
			count += 1
		end
	end
	if count >= MAX_HOLDERS then
		return false, `Max {MAX_HOLDERS} key holders. Revoke one first.`
	end
	if not set then
		set = {}
		keys[model] = set
	end
	(set :: { [number]: Player })[holder.UserId] = holder
	watch(model)
	notify:FireClient(holder, `{owner.DisplayName} lent you their {carLabel(model)}.`, 6)
	pushAll(model)
	return true, nil
end

function KeyService.revoke(owner: Player, holder: Player, model: Model): boolean
	if VehicleService.ownedBy(owner) ~= model then
		return false
	end
	local set = keys[model]
	if not set or not set[holder.UserId] then
		return false
	end
	set[holder.UserId] = nil
	if next(set) == nil then
		keys[model] = nil
	end
	ejectDriver(holder, model)
	if holder.Parent == Players then
		notify:FireClient(holder, `{owner.DisplayName} took back the keys to their {carLabel(model)}.`, 5)
		pushState(holder)
	end
	pushState(owner)
	return true
end

local function onHolderLeft(player: Player)
	for model, set in keys do
		if set[player.UserId] == player then
			set[player.UserId] = nil
			if next(set) == nil then
				keys[model] = nil
			end
			local owner = VehicleService.ownerOf(model)
			if owner then
				notify:FireClient(owner, `{player.DisplayName} left, so their keys to your {carLabel(model)} are gone.`, 5)
				pushState(owner)
			end
		end
	end
end

local function findPlayer(userId: unknown): Player?
	if typeof(userId) ~= "number" then
		return nil
	end
	return Players:GetPlayerByUserId(userId)
end

function KeyService.start()
	VehicleService.hasKey = KeyService.hasKey

	Players.PlayerRemoving:Connect(onHolderLeft)

	carKeys.OnServerEvent:Connect(function(player: Player, action: unknown, target: unknown)
		if not RateLimit.allow(player, "CarKeys", 4, 2) then
			return
		end
		if action == "sync" then
			pushState(player)
			return
		end
		local model = VehicleService.ownedBy(player)
		if action == "grant" then
			-- target: a UserId (picked from a list) or a name / display name typed in
			local holder: Player? = findPlayer(target)
			if not holder and typeof(target) == "string" and #(target :: string) >= 2 and #(target :: string) <= 40 then
				local wanted = string.lower(target :: string)
				for _, p in Players:GetPlayers() do
					if string.lower(p.Name) == wanted or string.lower(p.DisplayName) == wanted then
						holder = p
						break
					end
				end
			end
			if not holder then
				notify:FireClient(player, "Couldn't find that player.")
				return
			end
			if not model then
				notify:FireClient(player, "Spawn your car first.")
				return
			end
			local ok, reason = KeyService.grant(player, holder, model)
			if ok then
				notify:FireClient(player, `Lent your {carLabel(model)} to {holder.DisplayName}.`)
			else
				notify:FireClient(player, reason or "Couldn't give keys.")
			end
		elseif action == "revoke" then
			local holder = findPlayer(target)
			if not holder or not model then
				return
			end
			if KeyService.revoke(player, holder, model) then
				notify:FireClient(player, `Took back {holder.DisplayName}'s keys.`)
			end
		end
	end)

	local function onPlayerAdded(player: Player)
		task.delay(4, pushState, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return KeyService
