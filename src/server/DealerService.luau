--!strict
-- Vehicle dealer (system 7). One RemoteFunction, Dealer:
--   ("list")                                   -> { ok, cash, atPad, atDealer, last, vehicles = { ... } }
--   ("buy", vehicleId)                         -> { ok, message }   charges the price, must be at Greenville Motors
--   ("buypackage", vehicleId, packageId)       -> { ok, message }   civilian trims, once, same place
--   ("setup", vehicleId, packageId, lights)    -> { ok, message }   saves profile.vehicleSetup
--   ("spawn", vehicleId, packageId?, lights?)  -> { ok, message }   saves the setup if sent, then the normal spawn rules
-- The client never sends prices, ownership or positions. Packages only change looks (Shared/VehiclePackages).
-- A second RemoteFunction, DealerPreview, serves the 3D preview of the real mesh car (DealerPreview module). It never
-- touches money, ownership or the saved setup:
--   ("show", vehicleId, packageId?, lights?)   -> { ok, serial, parts } | { ok = false, retry? }
--   ("close", serial?)                         -> { ok }   removes this player's copy (only that serial if given)
-- Also puts the 0.8 second hold prompts on agency vehicle pads: Select Weapons, and Spawn Vehicle where the
-- station has no fleet officer (FleetService).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local DealerPreview = require(script.Parent.DealerPreview)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)
local VehicleService = require(script.Parent.VehicleService)
local VehiclePackages = require(ReplicatedStorage.Shared.VehiclePackages)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local remotes = ReplicatedStorage.Remotes
local dealerRemote = remotes.Dealer :: RemoteFunction
local openMenu = remotes.OpenMenu :: RemoteEvent

local DealerService = {}

local TOO_FAST = "You are clicking too fast!"
local DEALER_RANGE = 25 -- same reach as the old Greenville Motors desk
local PROMPT_RANGE = 30 -- studs from the pad's middle (the pads are big)
local HOLD_TIME = 0.8

local function fail(message: string): { [string]: any }
	return { ok = false, message = message }
end

local function nearDealer(player: Player): boolean
	local root = Util.rootOf(player)
	if not root then
		return false
	end
	for _, item in CollectionService:GetTagged("Dealership") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) and (item.Position - root.Position).Magnitude < DEALER_RANGE then
			return true
		end
	end
	return false
end

local function ownsVehicle(player: Player, config: Vehicles.VehicleConfig): boolean
	return config.price <= 0 or DataService.ownsVehicle(player, config.id)
end

local function ownsPackage(player: Player, config: Vehicles.VehicleConfig, packageId: string): boolean
	local price = VehiclePackages.price(config, packageId)
	if price == nil then
		return false
	end
	if price <= 0 then
		return true
	end
	local profile = DataService.get(player)
	return profile ~= nil and profile.packages[VehiclePackages.key(config.id, packageId)] == true
end

-- Vehicles this player may see: their team's, and job vehicles only for that job
local function visible(player: Player, config: Vehicles.VehicleConfig): boolean
	local teamId = Util.teamIdOf(player)
	if not teamId or not Vehicles.allowed(config, teamId) then
		return false
	end
	return config.job == nil or player:GetAttribute("Job") == config.job
end

local function configFrom(player: Player, id: unknown): Vehicles.VehicleConfig?
	if typeof(id) ~= "string" then
		return nil
	end
	local config = Vehicles.byId[id]
	if config and visible(player, config) then
		return config
	end
	return nil
end

-- Saves a validated setup. Anything the player can't use falls back to the default.
local function saveSetup(player: Player, config: Vehicles.VehicleConfig, requested: unknown)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local packageId, opts = VehiclePackages.sanitize(config, requested, function(id: string): boolean
		return ownsPackage(player, config, id)
	end)
	local entry: DataService.VehicleSetup = { package = packageId }
	if config.lightbar then
		entry.lights = { grille = opts.grille, side = opts.side, dash = opts.dash }
	end
	-- "last" is whichever setup was saved most recently (the Spawn Vehicle pad prompt reads it)
	;(entry :: any).stamp = os.time()
	profile.vehicleSetup[config.id] = entry
end

-- The vehicle whose setup was saved most recently, out of the ones this player can take out where they stand
local function lastVehicle(player: Player): string?
	local profile = DataService.get(player)
	if not profile then
		return nil
	end
	local best: string? = nil
	local bestStamp = -1
	for id, entry in profile.vehicleSetup do
		local config = Vehicles.byId[id]
		if config and visible(player, config) and ownsVehicle(player, config) and VehicleService.canTakeOut(player, config) then
			local stamp = (entry :: any).stamp
			local value = if typeof(stamp) == "number" then stamp else 0
			if value > bestStamp then
				best, bestStamp = id, value
			end
		end
	end
	return best
end

local function listFor(player: Player): { [string]: any }
	local profile = DataService.get(player)
	if not profile then
		return fail("Your data hasn't loaded yet.")
	end
	local vehicles = {}
	for _, config in Vehicles.list do
		if not visible(player, config) then
			continue
		end
		local packageId, opts = VehiclePackages.sanitize(config, profile.vehicleSetup[config.id], function(id: string): boolean
			return ownsPackage(player, config, id)
		end)
		local packages = {}
		for _, p in VehiclePackages.list(config) do
			table.insert(packages, { id = p.id, name = p.name, price = p.price, blurb = p.blurb, owned = ownsPackage(player, config, p.id) })
		end
		local here, where = VehicleService.canTakeOut(player, config)
		table.insert(vehicles, {
			here = here, -- can be taken out from where the player stands
			where = where, -- if not, why
			id = config.id,
			name = config.name,
			role = config.role,
			price = config.price,
			owned = ownsVehicle(player, config),
			lightbar = config.lightbar,
			packages = packages,
			package = packageId,
			lights = { grille = opts.grille, side = opts.side, dash = opts.dash },
		})
	end
	return {
		ok = true,
		cash = DataService.cash(player),
		usesDesk = VehicleService.usesDesk(player),
		atDealer = nearDealer(player),
		last = lastVehicle(player),
		vehicles = vehicles,
	}
end

local function buyVehicle(player: Player, config: Vehicles.VehicleConfig): { [string]: any }
	if config.price <= 0 then
		return fail("That one is free.")
	end
	if DataService.ownsVehicle(player, config.id) then
		return fail("You already own that.")
	end
	if not nearDealer(player) then
		return fail("Buy it at Greenville Motors.")
	end
	if not DataService.takeCash(player, config.price, "purchase") then
		return fail(`You need ${config.price}.`)
	end
	DataService.giveVehicle(player, config.id)
	return { ok = true, message = `Bought a {config.name}.` }
end

local function buyPackage(player: Player, config: Vehicles.VehicleConfig, packageId: unknown): { [string]: any }
	if typeof(packageId) ~= "string" then
		return fail("Pick a package.")
	end
	local price = VehiclePackages.price(config, packageId)
	if price == nil then
		return fail("That package isn't for this vehicle.")
	end
	if price <= 0 or ownsPackage(player, config, packageId) then
		return fail("You already have that.")
	end
	if not ownsVehicle(player, config) then
		return fail("Buy the vehicle first.")
	end
	if not nearDealer(player) then
		return fail("Buy it at Greenville Motors.")
	end
	local profile = DataService.get(player)
	if not profile or not DataService.takeCash(player, price, "purchase") then
		return fail(`You need ${price}.`)
	end
	profile.packages[VehiclePackages.key(config.id, packageId)] = true
	return { ok = true, message = "Package bought." }
end

local function onInvoke(player: Player, action: unknown, a: unknown, b: unknown, c: unknown): { [string]: any }
	if not RateLimit.allow(player, "Dealer", 8, 4) then
		return fail(TOO_FAST)
	end
	if action == "list" then
		return listFor(player)
	end
	local config = configFrom(player, a)
	if not config then
		return fail("That vehicle isn't available to you.")
	end
	if action == "buy" then
		return buyVehicle(player, config)
	elseif action == "buypackage" then
		return buyPackage(player, config, b)
	elseif action == "setup" or action == "spawn" then
		if not ownsVehicle(player, config) then
			return fail("Buy that vehicle first.")
		end
		if action == "setup" or b ~= nil then
			saveSetup(player, config, { package = b, lights = c })
		end
		if action == "setup" then
			return { ok = true, message = "Saved." }
		end
		if VehicleService.trySpawn(player, config.id) then
			return { ok = true, message = `{config.name} spawned.` }
		end
		return fail("Couldn't spawn it. Check the message on your screen.") -- VehicleService already said why
	end
	return fail("Unknown action.")
end

-- 3D preview ----------------------------------------------------------------------------------

local function onPreview(player: Player, action: unknown, a: unknown, b: unknown, c: unknown): { [string]: any }
	if action == "close" then
		if not RateLimit.allow(player, "DealerPreviewClose", 10, 4) then
			return { ok = false }
		end
		DealerPreview.clear(player, if typeof(a) == "number" then a else nil)
		return { ok = true }
	end
	if action ~= "show" then
		return { ok = false }
	end
	if not RateLimit.allow(player, "DealerPreview", 5, 5) then
		return { ok = false, retry = true } -- the client asks once more a moment later if it still wants this car
	end
	local config = configFrom(player, a) -- same rule as the list: your team's vehicles, job vehicles for that job
	if not config or not config.model then
		return { ok = false }
	end
	local serial, parts = DealerPreview.build(player, config, { package = b, lights = c })
	if not serial then
		return { ok = false } -- no mesh here: the client keeps its stand-in
	end
	return { ok = true, serial = serial, parts = parts }
end

-- Pad prompts ---------------------------------------------------------------------------------

local function isAgencyPad(pad: BasePart): boolean
	local teams = pad:GetAttribute("Teams")
	if typeof(teams) ~= "string" then
		return false
	end
	for id in string.gmatch(teams, "[^,%s]+") do
		if id ~= "Civilian" then
			return true
		end
	end
	return false
end

local function closeEnough(pad: BasePart, player: Player): boolean
	local root = Util.rootOf(player)
	return root ~= nil and (root.Position - pad.Position).Magnitude <= PROMPT_RANGE
end

local function addPrompts(pad: BasePart)
	if pad:FindFirstChild("DealerPrompts") or not isAgencyPad(pad) then
		return
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "DealerPrompts"
	anchor.Position = Vector3.new(0, 1.5, 0)
	anchor.Parent = pad

	local function prompt(text: string, key: Enum.KeyCode, offset: number): ProximityPrompt
		local p = Instance.new("ProximityPrompt")
		p.ActionText = text
		p.ObjectText = "Vehicle pad"
		p.HoldDuration = HOLD_TIME
		p.KeyboardKeyCode = key
		p.RequiresLineOfSight = false
		p.MaxActivationDistance = 20
		p.UIOffset = Vector2.new(0, offset)
		p.Parent = anchor
		return p
	end

	-- Teams with a fleet officer get vehicles from them, not from the pad
	-- Home parking pads (no Teams) don't hand out cars at all
	if pad:GetAttribute("Teams") ~= nil and not VehicleService.padHasDesk(pad) then
		prompt("Spawn Vehicle", Enum.KeyCode.E, 0).Triggered:Connect(function(player)
			if not RateLimit.allow(player, "DealerPrompt", 2, 2) or not closeEnough(pad, player) or not VehicleService.padUsable(pad, player) then
				return
			end
			local vehicleId = lastVehicle(player)
			if vehicleId then
				VehicleService.trySpawn(player, vehicleId)
			else
				openMenu:FireClient(player, "Dealer", "Spawn") -- nothing saved yet: pick a vehicle first
			end
		end)
	end

	prompt("Select Weapons", Enum.KeyCode.Q, 70).Triggered:Connect(function(player)
		if not RateLimit.allow(player, "DealerPrompt", 2, 2) or not closeEnough(pad, player) or not VehicleService.padUsable(pad, player) then
			return
		end
		openMenu:FireClient(player, "Store", pad) -- the store's client listens for this
	end)
end

function DealerService.start()
	dealerRemote.OnServerInvoke = onInvoke
	-- Normally declared in default.project.json next to Dealer; made here if that line isn't there yet
	local previewRemote: RemoteFunction = (remotes:FindFirstChild("DealerPreview") :: RemoteFunction?) or Instance.new("RemoteFunction")
	previewRemote.Name = "DealerPreview"
	previewRemote.Parent = remotes
	previewRemote.OnServerInvoke = onPreview
	Players.PlayerRemoving:Connect(DealerPreview.forget)
	local function consider(item: Instance)
		if item:IsA("BasePart") then
			task.defer(addPrompts, item) -- the Teams attribute is set around the time the tag is
		end
	end
	CollectionService:GetInstanceAddedSignal("VehicleSpawn"):Connect(consider)
	for _, pad in CollectionService:GetTagged("VehicleSpawn") do
		consider(pad)
	end
end

return DealerService
