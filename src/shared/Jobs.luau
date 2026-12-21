--!strict
-- Civilian jobs. Pick one at the Job Center. Pay numbers and targets live in Economy.
--   spot jobs:     hold F at a work spot (WorkSpot tag with matching Job attribute), get paid, spot cools down
--   route jobs:    drive the job vehicle to each stop, stop there for `dwell` seconds; pay grows with leg length
--   tow job:       contracts come from TowService (wrecks, abandoned cars, player requests, police impounds); hook up and drop at the Impound lot or Repair Bay
--   mechanic job:  repair orders from MechanicService (player cars at the Repair Bay, towed-in cars, NPC customers)
--   public works:  road and grid work from PublicWorksService / PowerService / RoadService (weather damage, plowing, routine upkeep)

local Economy = require(script.Parent.Economy)

export type Job = {
	id: string,
	name: string,
	kind: "spot" | "route" | "tow" | "mechanic" | "publicworks",
	slots: number, -- how many players can work it at once
	pay: number, -- per spot / per stop (typical) / per tow / per repair (typical)
	hold: number?, -- spot jobs: seconds to hold
	vehicle: string?, -- route jobs: vehicle id you must be driving
	stops: string?, -- route jobs: tag of the stops
	dwell: number?, -- route jobs: seconds you must sit stopped at the stop
	description: string,
}

local list: { Job } = {
	{ id = "Trucker", slots = 8, name = "Trucker", kind = "route", pay = Economy.ROUTE_PAY.Trucker.typical, vehicle = "BoxTruck", stops = "DropPoint", dwell = 8, description = "Deliver freight around the county. Spawn a Box Truck. Longer runs pay more." },
	{ id = "Bus", slots = 4, name = "Bus Driver", kind = "route", pay = Economy.ROUTE_PAY.Bus.typical, vehicle = "Bus", stops = "BusStop", dwell = 7, description = "Run the Greenville bus route. Spawn a City Bus. Stop at each stop." },
	{ id = "Taxi", slots = 6, name = "Taxi Driver", kind = "route", pay = Economy.ROUTE_PAY.Taxi.typical, vehicle = "Taxi", stops = "DropPoint", dwell = 5, description = "Drop fares around the county. Spawn a Taxi. Longer fares pay more." },
	{ id = "Tow", slots = 5, name = "Tow Operator", kind = "tow", pay = Economy.TOW_PAY, vehicle = "TowTruck", description = "Clear wrecks, abandoned cars, police impounds and player tow requests. Spawn a Tow Truck." },
	{ id = "Stocker", slots = 6, name = "Store Stocker", kind = "spot", pay = Economy.TASK_PAY.Stocker, hold = 6, description = "Stock shelves at Quik Mart." },
	{ id = "Mechanic", slots = 5, name = "Mechanic", kind = "mechanic", pay = Economy.MECHANIC_TYPICAL_PAY, description = "Take repair orders at Greenville Auto Repair: diagnose, then repair. Customers pay on completion." },
	{ id = "PublicWorks", slots = 6, name = "Public Works", kind = "publicworks", pay = Economy.PUBLICWORKS_TYPICAL_PAY, description = "County roads and power: restore outages, clear debris, plow snow, fix potholes and streetlights. Spawn the Plow Truck at the Public Works depot." },
	{ id = "Construction", slots = 8, name = "Construction Worker", kind = "spot", pay = Economy.TASK_PAY.Construction, hold = 8, description = "Work the construction site downtown." },
	{ id = "Farmer", slots = 8, name = "Farmer", kind = "spot", pay = Economy.TASK_PAY.Farmer, hold = 7, description = "Harvest crops at the farm plots." },
	{ id = "Logger", slots = 8, name = "Logger", kind = "spot", pay = Economy.TASK_PAY.Logger, hold = 8, description = "Cut timber at the logging site." },
}

local byId: { [string]: Job } = {}
for _, job in list do
	byId[job.id] = job
end

return {
	list = list,
	byId = byId,
	SPOT_COOLDOWN = 25, -- seconds before the same person can work the same spot again
	STOP_RADIUS = 22, -- how close the vehicle has to get to a stop
}
