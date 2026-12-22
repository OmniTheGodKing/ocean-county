--!strict
-- The in-process bus for the lighting pass. WeatherController (the only writer of Lighting and friends) fills this in
-- every step; StreetlightController, WindowLights, WetRoads, EmergencyGlow and AmbienceController read it, so
-- every effect agrees on the hour, the weather, the place and the power. Nothing here touches the world.

local LightingProfiles = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("LightingProfiles"))

local LightState = {
	look = nil :: LightingProfiles.Look?, -- the latest evaluated look (same table, updated in place)
	env = { urban = 0, suburban = 0, industrial = 0, rural = 1, coastal = 0, power = 1 } :: LightingProfiles.EnvMix,
	tier = LightingProfiles.tiers.high :: LightingProfiles.Tier,
	hour = 12,
	weather = "clear",
	storm = 0, -- 0..1 thunderstorm look
	wetness = 0, -- 0..1 how wet the roads look
	flash = 0, -- 0..1 lightning flash envelope, for the few things that react to it
	powerOut = {} :: { [string]: boolean }, -- district ids that are out
	backup = {} :: { Vector3 }, -- backup-power anchors (hospital, stations, jail)
	cameraPos = Vector3.zero,
	covered = 0, -- 0..1 the player is under a roof or ceiling (no rain or snow falls there, interiors get a little bounce fill)
	thunder = nil :: ((distance: number, power: number) -> ())?, -- set by AmbienceController; called once per strike when the sound arrives
	step = 0, -- increments every look step; consumers can cheaply tell if something moved
}

return LightState
