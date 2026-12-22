--!strict
-- Emergency light bars wash the street, walls and wet pavement in red and blue. The cars already carry PointLights (named
-- Glow, on the GlowRed / GlowBlue parts) that VehicleLights switches on and off with the flash pattern, in the same frame as the
-- lamp look. This script NEVER touches Enabled: it only scales Brightness and Range, so the glow is exactly as on as the lamp.
--   * night and storm-dark = strongest, a little more over wet roads; day = faint
--   * only the tier's nearest N cars glow, every other car's glow is set to zero strength
--   * no shadows on these lights
-- Runs a few times a second over the handful of tagged vehicles, never per frame.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local LightState = require(script.Parent:WaitForChild("LightState"))

local BASE = 0.2 -- the car's own Glow Brightness (VehicleDressing)
local RANGE_NIGHT, RANGE_DAY = 36, 26
local EVERY = 0.4
local RESCAN_EVERY = 3 -- seconds: the light parts can arrive after the tag, or be rebuilt

type Car = { model: Model, lights: { PointLight }, scanned: number }
local cars: { Car } = {}

local function scan(model: Model): { PointLight }
	local found: { PointLight } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("PointLight") and d.Name == "Glow" and d.Parent and (d.Parent.Name == "GlowRed" or d.Parent.Name == "GlowBlue") then
			table.insert(found, d)
		end
	end
	return found
end

local function add(model: Instance)
	if not model:IsA("Model") then
		return
	end
	for _, car in cars do
		if car.model == model then
			return
		end
	end
	table.insert(cars, { model = model, lights = scan(model), scanned = os.clock() })
end

local function forget(model: Instance)
	for i = #cars, 1, -1 do
		if cars[i].model == model then
			table.remove(cars, i)
		end
	end
end

for _, model in CollectionService:GetTagged("OCVehicle") do
	add(model)
end
CollectionService:GetInstanceAddedSignal("OCVehicle"):Connect(add)
CollectionService:GetInstanceRemovedSignal("OCVehicle"):Connect(forget)

local acc = 0
local ranked: { { car: Car, d: number } } = {}
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < EVERY then
		return
	end
	acc = 0
	local look = LightState.look
	if not look then
		return
	end
	local from = LightState.cameraPos
	local now = os.clock()
	table.clear(ranked)
	-- drop cars that are gone even if the tag signal was missed, refresh light lists now and then
	for i = #cars, 1, -1 do
		local car = cars[i]
		local primary = car.model.PrimaryPart
		if not car.model:IsDescendantOf(workspace) or not primary then
			if not car.model:IsDescendantOf(workspace) then
				table.remove(cars, i)
			end
		else
			if now - car.scanned > RESCAN_EVERY then
				car.lights = scan(car.model)
				car.scanned = now
			end
			table.insert(ranked, { car = car, d = (primary.Position - from).Magnitude })
		end
	end
	table.sort(ranked, function(a, b)
		return a.d < b.d
	end)
	-- darkness drives the strength: night and storm-dark skies up, bright day down
	local dark = math.clamp(math.max(look.dark, look.lampWant * 0.8), 0, 1)
	local strength = (0.5 + 2.0 * dark) * (1 + 0.45 * LightState.wetness)
	local range = RANGE_DAY + (RANGE_NIGHT - RANGE_DAY) * dark
	local limit = LightState.tier.emergencyCars
	for i, entry in ranked do
		local near = i <= limit and entry.d < 160
		for _, light in entry.car.lights do
			if light.Parent then
				local brightness = if near then BASE * strength else 0
				if math.abs(light.Brightness - brightness) > 0.01 then
					light.Brightness = brightness
				end
				if near and math.abs(light.Range - range) > 0.5 then
					light.Range = range
				end
				if light.Shadows then
					light.Shadows = false
				end
			end
		end
	end
end)
