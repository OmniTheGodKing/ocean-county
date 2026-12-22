--!strict
-- The only writer of Lighting, Atmosphere, Clouds, Sky and the post effects. Every step it works out the hour, the
-- weather blend, the place (urban, suburban, industrial, rural, coastal) and the grid power purely from replicated
-- state and server time, evaluates Shared/LightingProfiles, and writes only the properties that moved enough to see.
-- Because nothing depends on having watched a change happen, a late joiner lands on exactly the look everyone else has.
--
-- Rain, snow and lightning are local too: one emitter box that follows the camera, and strikes that come from
-- server time in fixed buckets with a seeded hash, so every client sees the same flash with no remotes.
--
-- Testing overrides (client-only workspace attributes, never replicated):
--   DebugHour (0-24)  DebugWeather (kind)  DebugStorm (0..1)  DebugEnv (urban|suburban|industrial|rural|coastal)
--   DebugPower (0..1)  DebugWet (0..1)  DebugTier (low|medium|high)  -- remove the attribute to go back to live state
--   DebugFreeze (true) stops this script writing Lighting, so a tuning session can set values by hand
-- Steps at GraphicsQuality tier stepHz (10 Hz on high). Lightning and the camera-following rain box run per frame but do
-- only a few writes, and only while they are active.

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Districts = require(Shared:WaitForChild("Districts"))
local LightingProfiles = require(Shared:WaitForChild("LightingProfiles"))
local Weather = require(Shared:WaitForChild("Weather"))
local GraphicsQuality = require(script.Parent:WaitForChild("GraphicsQuality"))
local LightState = require(script.Parent:WaitForChild("LightState"))

local RAIN_DENSITY = 3.3 -- emitter rate per unit of look.rain: 300 (light) becomes about 1000 a second, 900 (heavy) about 3000
local ENV_NAMES = { "urban", "suburban", "industrial", "rural", "coastal" }

-- Setup ---------------------------------------------------------------------------------------------------

-- LightingStyle can only be set in the place file (default.project.json), not from a script: scripts lack the
-- capability. The look below is tuned for Realistic; warn once if a place was opened with something else.
if Lighting.LightingStyle ~= Enum.LightingStyle.Realistic then
	warn("[WeatherController] Lighting.LightingStyle is " .. Lighting.LightingStyle.Name .. ", the look is tuned for Realistic")
end
Lighting.GeographicLatitude = 34.5
Lighting.GlobalShadows = true

-- Studio puts a Retro color grade and a Bloom into a fresh place. Remove them instead of stacking on them.
local function removeStrays()
	for _, child in Lighting:GetChildren() do
		if (child:IsA("ColorGradingEffect") or child:IsA("BloomEffect")) and not string.find(child.Name, "^OC_") then
			child:Destroy()
		end
	end
end
removeStrays()
task.delay(3, removeStrays)

local function ensure<T>(parent: Instance, className: string, name: string): T
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing :: any
	end
	local made = Instance.new(className)
	made.Name = name
	made.Parent = parent
	return made :: any
end

local sky = ensure(Lighting, "Sky", "OC_Sky") :: Sky
sky.CelestialBodiesShown = true
sky.SunAngularSize = 14
sky.MoonAngularSize = 11
sky.StarCount = 1500

local oldAtmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
local atmosphere = if oldAtmosphere then oldAtmosphere else (ensure(Lighting, "Atmosphere", "OC_Atmosphere") :: Atmosphere)
local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds") or (ensure(workspace.Terrain, "Clouds", "OC_Clouds") :: Clouds)
local grade = ensure(Lighting, "ColorCorrectionEffect", "OC_Grade") :: ColorCorrectionEffect
local bloom = ensure(Lighting, "BloomEffect", "OC_Bloom") :: BloomEffect
bloom.Size = 22
bloom.Threshold = 1.6

-- Rain and snow: an invisible box that follows the camera and drops streaks / flakes
local rainBox = Instance.new("Part")
rainBox.Name = "RainBox"
rainBox.Anchored = true
rainBox.CanCollide = false
rainBox.CanQuery = false
rainBox.CanTouch = false
rainBox.CastShadow = false
rainBox.Transparency = 1
rainBox.Size = Vector3.new(52, 1, 52)
rainBox.Parent = workspace
local rain = Instance.new("ParticleEmitter")
rain.Name = "Rain"
rain.Color = ColorSequence.new(Color3.fromRGB(235, 242, 250))
rain.LightEmission = 0.4
rain.LightInfluence = 0.25
rain.Texture = "rbxasset://textures/particles/smoke_main.dds" -- soft, squashed into a streak (the sparkle texture was nearly invisible)
rain.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(0.1, 0.3), NumberSequenceKeypoint.new(1, 0.35) })
rain.Size = NumberSequence.new(0.36)
rain.Squash = NumberSequence.new(-40) -- long thin streaks
rain.Lifetime = NumberRange.new(0.7, 0.9)
rain.Speed = NumberRange.new(75, 90)
rain.EmissionDirection = Enum.NormalId.Bottom
rain.Orientation = Enum.ParticleOrientation.VelocityParallel
rain.Rate = 0
rain.Parent = rainBox

local snow = Instance.new("ParticleEmitter")
snow.Name = "Snow"
snow.Color = ColorSequence.new(Color3.fromRGB(245, 248, 255))
snow.Texture = "rbxasset://textures/particles/smoke_main.dds" -- soft round flake, not the star sparkle
snow.LightEmission = 0.1
snow.LightInfluence = 0.8
snow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.1, 0.45), NumberSequenceKeypoint.new(0.9, 0.45), NumberSequenceKeypoint.new(1, 1) })
snow.Size = NumberSequence.new(0.28)
snow.Rotation = NumberRange.new(0, 360)
snow.Lifetime = NumberRange.new(4, 5)
snow.Speed = NumberRange.new(8, 12)
snow.SpreadAngle = Vector2.new(25, 25)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.Rate = 0
snow.Parent = rainBox

-- Reading replicated state --------------------------------------------------------------------------------------

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function attrNumber(name: string): number?
	local v = workspace:GetAttribute(name)
	return if typeof(v) == "number" then v else nil
end

local function attrString(name: string): string?
	local v = workspace:GetAttribute(name)
	return if typeof(v) == "string" then v else nil
end

local weatherMix: LightingProfiles.WeatherMix = { a = "clear", b = "clear", t = 1, storm = 0 }

local function readWeather(now: number): number
	local kind = attrString("Weather") or "clear"
	local prev = attrString("WeatherPrev") or kind
	local changedAt = attrNumber("WeatherChangedAt") or (now - Weather.TRANSITION * 2)
	local t = math.clamp((now - changedAt) / Weather.TRANSITION, 0, 1)
	local stormNow = if workspace:GetAttribute("Storm") == true then 1 else 0
	local prevStormAttr = workspace:GetAttribute("WeatherPrevStorm")
	local stormPrev = if typeof(prevStormAttr) == "number" then prevStormAttr elseif prevStormAttr == true then 1 else 0
	local storm = stormPrev + (stormNow - stormPrev) * smooth(t)
	local debugKind = attrString("DebugWeather")
	if debugKind then
		kind, prev, t = debugKind, debugKind, 1
		storm = attrNumber("DebugStorm") or 0
	elseif attrNumber("DebugStorm") then
		storm = attrNumber("DebugStorm") :: number
	end
	weatherMix.a, weatherMix.b, weatherMix.t, weatherMix.storm = prev, kind, t, storm
	local prevMid = attrString("WeatherPrevMid")
	weatherMix.a2 = if prevMid and not debugKind then prevMid else nil
	weatherMix.aT = if prevMid and not debugKind then (attrNumber("WeatherPrevT") or 0) else 0
	-- road wetness is a function of the same state
	local wet = LightingProfiles.wetness(now, kind, prev, changedAt, attrNumber("WeatherPrevWet"))
	local debugWet = attrNumber("DebugWet")
	return if debugWet then debugWet else wet
end

-- Under a roof? One upward ray from the player (or the camera when there is no character) each step. Only solid parts count, so
-- tree canopies (CanCollide false) do not. Covered means no rain or snow falls here and interiors get a little bounce fill.
local coverParams = RaycastParams.new()
coverParams.FilterType = Enum.RaycastFilterType.Exclude
coverParams.RespectCanCollide = true
coverParams.IgnoreWater = true
local coverTarget = 0

local function checkCover(position: Vector3)
	local character = game:GetService("Players").LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local origin = if root and root:IsA("BasePart") then root.Position + Vector3.new(0, 2.5, 0) else position
	coverParams.FilterDescendantsInstances = if character then { character } else {}
	local hit = workspace:Raycast(origin, Vector3.new(0, 45, 0), coverParams)
	coverTarget = if hit then 1 else 0
end

local function readPower(position: Vector3)
	local out = LightState.powerOut
	table.clear(out)
	local list = attrString("PowerOut")
	if list and list ~= "" then
		for id in string.gmatch(list, "[^,]+") do
			out[id] = true
		end
	end
	local backup = attrString("PowerBackup")
	if backup and #LightState.backup == 0 and backup ~= "" then
		for x, z in string.gmatch(backup, "(%-?%d+),(%-?%d+)") do
			table.insert(LightState.backup, Vector3.new(tonumber(x) :: number, 0, tonumber(z) :: number))
		end
	end
	local district = Districts.districtAt(position)
	return if district and out[district.id] then 0 else 1
end

-- Writing the look -----------------------------------------------------------------------------------------------

local function setNumber(instance: Instance, property: string, value: number, epsilon: number)
	local current = (instance :: any)[property] :: number
	if math.abs(current - value) > epsilon then
		(instance :: any)[property] = value
	end
end

local function setColor(instance: Instance, property: string, value: Color3)
	local current = (instance :: any)[property] :: Color3
	if math.abs(current.R - value.R) + math.abs(current.G - value.G) + math.abs(current.B - value.B) > 0.006 then
		(instance :: any)[property] = value
	end
end

local flashBoost = 0 -- lightning, set per frame by the lightning code, added when writing

local function applyLook(look: LightingProfiles.Look, tier: LightingProfiles.Tier)
	local f = flashBoost
	setNumber(Lighting, "ClockTime", look.hour % 24, 0.0005)
	setNumber(Lighting, "Brightness", look.sun, 0.01)
	setNumber(Lighting, "ExposureCompensation", look.exposure + f * 0.9, 0.01)
	local fill = LightState.covered * 0.1 -- weak bounce light under a ceiling
	local ambient = if fill > 0.005 then Color3.new(look.ambient.R + fill, look.ambient.G + fill, look.ambient.B + fill * 1.05) else look.ambient
	setColor(Lighting, "Ambient", if f > 0.01 then ambient:Lerp(Color3.fromRGB(170, 182, 210), f * 0.35) else ambient)
	setColor(Lighting, "OutdoorAmbient", if f > 0.01 then look.outdoorAmbient:Lerp(Color3.fromRGB(190, 200, 225), f * 0.45) else look.outdoorAmbient)
	setColor(Lighting, "ColorShift_Top", look.shiftTop)
	setNumber(Lighting, "EnvironmentDiffuseScale", look.diffuse, 0.01)
	setNumber(Lighting, "EnvironmentSpecularScale", look.specular, 0.01)
	-- soft shadows under cloud, crisper under a clear sun
	setNumber(Lighting, "ShadowSoftness", math.clamp(0.18 + (look.cloudCover - 0.4) * 1.2, 0.15, 0.85), 0.02)

	setColor(atmosphere, "Color", look.atmColor)
	setColor(atmosphere, "Decay", look.atmDecay)
	setNumber(atmosphere, "Density", math.clamp(look.atmDensity, 0, 0.85), 0.004)
	setNumber(atmosphere, "Haze", look.atmHaze, 0.02)
	setNumber(atmosphere, "Offset", look.atmOffset, 0.02)
	setNumber(atmosphere, "Glare", look.atmGlare, 0.02)

	setNumber(clouds, "Cover", look.cloudCover, 0.005)
	setNumber(clouds, "Density", look.cloudDensity, 0.01)
	setColor(clouds, "Color", look.cloudColor)

	setNumber(grade, "Brightness", look.ccBrightness, 0.004)
	setNumber(grade, "Contrast", look.ccContrast, 0.004)
	setNumber(grade, "Saturation", look.ccSaturation, 0.004)
	setColor(grade, "TintColor", look.ccTint)
	bloom.Enabled = tier.post
	if tier.post then
		setNumber(bloom, "Intensity", look.bloom, 0.01)
	end

	local stars = math.floor(look.stars / 50) * 50
	if sky.StarCount ~= stars then
		sky.StarCount = stars
	end
end

-- Lightning --------------------------------------------------------------------------------------------------------
-- A strike is decided from server time in 6 second buckets: same bucket, same hash, same strike on every client.

local BUCKET = 6
local THUNDER_SPEED = 330 -- studs per second (sound is slower than light, on purpose)

local function hash(n: number): number
	local x = math.sin(n * 12.9898) * 43758.5453
	return x - math.floor(x)
end

type Strike = { time: number, distance: number, power: number, pulses: { number } }
local strikes: { [number]: Strike | boolean } = {} -- false = looked, no strike in that bucket

local function strikeFor(bucket: number): Strike?
	local cached = strikes[bucket]
	if cached ~= nil then
		return if typeof(cached) == "table" then cached else nil
	end
	local made: Strike? = nil
	if hash(bucket) < 0.6 then
		local distance = 180 + hash(bucket + 0.3) * 2300
		local time = bucket * BUCKET + hash(bucket + 0.1) * (BUCKET - 1)
		local pulses = { 0, 0.2 }
		if hash(bucket + 0.7) > 0.7 then
			table.insert(pulses, 0.6)
		end
		made = { time = time, distance = distance, power = math.clamp(1.15 - distance / 2200, 0.3, 1), pulses = pulses }
	end
	strikes[bucket - 8] = nil
	strikes[bucket] = if made then made else false
	return made
end

local reduced = GuiService.ReducedMotionEnabled
GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
	reduced = GuiService.ReducedMotionEnabled
end)

local thunderDone: { [number]: boolean } = {}

-- Flash level 0..1 at server time `now`. At most 3 flashes in any second; one gentle pulse when reduced motion is on.
local function flashAt(now: number): number
	local best = 0
	local bucket = math.floor(now / BUCKET)
	for b = bucket - 1, bucket do
		local strike = strikeFor(b)
		if strike then
			local pulses: { number } = if reduced then { 0 } else strike.pulses
			for i, offset in pulses do
				local dt = now - (strike.time + offset)
				if dt >= 0 and dt < 0.7 then
					local amp = strike.power * (if i == 1 then 1 else 0.55)
					local level
					if reduced then
						level = 0.3 * amp * math.sin(math.pi * math.clamp(dt / 0.7, 0, 1)) -- one slow soft pulse
					else
						level = amp * (if dt < 0.04 then dt / 0.04 else math.exp(-(dt - 0.04) / 0.11))
					end
					best = math.max(best, level)
				end
			end
			-- thunder is handed to the sound system once, when its delay is up
			local arrive = strike.time + strike.distance / THUNDER_SPEED
			if now >= arrive and now < arrive + 1 and not thunderDone[b] then
				thunderDone[b] = true
				thunderDone[b - 6] = nil
				local fire = LightState.thunder
				if fire then
					fire(strike.distance, strike.power)
				end
			end
		end
	end
	return best
end

-- Main loop ---------------------------------------------------------------------------------------------------------

local look = LightingProfiles.evaluate(12, weatherMix, LightState.env)
LightState.look = look
local first = true
local accumulator = 0
local lastStepClock = os.clock()
local envTarget: LightingProfiles.EnvMix = { urban = 0, suburban = 0, industrial = 0, rural = 1, coastal = 0, power = 1 }

local function step()
	local clock = os.clock()
	local dt = math.min(clock - lastStepClock, 1)
	lastStepClock = clock
	local tier = GraphicsQuality.tier()
	local camera = workspace.CurrentCamera
	local position = if camera then camera.CFrame.Position else Vector3.zero
	local now = workspace:GetServerTimeNow()

	local offset = attrNumber("ClockOffset") or 0
	local hour = attrNumber("DebugHour") or Weather.clockAt(now, offset)
	LightState.wetness = readWeather(now)

	-- Place: weights from where the camera is, smoothed so crossing a zone is a blend (first step snaps)
	local debugEnv = attrString("DebugEnv")
	if debugEnv then
		for _, name in ENV_NAMES do
			envTarget[name] = if name == debugEnv then 1 else 0
		end
	else
		LightingProfiles.environmentAt(position.X, position.Z, envTarget)
	end
	local powerTarget = attrNumber("DebugPower") or readPower(position)
	checkCover(position)
	LightState.covered = LightState.covered + (coverTarget - LightState.covered) * (if first then 1 else 1 - math.exp(-dt * 3))
	local env = LightState.env
	local k = if first then 1 else 1 - math.exp(-dt * 2.2)
	for _, name in ENV_NAMES do
		env[name] = (env[name] :: number) + ((envTarget[name] :: number) - (env[name] :: number)) * k
	end
	local kp = if first then 1 else 1 - math.exp(-dt * 0.6)
	env.power = (env.power :: number) + (powerTarget - (env.power :: number)) * kp

	LightingProfiles.evaluate(hour, weatherMix, env, look)
	setNumber(Lighting, "ClockTime", look.hour % 24, 0.0005) -- always: the server also writes ClockTime now and then
	if workspace:GetAttribute("DebugFreeze") ~= true then
		applyLook(look, tier)
	end

	LightState.hour = hour
	LightState.weather = weatherMix.b
	LightState.storm = weatherMix.storm
	LightState.tier = tier
	LightState.cameraPos = position
	LightState.step += 1
	first = false

	-- Rain and snow rates
	local rate = tier.rainScale
	local wind = look.windy
	local open = 1 - LightState.covered
	local rainRate = if look.rain < 5 then 0 else look.rain * RAIN_DENSITY * rate * open
	local snowRate = if look.snow < 5 then 0 else look.snow * rate * open
	if rain.Rate ~= rainRate then
		rain.Rate = rainRate
	end
	if snow.Rate ~= snowRate then
		snow.Rate = snowRate
	end
	rain.Acceleration = Vector3.new(wind * 14, 0, wind * 6) -- slant with the wind
	snow.Acceleration = Vector3.new(wind * 5, 0, wind * 2)
end

local stormActive = false
RunService.Heartbeat:Connect(function(dt: number)
	local tier = LightState.tier
	accumulator += dt
	if accumulator >= 1 / tier.stepHz or first then
		accumulator = 0
		step()
	end

	local camera = workspace.CurrentCamera
	if camera then
		local p = camera.CFrame.Position
		rainBox.CFrame = CFrame.new(p.X, p.Y + 38, p.Z)
	end

	-- Lightning runs per frame, but only while the storm look is on (or just ended)
	if tier.lightning and LightState.storm > 0.25 then
		stormActive = true
		local f = flashAt(workspace:GetServerTimeNow()) * math.clamp((LightState.storm - 0.25) / 0.5, 0, 1)
		if f ~= flashBoost and workspace:GetAttribute("DebugFreeze") ~= true then
			flashBoost = f
			LightState.flash = f
			applyLook(look, tier)
		end
	elseif stormActive then
		stormActive = false
		flashBoost = 0
		LightState.flash = 0
		applyLook(look, tier)
	end
end)

step()
