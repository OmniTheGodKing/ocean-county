--!strict
-- Owns the county clock and weather. Clients render it (WeatherController).
--   workspace attributes: Weather (kind), ClockOffset (seconds, for admin :time)
-- The server also keeps Lighting.ClockTime roughly right for anything server-side that reads it.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weather = require(ReplicatedStorage.Shared.Weather)

local WeatherService = {}

local rng = Random.new()

function WeatherService.set(kind: Weather.Kind)
	if Weather.looks[kind] then
		workspace:SetAttribute("Weather", kind)
	end
end

function WeatherService.setHour(hour: number)
	workspace:SetAttribute("ClockOffset", Weather.offsetFor(workspace:GetServerTimeNow(), hour))
end

function WeatherService.isRaining(): boolean
	local kind = workspace:GetAttribute("Weather")
	return kind == "light_rain" or kind == "heavy_rain"
end

function WeatherService.start()
	workspace:SetAttribute("ClockOffset", workspace:GetAttribute("ClockOffset") or 0)
	WeatherService.set("clear")

	task.spawn(function()
		while true do
			task.wait(Weather.CHANGE_INTERVAL)
			WeatherService.set(Weather.roll(rng))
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
