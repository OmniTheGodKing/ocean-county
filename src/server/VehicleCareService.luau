--!strict
-- Money sinks for personal civilian cars (blueprint 11.4): fuel, crash damage, repairs.
-- Only models with a Fuel attribute take part (VehicleService sets it on civilian personal cars;
-- agency and job vehicles don't have it, so they're exempt).
--
-- Model attributes:
--   Fuel (0-100)    drains with distance while someone drives
--   Health (0-100)  drops on sudden speed loss (crashes)
--   Limp (bool)     Health < 35: VehicleController caps speed at LIMP_SPEED_MULT of MaxSpeed
--   Disabled (bool) Fuel 0 or Health 0: VehicleController ignores throttle
--   GraceUntil      os.clock() time before which speed drops don't count (teleports)
-- Tags: FuelPump (prompt "Refuel"), RepairBay (prompt "Repair").
-- Crash damage only changes the car's own Health. It never touches players or other cars.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local RateLimit = require(script.Parent.RateLimit)
local VehicleService = require(script.Parent.VehicleService)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local VehicleCareService = {}

local SAMPLE_INTERVAL = 0.25 -- seconds between speed samples
local FUEL_EVERY = 4 -- samples per fuel update (1s)
-- 100 -> 0 in about 25 minutes at ~60 studs/s: 100 / (25 * 60 * 60) per stud
local FUEL_PER_STUD = 100 / 90000
local MAX_STEP = 300 -- a bigger jump than this in one second is a teleport, not driving
local CRASH_DROP = 45 -- studs/s lost in one sample before it counts as a crash
local CRASH_SCALE = 0.8
local CRASH_CAP = 40
local LIMP_BELOW = 35
local LOW_FUEL = 15
local PUMP_RANGE = 20 * Vehicles.SCALE -- your car (center) must be this close to the pump / repair bay; bigger cars, longer reach
local PROMPT_RANGE = 14

type Tracked = {
	lastSpeed: number,
	lastPos: Vector3,
	tick: number,
	wasLow: boolean,
	wasLimp: boolean,
	wasDisabled: boolean,
}

local tracked: { [Model]: Tracked } = {}

local function driverOf(model: Model): Player?
	local seat = model:FindFirstChild("DriverSeat")
	if seat and seat:IsA("VehicleSeat") and seat.Occupant then
		local character = seat.Occupant.Parent
		return if character then Players:GetPlayerFromCharacter(character) else nil
	end
	return nil
end

local function number(model: Model, name: string, default: number): number
	local value = model:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

-- Smoke on the hood: light under LIMP_BELOW health, heavy at 0
local function setSmoke(model: Model, level: number)
	local chassis = model.PrimaryPart
	if not chassis then
		return
	end
	local smoke = chassis:FindFirstChild("DamageSmoke")
	if level <= 0 then
		if smoke then
			smoke:Destroy()
		end
		return
	end
	if not smoke then
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "DamageSmoke"
		emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
		emitter.Lifetime = NumberRange.new(1.2, 2.2)
		emitter.Speed = NumberRange.new(4, 8)
		emitter.SpreadAngle = Vector2.new(15, 15)
		emitter.Acceleration = Vector3.new(0, 4, 0)
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 4) })
		emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Parent = chassis
		smoke = emitter
	end
	local emitter = smoke :: ParticleEmitter
	if level >= 2 then
		emitter.Rate = 30
		emitter.Color = ColorSequence.new(Color3.fromRGB(25, 25, 25))
	else
		emitter.Rate = 8
		emitter.Color = ColorSequence.new(Color3.fromRGB(150, 150, 150))
	end
end

-- Recomputes Limp / Disabled / smoke from Fuel and Health, and tells the driver on changes
local function refresh(model: Model)
	local info = tracked[model]
	if not info then
		return
	end
	local fuel = number(model, "Fuel", 100)
	local health = number(model, "Health", 100)
	local limp = health > 0 and health < LIMP_BELOW
	local disabled = health <= 0 or fuel <= 0
	local low = fuel > 0 and fuel < LOW_FUEL
	model:SetAttribute("Limp", limp)
	model:SetAttribute("Disabled", disabled)
	setSmoke(model, if health <= 0 then 2 elseif limp then 1 else 0)

	local driver = driverOf(model)
	if driver then
		if disabled and not info.wasDisabled then
			notify:FireClient(driver, if health <= 0 then "Your car is wrecked. Get a recovery or repair." else "Out of fuel. Get a refill or recovery.")
		elseif limp and not info.wasLimp then
			notify:FireClient(driver, "Your car is damaged: limp mode. Repair it at Greenville Auto Repair.")
		elseif low and not info.wasLow then
			notify:FireClient(driver, "Low fuel. Find a pump.")
		end
	end
	info.wasLimp = limp
	info.wasDisabled = disabled
	info.wasLow = low
end

local function track(model: Instance)
	if not model:IsA("Model") or tracked[model] or typeof(model:GetAttribute("Fuel")) ~= "number" then
		return
	end
	local chassis = model.PrimaryPart
	if not chassis then
		return
	end
	tracked[model] = {
		lastSpeed = 0,
		lastPos = chassis.Position,
		tick = 0,
		wasLow = false,
		wasLimp = false,
		wasDisabled = false,
	}
	model:GetAttributeChangedSignal("Fuel"):Connect(function()
		refresh(model)
	end)
	model:GetAttributeChangedSignal("Health"):Connect(function()
		refresh(model)
	end)
	refresh(model)
end

local function step(model: Model, info: Tracked)
	local chassis = model.PrimaryPart
	if not chassis or not model.Parent then
		tracked[model] = nil
		return
	end

	-- Crash: speed lost in one sample
	local speed = chassis.AssemblyLinearVelocity.Magnitude
	local grace = model:GetAttribute("GraceUntil")
	local inGrace = typeof(grace) == "number" and os.clock() < grace
	local drop = info.lastSpeed - speed
	info.lastSpeed = speed
	if not inGrace and drop > CRASH_DROP then
		local damage = math.min(CRASH_CAP, (drop - CRASH_DROP) * CRASH_SCALE)
		local health = number(model, "Health", 100)
		if damage > 0 and health > 0 then
			model:SetAttribute("Health", math.max(0, math.floor((health - damage) * 10 + 0.5) / 10))
		end
	end

	-- Fuel: distance driven, sampled once a second while someone is in the driver seat
	info.tick += 1
	if info.tick >= FUEL_EVERY then
		info.tick = 0
		local pos = chassis.Position
		local moved = (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(info.lastPos.X, 0, info.lastPos.Z)).Magnitude
		info.lastPos = pos
		local seat = model:FindFirstChild("DriverSeat")
		if seat and seat:IsA("VehicleSeat") and seat.Occupant and moved > 0 and moved < MAX_STEP then
			local fuel = number(model, "Fuel", 100)
			if fuel > 0 then
				model:SetAttribute("Fuel", math.max(0, math.floor((fuel - moved * FUEL_PER_STUD) * 100 + 0.5) / 100))
			end
		end
	end
end

-- Player's own spawned care-car if it's within PUMP_RANGE of `spot`
local function carNear(player: Player, spot: BasePart): Model?
	local model = VehicleService.ownedBy(player)
	local chassis = model and model.PrimaryPart
	if not model or not chassis or typeof(model:GetAttribute("Fuel")) ~= "number" then
		return nil
	end
	if (chassis.Position - spot.Position).Magnitude > PUMP_RANGE then
		return nil
	end
	return model
end

local function refuel(player: Player, pump: BasePart)
	if not RateLimit.allow(player, "VehicleRefuel", 2, 2) or not DataService.isLoaded(player) then
		return
	end
	local model = carNear(player, pump)
	if not model then
		notify:FireClient(player, `Park your own car within {math.floor(PUMP_RANGE)} studs of the pump.`)
		return
	end
	if number(model, "Fuel", 100) > Economy.FUEL_FREE_ABOVE then
		notify:FireClient(player, "Tank's full.")
		return
	end
	if not DataService.takeCash(player, Economy.FUEL_PRICE, "purchase") then
		notify:FireClient(player, `Fuel costs ${Economy.FUEL_PRICE}.`)
		return
	end
	model:SetAttribute("Fuel", 100)
	notify:FireClient(player, `Filled up. -${Economy.FUEL_PRICE}`)
end

local function repair(player: Player, bay: BasePart)
	if not RateLimit.allow(player, "VehicleRepair", 2, 2) or not DataService.isLoaded(player) then
		return
	end
	local model = carNear(player, bay)
	if not model then
		notify:FireClient(player, "Park your own car at the repair bay.")
		return
	end
	local health = number(model, "Health", 100)
	if health >= 100 then
		notify:FireClient(player, "Nothing to fix.")
		return
	end
	local major = health < Economy.REPAIR_MAJOR_BELOW
	local price = if major then Economy.REPAIR_MAJOR else Economy.REPAIR_BASIC
	if not DataService.takeCash(player, price, "purchase") then
		notify:FireClient(player, `{if major then "Major" else "Basic"} repair costs ${price}.`)
		return
	end
	model:SetAttribute("Health", 100)
	notify:FireClient(player, `{if major then "Major" else "Basic"} repair done. -${price}`)
end

local function addPrompt(spot: Instance, actionText: string, objectText: string, callback: (Player, BasePart) -> ())
	if not spot:IsA("BasePart") or spot:FindFirstChildOfClass("ProximityPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_RANGE
	prompt.Parent = spot
	prompt.Triggered:Connect(function(player)
		callback(player, spot)
	end)
end

function VehicleCareService.start()
	for _, model in CollectionService:GetTagged("OCVehicle") do
		track(model)
	end
	CollectionService:GetInstanceAddedSignal("OCVehicle"):Connect(track)

	for _, pump in CollectionService:GetTagged("FuelPump") do
		addPrompt(pump, `Refuel (${Economy.FUEL_PRICE})`, "Fuel pump", refuel)
	end
	for _, bay in CollectionService:GetTagged("RepairBay") do
		addPrompt(bay, "Repair", "Repair bay", repair)
	end

	task.spawn(function()
		while true do
			task.wait(SAMPLE_INTERVAL)
			for model, info in tracked do
				step(model, info)
			end
		end
	end)
end

return VehicleCareService
