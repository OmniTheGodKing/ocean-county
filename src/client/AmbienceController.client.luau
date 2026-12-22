--!strict
-- Location-sensitive ambient sound. A few looping beds (birds, night insects, surf, wind, rain) are mixed from the same
-- LightState the visuals use, so the mix follows the hour, weather and environment weights (urban, suburban, industrial,
-- rural, coastal) and a late joiner hears the right thing at once. Thunder arrives after the flash by distance / 330 studs/s.
--   * Beds are 2D AudioPlayers wired to one AudioDeviceOutput; volumes ease toward targets, a bed that is silent is stopped.
--   * Night insects only in warm months (April to October). Dec to Feb nights have none (no summer insects in winter).
--   * Rural is quiet by design: lowest wind and no hum; urban and industrial hum beds are left EMPTY (no free licensed asset
--     was found that sounded right), so those places read quieter than they should. See docs/DEPENDENCIES.md.
-- Audio ids: all Roblox Creator Store, free. See docs/DEPENDENCIES.md for creator and license notes.

local RunService = game:GetService("RunService")

local LightState = require(script.Parent:WaitForChild("LightState"))

local IDS: { [string]: string } = {
	birds = "rbxassetid://9117064941", -- Pro Sound Effects, quiet suburbs, birds
	birdsRural = "rbxassetid://9118752742", -- Pro Sound Effects, rural daytime birds
	insects = "rbxassetid://9112764040", -- Pro Sound Effects, crickets at night, suburban
	surf = "rbxassetid://9126201551", -- Pro Sound Effects, long waves rolling in
	wind = "rbxassetid://9113286782", -- Pro Sound Effects, light wind
	rain = "rbxassetid://9112854469", -- Pro Sound Effects, rain medium heavy loop
}
local THUNDER = { "rbxassetid://9120015808" } -- Pro Sound Effects "Thunder And Rain 1" (13 s, rolling claps)

type Bed = { player: AudioPlayer, volume: number, target: number, max: number }

local output = Instance.new("AudioDeviceOutput")
output.Name = "OC_AmbienceOut"
output.Parent = script

local function makePlayer(id: string, looping: boolean): AudioPlayer
	local p = Instance.new("AudioPlayer")
	local loose = p :: any -- AssetId is missing from the type database
	loose.AssetId = id
	p.Looping = looping
	p.Volume = 0
	p.Parent = script
	local wire = Instance.new("Wire")
	wire.SourceInstance = p
	wire.TargetInstance = output
	wire.Parent = p
	return p
end

local beds: { [string]: Bed } = {}
for name, id in IDS do
	local max = if name == "rain" then 0.55 elseif name == "wind" then 0.35 elseif name == "surf" then 0.5 else 0.4
	beds[name] = { player = makePlayer(id, true), volume = 0, target = 0, max = max }
end

local thunderPlayers: { AudioPlayer } = {}
for _, id in THUNDER do
	table.insert(thunderPlayers, makePlayer(id, false))
end
local thunderIndex = 0

-- WeatherController calls this when the thunder reaches the listener (distance delay already applied there)
LightState.thunder = function(distance: number, power: number)
	thunderIndex = thunderIndex % #thunderPlayers + 1
	local p = thunderPlayers[thunderIndex]
	p.Volume = math.clamp(power * (1.2 - distance / 4000), 0.15, 1)
	p.TimePosition = 0
	p:Play()
end

local function warmMonth(): boolean
	local month = tonumber(os.date("!%m") :: string) or 1
	return month >= 4 and month <= 10
end

local lastStep = -1
local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	local look = LightState.look
	if not look then
		return
	end
	-- retarget when the look moves
	if LightState.step ~= lastStep then
		lastStep = LightState.step
		local env = LightState.env
		local full = LightState.tier.ambience >= 2
		local day = 1 - look.dark
		local night = look.dark
		local rain = if LightState.weather == "heavy_rain" then 1 elseif LightState.weather == "light_rain" then 0.45 else 0
		local wet = math.max(rain, LightState.storm)
		local calm = (env.rural or 0) * 0.4 + (env.suburban or 0) * 0.7 + (env.coastal or 0) * 0.9 + (env.urban or 0) * 0.8 + (env.industrial or 0) * 0.8
		-- the mix follows the nearest place; rain blankets everything
		beds.rain.target = wet
		beds.wind.target = math.clamp(0.25 + 0.5 * wet + (env.coastal or 0) * 0.3 - (env.rural or 0) * 0.1 + (env.urban or 0) * 0.0, 0, 1) * calm
		local birdsWeight = ((env.suburban or 0) * 0.8 + (env.rural or 0) + (env.coastal or 0) * 0.5 + (env.urban or 0) * 0.15)
		local quiet = 1 - wet * 0.9
		beds.birds.target = if full then day * day * birdsWeight * (1 - (env.rural or 0)) * quiet else 0
		beds.birdsRural.target = if full then day * day * (env.rural or 0) * quiet else 0
		local warm = if warmMonth() then 1 else 0
		beds.insects.target = if full then night * warm * ((env.rural or 0) + (env.suburban or 0) * 0.7 + (env.coastal or 0) * 0.5 + (env.urban or 0) * 0.1 + (env.industrial or 0) * 0.1) * quiet else 0
		beds.surf.target = if full then (env.coastal or 0) * (0.6 + 0.4 * wet) else 0
	end
	-- ease volumes
	if acc >= 0.1 then
		local k = 1 - math.exp(-acc * 0.6)
		acc = 0
		for _, bed in beds do
			bed.volume += (bed.target - bed.volume) * k
			local want = bed.volume * bed.max
			if want < 0.004 then
				if bed.player.IsPlaying then
					bed.player:Stop()
				end
				bed.player.Volume = 0
			else
				bed.player.Volume = want
				if not bed.player.IsPlaying then
					bed.player:Play()
				end
			end
		end
	end
end)
