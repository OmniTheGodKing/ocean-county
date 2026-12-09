--!strict
-- Day/night and weather rules (blueprint 10.10). Server picks the weather; every client works out
-- the clock from server time, so the sky moves smoothly without sending updates.

export type Kind = "clear" | "cloudy" | "light_rain" | "heavy_rain" | "fog" | "snow"

export type Look = {
	cloudCover: number, -- Clouds.Cover 0..1
	density: number, -- Atmosphere.Density
	haze: number, -- Atmosphere.Haze
	rain: number, -- raindrops per second around the camera (0 = none)
	snow: number, -- snowflakes per second around the camera (0 = none)
	brightness: number, -- multiplier on Lighting.Brightness
}

local DAY_SECONDS = 45 * 60 -- 06:00 to 18:00 takes 45 real minutes
local NIGHT_SECONDS = 15 * 60 -- 18:00 to 06:00 takes 15
local CYCLE = DAY_SECONDS + NIGHT_SECONDS

local weights: { { kind: Kind, weight: number } } = {
	{ kind = "clear", weight = 60 },
	{ kind = "cloudy", weight = 20 },
	{ kind = "light_rain", weight = 12 },
	{ kind = "heavy_rain", weight = 5 },
	{ kind = "fog", weight = 3 },
	{ kind = "snow", weight = 0 }, -- seasonal, see weightOf()
}

local looks: { [string]: Look } = {
	clear = { cloudCover = 0.45, density = 0.25, haze = 0.5, rain = 0, snow = 0, brightness = 1 },
	cloudy = { cloudCover = 0.8, density = 0.3, haze = 1.2, rain = 0, snow = 0, brightness = 0.8 },
	light_rain = { cloudCover = 0.88, density = 0.35, haze = 1.8, rain = 300, snow = 0, brightness = 0.65 },
	heavy_rain = { cloudCover = 0.95, density = 0.42, haze = 2.4, rain = 900, snow = 0, brightness = 0.5 },
	fog = { cloudCover = 0.7, density = 0.6, haze = 3, rain = 0, snow = 0, brightness = 0.7 },
	snow = { cloudCover = 0.9, density = 0.4, haze = 2.2, rain = 0, snow = 220, brightness = 0.75 },
}

local names: { [string]: string } = {
	clear = "Clear",
	cloudy = "Cloudy",
	light_rain = "Light rain",
	heavy_rain = "Heavy rain",
	fog = "Fog",
	snow = "Snow",
}

-- Game clock (0-24) for a server time. offset shifts the whole cycle (admin :time).
local function clockAt(serverTime: number, offset: number?): number
	local t = (serverTime + (offset or 0)) % CYCLE
	if t < DAY_SECONDS then
		return 6 + 12 * (t / DAY_SECONDS)
	end
	return (18 + 12 * ((t - DAY_SECONDS) / NIGHT_SECONDS)) % 24
end

-- Offset that makes clockAt(serverTime, offset) == hour
local function offsetFor(serverTime: number, hour: number): number
	local h = hour % 24
	local target
	if h >= 6 and h < 18 then
		target = (h - 6) / 12 * DAY_SECONDS
	else
		local intoNight = if h >= 18 then h - 18 else h + 6
		target = DAY_SECONDS + intoNight / 12 * NIGHT_SECONDS
	end
	return (target - serverTime % CYCLE) % CYCLE
end

-- Snow is rare on the coast: only in winter months, and even then about 1 roll in 25
local WINTER_MONTHS: { [number]: boolean } = { [12] = true, [1] = true, [2] = true }
local WINTER_SNOW_WEIGHT = 4

local function weightOf(w: { kind: Kind, weight: number }): number
	if w.kind == "snow" then
		local month = tonumber(os.date("!%m") :: string) or 0
		return if WINTER_MONTHS[month] then WINTER_SNOW_WEIGHT else 0
	end
	return w.weight
end

local function roll(rng: Random): Kind
	local total = 0
	for _, w in weights do
		total += weightOf(w)
	end
	local pick = rng:NextNumber() * total
	for _, w in weights do
		pick -= weightOf(w)
		if pick <= 0 then
			return w.kind
		end
	end
	return "clear"
end

-- What a weather roll can break (Phase 4). Chances are per roll (every CHANGE_INTERVAL), applied when that
-- weather is the one just rolled. Admin :weather does not roll consequences. The caps below apply to
-- everything, admin commands included.
export type Consequence = {
	outageChance: number, -- a district power outage
	debrisChance: number, -- fallen branches on one road segment
	snowSegments: number, -- road segments that get snow
}

local consequences: { [string]: Consequence } = {
	light_rain = { outageChance = 0, debrisChance = 0.05, snowSegments = 0 },
	heavy_rain = { outageChance = 0.3, debrisChance = 0.4, snowSegments = 0 },
	snow = { outageChance = 0, debrisChance = 0, snowSegments = 3 },
}

-- Road wetness level for physics feel: 0 dry, 1 light rain, 2 heavy rain or snow. The server publishes it as the
-- workspace attribute RoadWet; VehicleController scales top speed, drive torque and steering by wetFeel[level + 1].
-- Nothing is ever gated, it only changes how the car feels.
local wetLevels: { [string]: number } = { light_rain = 1, heavy_rain = 2, snow = 2 }
local wetFeel: { { maxSpeed: number, torque: number, steer: number } } = {
	{ maxSpeed = 1, torque = 1, steer = 1 },
	{ maxSpeed = 0.96, torque = 0.88, steer = 0.93 },
	{ maxSpeed = 0.9, torque = 0.75, steer = 0.85 },
}

-- Multiplier on the collision generator's cooldown (shorter = more wrecks)
local collisionCooldownScale: { [string]: number } = { light_rain = 0.75, heavy_rain = 0.5, snow = 0.5 }

return {
	wetLevels = wetLevels,
	wetFeel = wetFeel,
	collisionCooldownScale = collisionCooldownScale,
	looks = looks,
	consequences = consequences,
	MAX_OUTAGES = 2, -- districts out at once
	MAX_DEBRIS = 3, -- road segments with debris at once
	MAX_SNOW = 3, -- road segments with snow at once
	SNOW_MELT_DELAY = 300, -- seconds after the weather stops being snow before the snow melts
	names = names,
	clockAt = clockAt,
	offsetFor = offsetFor,
	roll = roll,
	CHANGE_INTERVAL = 15 * 60,
	TRANSITION = 20, -- seconds to blend between weather looks
}
