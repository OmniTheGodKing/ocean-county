--!strict
-- Server entry point. Order matters: the map first (spawns, jail, tags), then data,
-- then systems that fill loadouts, then teams (which hands loadouts out).

local AcademyService = require(script.Parent.AcademyService)
local AdminService = require(script.Parent.AdminService)
local ModerationService = require(script.Parent.ModerationService)
local CrimeService = require(script.Parent.CrimeService)
local CustomizationService = require(script.Parent.CustomizationService)
local CuffService = require(script.Parent.CuffService)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local HousingService = require(script.Parent.HousingService)
local IncidentService = require(script.Parent.IncidentService)
local FireService = require(script.Parent.FireService)
local JailService = require(script.Parent.JailService)
local JobService = require(script.Parent.JobService)
local ProgressionService = require(script.Parent.ProgressionService)
local RadioService = require(script.Parent.RadioService)
local MapBuilder = require(script.Parent.MapBuilder)
local MedicalService = require(script.Parent.MedicalService)
local PursuitService = require(script.Parent.PursuitService)
local BodyCamService = require(script.Parent.BodyCamService)
local TrafficStopService = require(script.Parent.TrafficStopService)
local TeamService = require(script.Parent.TeamService)
local TowService = require(script.Parent.TowService)
local VehicleService = require(script.Parent.VehicleService)
local WeaponService = require(script.Parent.WeaponService)
local WeatherService = require(script.Parent.WeatherService)

local function start(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn(`[Main] {name} failed to start: {err}`)
	end
end

start("MapBuilder", MapBuilder.start)
start("WeatherService", WeatherService.start)
start("DataService", DataService.start)
start("CuffService", CuffService.start)
start("JailService", function()
	JailService.start({
		release = CuffService.release,
		isCuffed = CuffService.isCuffed,
	})
end)
CuffService.onLeftWhileCuffed = JailService.onLeftWhileCuffed
start("IncidentService", IncidentService.start)
start("DispatchService", DispatchService.start)
start("RadioService", RadioService.start)
start("ProgressionService", ProgressionService.start)
start("AcademyService", AcademyService.start)
start("CrimeService", CrimeService.start)
start("TrafficStopService", TrafficStopService.start)
start("PursuitService", PursuitService.start)
start("BodyCamService", BodyCamService.start)
start("WeaponService", WeaponService.start)
start("VehicleService", VehicleService.start)
start("CustomizationService", CustomizationService.start)
start("HousingService", HousingService.start)
start("JobService", JobService.start)
start("TowService", TowService.start)
start("FireService", FireService.start)
start("MedicalService", MedicalService.start)
start("ModerationService", ModerationService.start)
start("AdminService", AdminService.start)
start("TeamService", TeamService.start)
print("[Main] Ocean County server ready")
