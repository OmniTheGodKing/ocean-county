--!strict
-- Owns the county clock and weather. Clients render it (WeatherController); PowerService and RoadService
-- turn weather rolls into work (Phase 4) through WeatherService.onChanged.
--   workspace attributes: Weather (kind), RoadWet (0 dry, 1 light rain, 2 heavy rain or snow), ClockOffset (seconds, for admin :time)
-- The server also keeps Lighting.ClockTime roughly right for anything server-side that reads it.
--
--   WeatherService.set(kind, rolled?)      -- rolled = true only for the timed random roll (admin sets pass nothing)
--   WeatherService.onChanged(fn(kind, rolled))
--   WeatherService.kind() / isRaining() / isSnowing() / isCalm()

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

function WeatherService.set(kind: Weather.Kind, rolled: boolean?)
	if Weather.looks[kind] then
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
	workspace:SetAttribute("ClockOffset", workspace:GetAttribute("ClockOffset") or 0)
	WeatherService.set("clear")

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
