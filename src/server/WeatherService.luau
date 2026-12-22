--!strict
-- Owns the county clock and weather. Clients render it (WeatherController); PowerService and RoadService
-- turn weather rolls into work (Phase 4) through WeatherService.onChanged.
--   workspace attributes: Weather (kind), RoadWet (0 dry, 1 light rain, 2 heavy rain or snow), ClockOffset (seconds, for admin :time)
--   Look-only attributes (clients work out blends from these and server time, so a late joiner sees the same sky):
--     WeatherPrev (kind before the last change), WeatherChangedAt (server time of that change),
--     Storm (thunderstorm look, only ever true during heavy rain), WeatherPrevStorm (storm amount 0..1 on screen at the change),
--     WeatherPrevMid + WeatherPrevT (second kind in the starting look when a blend was cut short), WeatherPrevWet (road wetness at the change)
-- The server also keeps Lighting.ClockTime roughly right for anything server-side that reads it.
--
--   WeatherService.set(kind, rolled?, storm?) -- rolled = true only for the timed random roll (admin sets pass nothing)
--                                              storm: nil = decide (a rolled heavy rain is a thunderstorm 6 times in 10)
--   WeatherService.onChanged(fn(kind, rolled))
--   WeatherService.kind() / isRaining() / isSnowing() / isCalm()

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LightingProfiles = require(ReplicatedStorage.Shared.LightingProfiles)
local Weather = require(ReplicatedStorage.Shared.Weather)

local WeatherService = {}

local rng = Random.new()
local changedCallbacks: { (Weather.Kind, boolean) -> () } = {}

function WeatherService.kind(): string
	local kind = workspace:GetAttribute("Weather")
	return if typeof(kind) == "string" then kind else "clear"
end

function WeatherService.onChanged(fn: (Weather.Kind, boolean) -> ())
	table.insert(changedCallbacks, fn)
end

-- The look on screen right now, as the start of the next blend. A change that cuts an earlier blend short must
-- start from what players see, not jump to an end state: publish the one or two kinds still showing (weights
-- renormalised, a third kind that is nearly gone is dropped), the storm amount and the road wetness at this moment.
local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function startState(now: number): (string, string?, number, number, number)
	local current = WeatherService.kind()
	local prev = workspace:GetAttribute("WeatherPrev")
	local changedAt = workspace:GetAttribute("WeatherChangedAt")
	local prevMid = workspace:GetAttribute("WeatherPrevMid")
	local prevT = workspace:GetAttribute("WeatherPrevT")
	local prevStorm = workspace:GetAttribute("WeatherPrevStorm")
	local prevWet = workspace:GetAttribute("WeatherPrevWet")
	local stormNow = if workspace:GetAttribute("Storm") == true then 1 else 0
	if typeof(prev) ~= "string" or typeof(changedAt) ~= "number" then
		return current, nil, 0, stormNow, 0
	end
	local t = math.clamp((now - changedAt) / Weather.TRANSITION, 0, 1)
	local wt = smooth(t)
	local stormBefore = if typeof(prevStorm) == "number" then prevStorm elseif prevStorm == true then 1 else 0
	local storm = stormBefore + (stormNow - stormBefore) * wt
	local wet = LightingProfiles.wetness(now, current, prev, changedAt, if typeof(prevWet) == "number" then prevWet else nil)
	if t >= 1 then
		return current, nil, 0, storm, wet
	end
	-- weights of the three kinds that can still be showing
	local mid = if typeof(prevMid) == "string" then prevMid else prev
	local midT = if typeof(prevT) == "number" then prevT else 0
	local weights: { [string]: number } = {}
	weights[prev] = (weights[prev] or 0) + (1 - midT) * (1 - wt)
	weights[mid] = (weights[mid] or 0) + midT * (1 - wt)
	weights[current] = (weights[current] or 0) + wt
	local first, second, w1, w2 = current, nil :: string?, 0, 0
	for kind, w in weights do
		if w > w1 then
			second, w2 = first, w1
			first, w1 = kind, w
		elseif w > w2 and kind ~= first then
			second, w2 = kind, w
		end
	end
	if second == nil or w2 < 0.03 then
		return first, nil, 0, storm, wet
	end
	return first, second, w2 / (w1 + w2), storm, wet
end

function WeatherService.set(kind: Weather.Kind, rolled: boolean?, storm: boolean?)
	if Weather.looks[kind] then
		local now = workspace:GetServerTimeNow()
		local prev, prevMid, prevT, prevStorm, prevWet = startState(now)
		local isStorm = false
		if kind == "heavy_rain" then
			isStorm = if storm ~= nil then storm else (rolled == true and rng:NextNumber() < 0.6)
		end
		workspace:SetAttribute("WeatherPrev", prev)
		workspace:SetAttribute("WeatherPrevMid", prevMid)
		workspace:SetAttribute("WeatherPrevT", prevT)
		workspace:SetAttribute("WeatherPrevStorm", prevStorm)
		workspace:SetAttribute("WeatherPrevWet", prevWet)
		workspace:SetAttribute("WeatherChangedAt", now)
		workspace:SetAttribute("Storm", isStorm)
		workspace:SetAttribute("Weather", kind)
		workspace:SetAttribute("RoadWet", Weather.wetLevels[kind] or 0)
		for _, fn in changedCallbacks do
			task.spawn(fn, kind, rolled == true)
		end
	end
end

function WeatherService.setHour(hour: number)
	workspace:SetAttribute("ClockOffset", Weather.offsetFor(workspace:GetServerTimeNow(), hour))
end

function WeatherService.isRaining(): boolean
	local kind = workspace:GetAttribute("Weather")
	return kind == "light_rain" or kind == "heavy_rain"
end

function WeatherService.isSnowing(): boolean
	return workspace:GetAttribute("Weather") == "snow"
end

-- Calm enough for routine road work: no heavy rain, no snow
function WeatherService.isCalm(): boolean
	local kind = WeatherService.kind()
	return kind ~= "heavy_rain" and kind ~= "snow"
end

function WeatherService.start()
	-- Studio adds two stray effects (Retro color grading, Bloom) to a fresh place. The client owns every post effect
	-- (WeatherController), so drop them. LightingStyle itself is set by default.project.json: scripts can't write it.
	Lighting.GeographicLatitude = 34.5 -- coastal North Carolina: sun height and day length
	for _, child in Lighting:GetChildren() do
		if child:IsA("ColorGradingEffect") or child:IsA("BloomEffect") then
			child:Destroy()
		end
	end
	workspace:SetAttribute("ClockOffset", workspace:GetAttribute("ClockOffset") or 0)
	WeatherService.set("clear")
	-- Nothing is changing at start: the look begins settled
	workspace:SetAttribute("WeatherChangedAt", workspace:GetServerTimeNow() - Weather.TRANSITION * 2)

	task.spawn(function()
		while true do
			task.wait(Weather.CHANGE_INTERVAL)
			WeatherService.set(Weather.roll(rng), true)
		end
	end)

	task.spawn(function()
		while true do
			local offset = workspace:GetAttribute("ClockOffset")
			Lighting.ClockTime = Weather.clockAt(workspace:GetServerTimeNow(), if typeof(offset) == "number" then offset else 0)
			task.wait(5)
		end
	end)
end

return WeatherService
