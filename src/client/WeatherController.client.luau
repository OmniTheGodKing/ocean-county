--!strict
-- Renders the server's clock and weather: sky time, clouds, haze, rain and snow around the camera.
-- Rain and haze scale down on low graphics settings so phones stay smooth.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Weather = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weather"))

local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
if not atmosphere then
	local a = Instance.new("Atmosphere")
	a.Color = Color3.fromRGB(199, 210, 225)
	a.Decay = Color3.fromRGB(106, 112, 125)
	a.Glare = 0
	a.Parent = Lighting
	atmosphere = a
end
local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
if not clouds then
	local c = Instance.new("Clouds")
	c.Parent = workspace.Terrain
	clouds = c
end
local baseBrightness = Lighting.Brightness

-- Rain: an invisible box that follows the camera and drops streaks
local rainBox = Instance.new("Part")
rainBox.Name = "RainBox"
rainBox.Anchored = true
rainBox.CanCollide = false
rainBox.CanQuery = false
rainBox.CanTouch = false
rainBox.Transparency = 1
rainBox.Size = Vector3.new(120, 1, 120)
rainBox.Parent = workspace
local rain = Instance.new("ParticleEmitter")
rain.Color = ColorSequence.new(Color3.fromRGB(190, 205, 225))
rain.LightEmission = 0.2
rain.Transparency = NumberSequence.new(0.35)
rain.Size = NumberSequence.new(0.08)
rain.Squash = NumberSequence.new(4) -- stretch into streaks
rain.Lifetime = NumberRange.new(0.8, 1.1)
rain.Speed = NumberRange.new(70, 85)
rain.EmissionDirection = Enum.NormalId.Bottom
rain.Orientation = Enum.ParticleOrientation.VelocityParallel
rain.Rate = 0
rain.Parent = rainBox

-- Snow: slow, fat flakes from the same box
local snow = Instance.new("ParticleEmitter")
snow.Color = ColorSequence.new(Color3.fromRGB(245, 248, 255))
snow.LightEmission = 0.1
snow.Transparency = NumberSequence.new(0.1)
snow.Size = NumberSequence.new(0.35)
snow.Lifetime = NumberRange.new(4, 5)
snow.Speed = NumberRange.new(9, 13)
snow.SpreadAngle = Vector2.new(25, 25)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.Rate = 0
snow.Parent = rainBox

local function qualityScale(): number
	local ok, level = pcall(function()
		return UserSettings().GameSettings.SavedQualityLevel.Value
	end)
	if not ok or level == 0 then
		return 1 -- automatic
	end
	return math.clamp(level / 10, 0.25, 1)
end

local looks = Weather.looks
local CLEAR = looks["clear"]
local current: Weather.Look = table.clone(CLEAR)
local quality = qualityScale()
local lastQualityCheck = 0

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

RunService.RenderStepped:Connect(function(dt: number)
	local offset = workspace:GetAttribute("ClockOffset")
	Lighting.ClockTime = Weather.clockAt(workspace:GetServerTimeNow(), if typeof(offset) == "number" then offset else 0)

	local kind = workspace:GetAttribute("Weather")
	local target = (if typeof(kind) == "string" then looks[kind] else nil) or CLEAR
	local t = math.clamp(dt / Weather.TRANSITION, 0, 1)
	current.cloudCover = lerp(current.cloudCover, target.cloudCover, t)
	current.density = lerp(current.density, target.density, t)
	current.haze = lerp(current.haze, target.haze, t)
	current.rain = lerp(current.rain, target.rain, t * 3)
	current.snow = lerp(current.snow, target.snow, t * 3)
	current.brightness = lerp(current.brightness, target.brightness, t)

	if os.clock() - lastQualityCheck > 5 then
		lastQualityCheck = os.clock()
		quality = qualityScale()
	end

	clouds.Cover = current.cloudCover
	clouds.Density = 0.5 + current.cloudCover * 0.3
	atmosphere.Density = current.density * (0.6 + 0.4 * quality)
	atmosphere.Haze = current.haze
	Lighting.Brightness = baseBrightness * current.brightness
	rain.Rate = if current.rain < 5 then 0 else current.rain * quality
	snow.Rate = if current.snow < 5 then 0 else current.snow * quality

	local camera = workspace.CurrentCamera
	if camera then
		rainBox.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 40, 0))
	end
end)
