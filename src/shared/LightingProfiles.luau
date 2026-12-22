--!strict
-- Lighting data and the one function that turns (hour, weather, place) into a look. Pure: no services, no
-- instances. The client (WeatherController) writes the result to Lighting, Atmosphere, Clouds and the post
-- effects; everything else (streetlights, windows, wet roads, sound) reads the same look so the world agrees.
--
--   LightingProfiles.evaluate(hour, weather, env, out?) -> Look      -- reuses `out` (or one scratch table)
--   LightingProfiles.environmentAt(x, z, out?) -> { [EnvName]: number }  -- place weights, sum to 1
--   LightingProfiles.tiers[tier]                                      -- quality budgets
--
-- Look standards (docs/LIGHTING_STANDARDS.md): warm neutral sun, blue sky that is not cyan, olive greens, humid
-- horizon haze, saturation at or under neutral, bloom barely there. Numbers were tuned by eye in Studio.
-- Weather kinds and odds live in Weather.luau and are not touched here.

export type EnvName = "urban" | "suburban" | "industrial" | "rural" | "coastal"

export type WeatherMix = {
	a: string, -- weather kind we are leaving
	b: string, -- weather kind we are heading to
	t: number, -- 0..1 progress from a to b
	storm: number, -- 0..1 thunderstorm look on top of heavy rain
	a2: string?, -- optional second kind in the starting state: a change that cut an earlier blend short leaves from lerp(a, a2, aT)
	aT: number?
}

export type EnvMix = { [string]: number } -- EnvName -> weight; also `power` (0..1 grid power in the area, 1 = on)

export type Look = {
	hour: number,
	dark: number, -- 0 full day .. 1 full night (sun well below the horizon)
	lampWant: number, -- 0..1 how much the streetlights should be on (dusk, storm-dark)
	sun: number, -- Lighting.Brightness
	exposure: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	shiftTop: Color3,
	diffuse: number, -- EnvironmentDiffuseScale
	specular: number, -- EnvironmentSpecularScale
	atmColor: Color3,
	atmDecay: Color3,
	atmDensity: number,
	atmHaze: number,
	atmOffset: number,
	atmGlare: number,
	cloudCover: number,
	cloudDensity: number,
	cloudColor: Color3,
	ccBrightness: number,
	ccContrast: number,
	ccSaturation: number,
	ccTint: Color3,
	bloom: number,
	stars: number,
	rain: number, -- raindrops per second around the camera before quality scaling
	snow: number,
	windy: number, -- 0..1 gust strength for ambient sound
	skyGlow: number, -- 0..1 light pollution actually in effect
	lampColor: Color3,
	lampBrightness: number, -- multiplier on lamp spot brightness
	night: boolean,
}

local LightingProfiles = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Time of day -----------------------------------------------------------------------------------------
-- The game clock is 0-24 with the sun up from 6 to 18 (Weather.clockAt). Keyframes run midnight to midnight.
type Key = {
	h: number,
	dark: number,
	sun: number,
	exp: number,
	amb: Color3,
	out: Color3,
	tint: Color3,
	atm: Color3,
	decay: Color3,
	haze: number,
	density: number,
	glare: number,
	cloud: Color3,
	cc: { number }, -- brightness, contrast, saturation
	ccTint: Color3,
	stars: number,
	bloom: number,
	diffuse: number,
}

local keys: { Key } = {
	-- midnight: dark, cool, a little moon fill
	{ h = 0, dark = 1, sun = 0, exp = 0, amb = rgb(19, 23, 34), out = rgb(32, 40, 60), tint = rgb(255, 255, 255), atm = rgb(70, 82, 104), decay = rgb(34, 38, 52), haze = 0.6, density = 0.22, glare = 0, cloud = rgb(40, 46, 60), cc = { 0, 0.04, -0.12 }, ccTint = rgb(240, 244, 255), stars = 3000, bloom = 0.15, diffuse = 0.55 },
	-- 4:30 still night
	{ h = 4.5, dark = 1, sun = 0, exp = 0, amb = rgb(20, 24, 35), out = rgb(34, 42, 64), tint = rgb(255, 255, 255), atm = rgb(74, 86, 110), decay = rgb(36, 42, 58), haze = 0.6, density = 0.22, glare = 0, cloud = rgb(42, 48, 64), cc = { 0, 0.04, -0.1 }, ccTint = rgb(240, 244, 255), stars = 2800, bloom = 0.15, diffuse = 0.55 },
	-- 5:30 first light: blue hour, short
	{ h = 5.5, dark = 0.8, sun = 0, exp = 0, amb = rgb(34, 40, 60), out = rgb(58, 70, 100), tint = rgb(255, 255, 255), atm = rgb(112, 128, 160), decay = rgb(120, 96, 104), haze = 0.9, density = 0.28, glare = 0, cloud = rgb(96, 104, 130), cc = { 0, 0.04, -0.06 }, ccTint = rgb(240, 244, 255), stars = 1200, bloom = 0.2, diffuse = 0.7 },
	-- 6:00 sunrise: warm rim, long soft light
	{ h = 6, dark = 0.45, sun = 0.5, exp = 0, amb = rgb(60, 62, 80), out = rgb(102, 106, 130), tint = rgb(255, 196, 150), atm = rgb(176, 168, 176), decay = rgb(214, 150, 112), haze = 1.4, density = 0.32, glare = 0.5, cloud = rgb(196, 160, 150), cc = { 0, 0.04, -0.04 }, ccTint = rgb(255, 255, 255), stars = 300, bloom = 0.25, diffuse = 0.9 },
	-- 6:45 golden morning
	{ h = 6.75, dark = 0.1, sun = 1.6, exp = 0, amb = rgb(84, 84, 86), out = rgb(118, 118, 120), tint = rgb(255, 222, 184), atm = rgb(196, 196, 208), decay = rgb(224, 178, 140), haze = 1.5, density = 0.3, glare = 0.2, cloud = rgb(236, 216, 200), cc = { 0, 0.05, -0.1 }, ccTint = rgb(255, 255, 255), stars = 0, bloom = 0.2, diffuse = 0.45 },
	-- 8:30 morning
	{ h = 8.5, dark = 0, sun = 2.8, exp = -0.1, amb = rgb(76, 76, 78), out = rgb(112, 112, 114), tint = rgb(255, 238, 218), atm = rgb(204, 206, 214), decay = rgb(206, 194, 184), haze = 1.4, density = 0.3, glare = 0.1, cloud = rgb(246, 244, 240), cc = { 0, 0.05, -0.14 }, ccTint = rgb(255, 255, 255), stars = 0, bloom = 0.15, diffuse = 0.45 },
	-- noon: neutral, a touch of warmth, not cyan
	{ h = 12, dark = 0, sun = 3.1, exp = -0.2, amb = rgb(78, 78, 80), out = rgb(112, 112, 114), tint = rgb(255, 244, 228), atm = rgb(206, 208, 214), decay = rgb(206, 198, 190), haze = 1.4, density = 0.3, glare = 0, cloud = rgb(250, 249, 246), cc = { 0, 0.05, -0.16 }, ccTint = rgb(255, 255, 255), stars = 0, bloom = 0.12, diffuse = 0.45 },
	-- 15:30 afternoon, warming up
	{ h = 15.5, dark = 0, sun = 3.0, exp = -0.18, amb = rgb(78, 78, 80), out = rgb(112, 112, 114), tint = rgb(255, 234, 210), atm = rgb(204, 204, 210), decay = rgb(208, 192, 178), haze = 1.45, density = 0.3, glare = 0.1, cloud = rgb(248, 244, 236), cc = { 0, 0.05, -0.14 }, ccTint = rgb(255, 255, 255), stars = 0, bloom = 0.15, diffuse = 0.45 },
	-- 17:15 golden hour: warm, not orange soup
	{ h = 17.25, dark = 0.1, sun = 2.2, exp = -0.1, amb = rgb(78, 74, 80), out = rgb(114, 110, 118), tint = rgb(255, 212, 164), atm = rgb(200, 192, 198), decay = rgb(230, 168, 120), haze = 1.6, density = 0.31, glare = 0.3, cloud = rgb(240, 204, 178), cc = { 0, 0.05, -0.1 }, ccTint = rgb(255, 255, 255), stars = 0, bloom = 0.2, diffuse = 0.45 },
	-- 18:00 sunset
	{ h = 18, dark = 0.45, sun = 0.6, exp = 0, amb = rgb(84, 76, 98), out = rgb(138, 120, 140), tint = rgb(255, 170, 120), atm = rgb(180, 160, 170), decay = rgb(224, 128, 92), haze = 2.1, density = 0.34, glare = 0.55, cloud = rgb(224, 150, 130), cc = { 0, 0.04, -0.04 }, ccTint = rgb(255, 255, 255), stars = 300, bloom = 0.25, diffuse = 0.9 },
	-- 18:45 dusk: blue hour, lamps coming on
	{ h = 18.75, dark = 0.85, sun = 0, exp = 0, amb = rgb(64, 70, 96), out = rgb(104, 116, 150), tint = rgb(255, 255, 255), atm = rgb(112, 124, 156), decay = rgb(150, 112, 120), haze = 1.8, density = 0.3, glare = 0, cloud = rgb(104, 106, 134), cc = { 0, 0.04, -0.06 }, ccTint = rgb(240, 244, 255), stars = 1200, bloom = 0.2, diffuse = 0.7 },
	-- 19:45 night
	{ h = 19.75, dark = 1, sun = 0, exp = 0, amb = rgb(21, 25, 36), out = rgb(34, 42, 64), tint = rgb(255, 255, 255), atm = rgb(74, 86, 110), decay = rgb(36, 42, 58), haze = 0.6, density = 0.22, glare = 0, cloud = rgb(42, 48, 64), cc = { 0, 0.04, -0.1 }, ccTint = rgb(240, 244, 255), stars = 2800, bloom = 0.15, diffuse = 0.55 },
	{ h = 24, dark = 1, sun = 0, exp = 0, amb = rgb(19, 23, 34), out = rgb(32, 40, 60), tint = rgb(255, 255, 255), atm = rgb(70, 82, 104), decay = rgb(34, 38, 52), haze = 0.6, density = 0.22, glare = 0, cloud = rgb(40, 46, 60), cc = { 0, 0.04, -0.12 }, ccTint = rgb(240, 244, 255), stars = 3000, bloom = 0.15, diffuse = 0.55 },
}

-- Weather modifiers ------------------------------------------------------------------------------------
-- sun / amb multiply the time-of-day light, grey pulls colors toward a neutral grey of the same value,
-- tint multiplies the sky colors. Distinct on purpose: you should be able to tell them apart from one still.
type Mod = {
	sun: number,
	amb: number,
	grey: number, -- 0..1 desaturate the sky and cloud colors
	sat: number, -- added to color-correction saturation
	skyTint: Color3, -- multiplies Atmosphere.Color / Decay
	fogLift: number, -- 0..1 paler, less blue air (fog and rain scatter light evenly, they are not blue)
	cloudTint: Color3, -- multiplies Clouds.Color (dark for storms)
	cover: number,
	cloudDensity: number,
	density: number, -- multiplier
	haze: number, -- multiplier
	rain: number,
	snow: number,
	contrast: number,
	exposure: number,
	lampBias: number, -- pushes streetlights on earlier
	stars: number, -- multiplier on stars
	wind: number,
	glare: number,
}

local mods: { [string]: Mod } = {
	clear = { sun = 1, amb = 1, grey = 0, sat = 0, skyTint = rgb(255, 255, 255), cloudTint = rgb(255, 255, 255), cover = 0.4, cloudDensity = 0.55, density = 1, haze = 1, rain = 0, snow = 0, contrast = 0, exposure = 0, lampBias = 0, stars = 1, wind = 0.1, fogLift = 0, glare = 1 },
	cloudy = { sun = 0.5, amb = 1.12, grey = 0.8, sat = -0.1, skyTint = rgb(236, 240, 244), cloudTint = rgb(206, 210, 214), cover = 0.82, cloudDensity = 0.7, density = 1.1, haze = 1.15, rain = 0, snow = 0, contrast = -0.03, exposure = 0, lampBias = 0.08, stars = 0.25, wind = 0.3, fogLift = 0, glare = 0.3 },
	light_rain = { sun = 0.34, amb = 1.02, grey = 0.8, sat = -0.18, skyTint = rgb(218, 228, 238), cloudTint = rgb(176, 184, 194), cover = 0.9, cloudDensity = 0.78, density = 1.3, haze = 1.35, rain = 300, snow = 0, contrast = -0.02, exposure = -0.05, lampBias = 0.2, stars = 0, wind = 0.45, fogLift = 0.4, glare = 0.1 },
	heavy_rain = { sun = 0.2, amb = 0.85, grey = 0.85, sat = -0.24, skyTint = rgb(190, 202, 216), cloudTint = rgb(128, 138, 150), cover = 0.97, cloudDensity = 0.86, density = 1.55, haze = 1.6, rain = 900, snow = 0, contrast = 0, exposure = -0.12, lampBias = 0.4, stars = 0, wind = 0.75, fogLift = 0.4, glare = 0 },
	fog = { sun = 0.3, amb = 1.1, grey = 0.9, sat = -0.2, skyTint = rgb(244, 242, 238), cloudTint = rgb(214, 216, 218), cover = 0.75, cloudDensity = 0.6, density = 1.9, haze = 1.7, rain = 0, snow = 0, contrast = -0.04, exposure = 0, lampBias = 0.15, stars = 0, wind = 0.05, fogLift = 1, glare = 0 },
	snow = { sun = 0.38, amb = 1.45, grey = 0.75, sat = -0.3, skyTint = rgb(232, 238, 248), cloudTint = rgb(230, 234, 242), cover = 0.93, cloudDensity = 0.75, density = 1.25, haze = 1.5, rain = 0, snow = 420, contrast = -0.04, exposure = 0.08, lampBias = 0.15, stars = 0, wind = 0.25, fogLift = 0, glare = 0.1 },
}

-- Extra darkening and slate sky for the thunderstorm look (weight 0..1 from the Storm attribute)
local STORM = { sun = 0.55, amb = 0.8, cover = 1, density = 1.2, haze = 1.2, exposure = -0.15, lampBias = 0.25, wind = 1, rain = 1.25 }

-- Environments ------------------------------------------------------------------------------------------
type Env = {
	pollution: number, -- night skyglow strength
	glowColor: Color3, -- color of the glow low in the sky
	ambFloor: number, -- multiplier on night ambient (rural nights are darker)
	haze: number,
	density: number,
	sat: number,
	atmTint: Color3,
	lamp: Color3, -- streetlight color for this place
	lampBrightness: number,
	zoneRank: number, -- lamp density hint (not enforced here)
}

LightingProfiles.environments = {
	-- downtown Greenville: neutral 4000 K LED, city haze, noticeable skyglow
	urban = { pollution = 1, glowColor = rgb(214, 170, 132), ambFloor = 1.25, haze = 1.12, density = 1.08, sat = -0.02, atmTint = rgb(250, 247, 244), lamp = rgb(255, 228, 192), lampBrightness = 1, zoneRank = 4 },
	-- residential: warmer 3000 K porch-like light, clean air, some glow toward town
	suburban = { pollution = 0.35, glowColor = rgb(206, 160, 122), ambFloor = 1, haze = 0.95, density = 0.96, sat = 0.01, atmTint = rgb(255, 255, 255), lamp = rgb(255, 214, 160), lampBrightness = 0.85, zoneRank = 3 },
	-- industrial: amber sodium, dirtier flatter air, hard pools with black between
	industrial = { pollution = 0.55, glowColor = rgb(222, 150, 96), ambFloor = 0.8, haze = 1.25, density = 1.18, sat = -0.07, atmTint = rgb(240, 236, 226), lamp = rgb(255, 176, 92), lampBrightness = 1.15, zoneRank = 2 },
	-- rural: dark sky, full stars, clean air
	rural = { pollution = 0, glowColor = rgb(160, 130, 110), ambFloor = 0.55, haze = 0.9, density = 0.9, sat = 0.02, atmTint = rgb(255, 255, 255), lamp = rgb(255, 190, 110), lampBrightness = 0.8, zoneRank = 1 },
	-- coastal: bright salty haze by day, dark over the water, few warm lamps
	coastal = { pollution = 0.12, glowColor = rgb(190, 150, 120), ambFloor = 0.75, haze = 1.1, density = 1.02, sat = 0, atmTint = rgb(250, 252, 255), lamp = rgb(255, 208, 150), lampBrightness = 0.85, zoneRank = 1 },
} :: { [string]: Env }

local ENV_ORDER: { string } = { "urban", "suburban", "industrial", "rural", "coastal" }

-- Where each environment is on the live map (Greenville downtown, the Cedar Ridge style residential row on the
-- north edge, South Bank, the east beach). Boxes with a soft edge so crossing a zone blends, never snaps.
-- Profiles with no matching place yet (a true rural county, a harbor) are covered by the floor weight and by
-- the QA preview, see docs/LIGHTING_STANDARDS.md.
type Zone = { env: string, cx: number, cz: number, hx: number, hz: number, feather: number, weight: number }
local zones: { Zone } = {
	{ env = "urban", cx = 60, cz = 20, hx = 330, hz = 560, feather = 260, weight = 1 },
	{ env = "suburban", cx = 0, cz = -760, hx = 950, hz = 140, feather = 180, weight = 1 },
	{ env = "suburban", cx = 0, cz = 1450, hx = 650, hz = 220, feather = 260, weight = 0.7 },
	{ env = "industrial", cx = 40, cz = 1720, hx = 420, hz = 200, feather = 170, weight = 1 },
	{ env = "coastal", cx = 900, cz = 100, hx = 220, hz = 1000, feather = 200, weight = 1 },
	{ env = "coastal", cx = 0, cz = 1040, hx = 950, hz = 130, feather = 110, weight = 0.8 },
}
local RURAL_FLOOR = 0.06 -- weight of rural everywhere, so far from every zone the land is rural

local envScratch: { [string]: number } = { urban = 0, suburban = 0, industrial = 0, rural = 1, coastal = 0, power = 1 }

function LightingProfiles.environmentAt(x: number, z: number, out: EnvMix?): EnvMix
	local mix: EnvMix = out or envScratch
	for _, name in ENV_ORDER do
		mix[name] = 0
	end
	mix.rural = RURAL_FLOOR
	for _, zone in zones do
		local dx = math.max(math.abs(x - zone.cx) - zone.hx, 0)
		local dz = math.max(math.abs(z - zone.cz) - zone.hz, 0)
		local outside = math.sqrt(dx * dx + dz * dz)
		local w = math.clamp(1 - outside / zone.feather, 0, 1)
		w = w * w * (3 - 2 * w) * zone.weight
		if w > (mix[zone.env] :: number) then
			mix[zone.env] = w
		end
	end
	-- Whatever the zones don't cover is rural; normalize so the weights sum to 1
	local sum = 0
	local covered = 0
	for _, name in ENV_ORDER do
		if name ~= "rural" then
			covered = math.max(covered, mix[name] :: number)
		end
	end
	mix.rural = math.max(RURAL_FLOOR, 1 - covered)
	for _, name in ENV_ORDER do
		sum += mix[name] :: number
	end
	for _, name in ENV_ORDER do
		mix[name] = (mix[name] :: number) / sum
	end
	return mix
end

-- Quality tiers -----------------------------------------------------------------------------------------
-- 0 off is "low" here: the world still looks right, just with fewer extras. Chosen by client/Quality.
export type Tier = {
	name: string,
	stepHz: number, -- how often the look is evaluated and written
	spotPool: number, -- downward streetlight SpotLights
	lampRadius: number, -- studs: lamps beyond this are heads only
	litWindows: number, -- lit window panes shown at once
	windowRadius: number,
	wetRadius: number, -- road parts restyled around the player
	emergencyCars: number, -- cars whose light bars wash the street
	rainScale: number, -- multiplier on rain / snow particle rates
	ambience: number, -- 0 none, 1 bed only, 2 bed plus positional sources
	post: boolean, -- bloom and color correction
	lightning: boolean,
	interiorScale: number, -- multiplier on how far away an interior light stays on
	shadowedLights: number, -- nearest interior lights that cast shadows so walls block them
	fillOthers: number, -- other players that also get the dim night fill light
}

LightingProfiles.tiers = {
	low = { name = "low", stepHz = 5, spotPool = 4, lampRadius = 160, litWindows = 0, windowRadius = 0, wetRadius = 90, emergencyCars = 1, rainScale = 0.5, ambience = 1, post = false, lightning = true, interiorScale = 0.6, shadowedLights = 2, fillOthers = 0 },
	medium = { name = "medium", stepHz = 8, spotPool = 8, lampRadius = 220, litWindows = 70, windowRadius = 230, wetRadius = 160, emergencyCars = 3, rainScale = 0.75, ambience = 2, post = true, lightning = true, interiorScale = 0.85, shadowedLights = 3, fillOthers = 1 },
	high = { name = "high", stepHz = 10, spotPool = 14, lampRadius = 280, litWindows = 150, windowRadius = 300, wetRadius = 240, emergencyCars = 6, rainScale = 1, ambience = 2, post = true, lightning = true, interiorScale = 1, shadowedLights = 4, fillOthers = 2 },
} :: { [string]: Tier }

-- Evaluation ----------------------------------------------------------------------------------------------

local ATM_PINK = rgb(255, 200, 222)
local FOG_LIFT = Vector3.new(1.27, 1.19, 1.02) -- r, g, b multipliers (over 1, so not a Color3), tuned by eye at 13:00 in fog

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local scratch: Look = {
	hour = 0,
	dark = 0,
	lampWant = 0,
	sun = 0,
	exposure = 0,
	ambient = rgb(0, 0, 0),
	outdoorAmbient = rgb(0, 0, 0),
	shiftTop = rgb(255, 255, 255),
	diffuse = 1,
	specular = 1,
	atmColor = rgb(0, 0, 0),
	atmDecay = rgb(0, 0, 0),
	atmDensity = 0,
	atmHaze = 0,
	atmOffset = 0,
	atmGlare = 0,
	cloudCover = 0,
	cloudDensity = 0,
	cloudColor = rgb(255, 255, 255),
	ccBrightness = 0,
	ccContrast = 0,
	ccSaturation = 0,
	ccTint = rgb(255, 255, 255),
	bloom = 0,
	stars = 0,
	rain = 0,
	snow = 0,
	windy = 0,
	skyGlow = 0,
	lampColor = rgb(255, 255, 255),
	lampBrightness = 1,
	night = false,
}

local function grey(c: Color3, amount: number): Color3
	local v = c.R * 0.3 + c.G * 0.59 + c.B * 0.11
	return c:Lerp(Color3.new(v, v, v), amount)
end

local function mul(c: Color3, k: Color3): Color3
	return Color3.new(c.R * k.R, c.G * k.G, c.B * k.B)
end

local function keyPair(hour: number): (Key, Key, number)
	local h = hour % 24
	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if h >= a.h and h <= b.h then
			return a, b, smooth((h - a.h) / (b.h - a.h))
		end
	end
	return keys[1], keys[2], 0
end

local function modOf(kind: string): Mod
	return mods[kind] or mods.clear
end

function LightingProfiles.evaluate(hour: number, weather: WeatherMix, env: EnvMix, out: Look?): Look
	local look: Look = out or scratch
	local ka, kb, kt = keyPair(hour)
	local mb = modOf(weather.b)
	local aT = if weather.a2 then math.clamp(weather.aT or 0, 0, 1) else 0
	local ma0, ma1 = modOf(weather.a), modOf(weather.a2 or weather.a)
	-- the starting look: one kind, or a mix of two when an earlier blend was interrupted
	local ma: any = setmetatable({}, { __index = function(_, field: string): any
		local x, y = (ma0 :: any)[field], (ma1 :: any)[field]
		if aT == 0 then
			return x
		end
		if typeof(x) == "number" then
			return lerp(x, y, aT)
		elseif typeof(x) == "Color3" then
			return (x :: Color3):Lerp(y, aT)
		end
		return x
	end })
	local wt = smooth(math.clamp(weather.t, 0, 1))
	local storm = math.clamp(weather.storm, 0, 1)

	-- Blend weather modifiers numerically first (cheap), colors after
	local function wnum(field: string): number
		return lerp((ma :: any)[field], (mb :: any)[field], wt)
	end
	local sunMul = wnum("sun") * lerp(1, STORM.sun, storm)
	local ambMul = wnum("amb") * lerp(1, STORM.amb, storm)
	local greyAmt = wnum("grey")
	local cover = lerp(wnum("cover"), STORM.cover, storm)
	local densityMul = wnum("density") * lerp(1, STORM.density, storm)
	local hazeMul = wnum("haze") * lerp(1, STORM.haze, storm)
	local skyTint = ma.skyTint:Lerp(mb.skyTint, wt)
	local cloudTint = ma.cloudTint:Lerp(mb.cloudTint, wt)
	if storm > 0 then
		cloudTint = cloudTint:Lerp(rgb(88, 98, 112), storm)
		skyTint = skyTint:Lerp(rgb(150, 164, 180), storm * 0.7)
	end

	local dark = lerp(ka.dark, kb.dark, kt)
	look.hour = hour
	look.dark = dark
	look.night = dark > 0.7

	-- Environment weights
	local power = env.power or 1
	local pollution, ambFloor, hazeEnv, densEnv, satEnv, lampBr = 0, 0, 0, 0, 0, 0
	local glow = rgb(0, 0, 0)
	local atmEnv = rgb(0, 0, 0)
	local lamp = rgb(0, 0, 0)
	for _, name in ENV_ORDER do
		local w = env[name] :: number
		if w and w > 0.001 then
			local e = (LightingProfiles.environments :: any)[name] :: Env
			pollution += e.pollution * w
			ambFloor += e.ambFloor * w
			hazeEnv += e.haze * w
			densEnv += e.density * w
			satEnv += e.sat * w
			lampBr += e.lampBrightness * w
			glow = Color3.new(glow.R + e.glowColor.R * w, glow.G + e.glowColor.G * w, glow.B + e.glowColor.B * w)
			atmEnv = Color3.new(atmEnv.R + e.atmTint.R * w, atmEnv.G + e.atmTint.G * w, atmEnv.B + e.atmTint.B * w)
			lamp = Color3.new(lamp.R + e.lamp.R * w, lamp.G + e.lamp.G * w, lamp.B + e.lamp.B * w)
		end
	end
	if pollution == 0 and hazeEnv == 0 then
		hazeEnv, densEnv, ambFloor, lampBr = 1, 1, 1, 1
		atmEnv, lamp = rgb(255, 255, 255), rgb(255, 200, 120)
	end

	-- Light pollution: stronger low cloud, gone when the grid is down, only matters in the dark
	local nightness = math.clamp((dark - 0.5) * 2, 0, 1)
	local skyGlow = pollution * nightness * power * (1 + 0.7 * math.clamp(cover - 0.5, 0, 1) * 2) * 0.75
	look.skyGlow = skyGlow

	look.sun = lerp(ka.sun, kb.sun, kt) * sunMul
	look.exposure = lerp(ka.exp, kb.exp, kt) + wnum("exposure") + STORM.exposure * storm
	local night = lerp(1, ambFloor, nightness)
	local amb = ka.amb:Lerp(kb.amb, kt)
	local outA = ka.out:Lerp(kb.out, kt)
	-- weather scales ambient; night ambient scales with the place; skyglow adds a warm gray fill
	local ambK = ambMul * night
	local glowAdd = skyGlow * 0.09
	look.ambient = Color3.new(
		amb.R * ambK + glow.R * glowAdd * 0.6,
		amb.G * ambK + glow.G * glowAdd * 0.6,
		amb.B * ambK + glow.B * glowAdd * 0.6
	)
	look.outdoorAmbient = Color3.new(
		outA.R * ambK + glow.R * glowAdd,
		outA.G * ambK + glow.G * glowAdd,
		outA.B * ambK + glow.B * glowAdd
	)
	-- Moon and cloud-base floor: overcast nights and a dead grid still leave the curb and a nearby person readable
	local floorK = nightness * (0.15 + 0.7 * math.clamp((cover - 0.6) / 0.4, 0, 1) + 0.55 * (1 - power))
	if floorK > 0 then
		look.ambient = Color3.new(look.ambient.R + 30 / 255 * floorK, look.ambient.G + 34 / 255 * floorK, look.ambient.B + 48 / 255 * floorK)
		look.outdoorAmbient = Color3.new(look.outdoorAmbient.R + 50 / 255 * floorK, look.outdoorAmbient.G + 58 / 255 * floorK, look.outdoorAmbient.B + 80 / 255 * floorK)
	end
	look.shiftTop = ka.tint:Lerp(kb.tint, kt)
	look.diffuse = lerp(ka.diffuse, kb.diffuse, kt)
	look.specular = 1

	-- Sky: weather greys and tints, place adds its own haze, the glow warms the low sky at night
	local atm = ka.atm:Lerp(kb.atm, kt)
	atm = mul(grey(atm, greyAmt), skyTint)
	atm = mul(atm, atmEnv)
	-- Engine scatter reads green-teal on a neutral color (own test, see LIGHTING_RESEARCH): a slightly pink atmosphere color
	-- lands on a neutral blue-gray fog and a plain blue sky. Part of the look, not a grade.
	atm = mul(atm, ATM_PINK)
	atm = atm:Lerp(Color3.new(atm.R * FOG_LIFT.X, atm.G * FOG_LIFT.Y, atm.B * FOG_LIFT.Z), wnum("fogLift"))
	if skyGlow > 0 then
		atm = atm:Lerp(rgb(124, 96, 82), math.clamp(skyGlow * 0.8, 0, 0.7))
	end
	local decay = ka.decay:Lerp(kb.decay, kt)
	decay = mul(grey(decay, greyAmt * 0.8), skyTint)
	if skyGlow > 0 then
		-- the low sky over a lit town is a dull warm gray, not navy
		decay = decay:Lerp(rgb(104, 82, 74), math.clamp(skyGlow * 1.0, 0, 0.75))
	end
	look.atmColor = atm
	look.atmDecay = decay
	look.atmDensity = lerp(ka.density, kb.density, kt) * densityMul * densEnv + skyGlow * 0.08
	look.atmHaze = lerp(ka.haze, kb.haze, kt) * hazeMul * hazeEnv + skyGlow * 2
	look.atmOffset = math.clamp(skyGlow * 0.5, 0, 0.5)
	look.atmGlare = lerp(ka.glare, kb.glare, kt) * wnum("glare")

	look.cloudCover = cover
	look.cloudDensity = lerp(wnum("cloudDensity"), 0.9, storm)
	local cloud = ka.cloud:Lerp(kb.cloud, kt)
	cloud = mul(grey(cloud, greyAmt * 0.7), cloudTint)
	if skyGlow > 0 then
		cloud = cloud:Lerp(glow, math.clamp(skyGlow * 0.4 * cover, 0, 0.4))
	end
	look.cloudColor = cloud

	-- Grade: saturation at or under neutral, tiny contrast, tint carries the hour's color
	local sat = lerp(ka.cc[3], kb.cc[3], kt) + wnum("sat") + satEnv
	local contrast = lerp(ka.cc[2], kb.cc[2], kt) + wnum("contrast")
	look.ccBrightness = lerp(ka.cc[1], kb.cc[1], kt)
	look.ccContrast = contrast
	look.ccSaturation = math.min(sat, 0)
	look.ccTint = grey(ka.ccTint:Lerp(kb.ccTint, kt), greyAmt * 0.3)
	look.bloom = lerp(ka.bloom, kb.bloom, kt)

	look.stars = lerp(ka.stars, kb.stars, kt) * lerp(ma.stars, mb.stars, wt) * (1 - 0.85 * skyGlow) * (1 - 0.6 * cover)
	look.rain = lerp(ma.rain, mb.rain, wt) * lerp(1, STORM.rain, storm)
	look.snow = lerp(ma.snow, mb.snow, wt)
	look.windy = math.clamp(lerp(ma.wind, mb.wind, wt) + storm * 0.3, 0, 1)

	-- Streetlights: on from dusk, earlier under dark skies. dusk/dawn dark ~0.45 means "just lit".
	local want = math.clamp((dark - 0.25) / 0.5, 0, 1)
	local bias = lerp(ma.lampBias, mb.lampBias, wt) + STORM.lampBias * storm
	-- heavy overcast brings the switch-on forward by up to ~0.4 of the ramp in the daytime
	look.lampWant = math.clamp(want + bias * (1 - want) * (if dark < 0.9 then 1 else 0) * 0.9, 0, 1)
	look.lampColor = lamp
	look.lampBrightness = lampBr
	return look
end

-- Wet roads ------------------------------------------------------------------------------------------------
-- How wet the roads look (0 dry, 1 soaked), from replicated state only: the kind we are in, the kind we left, and
-- when it changed. A player who joins mid-rain, or while the roads are drying, computes the same number as
-- everyone else. Roads get wet in under a minute and dry slowly.
local WET_TARGET: { [string]: number } = { light_rain = 0.65, heavy_rain = 1, snow = 0.2 }
local WET_UP = 45
local WET_DOWN = 260

function LightingProfiles.wetness(now: number, kind: string, prev: string, changedAt: number, fromWet: number?): number
	local target = WET_TARGET[kind] or 0
	local from = fromWet or WET_TARGET[prev] or 0
	local duration = if target > from then WET_UP else WET_DOWN
	local k = math.clamp((now - changedAt) / duration, 0, 1)
	return from + (target - from) * k
end

return LightingProfiles
