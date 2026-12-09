--!strict
-- Civilian jobs. Pick one at the Job Center.
--   spot jobs:  hold F at a work spot (WorkSpot tag with matching Job attribute), get paid, spot cools down
--   route jobs: drive the job vehicle to each stop the game gives you
--   tow job:    contracts come from TowService (wrecks, abandoned cars, player requests, police impounds); hook up and drop at the Impound lot or Repair Bay

export type Job = {
	id: string,
	name: string,
	kind: "spot" | "route" | "tow",
	pay: number, -- per spot / per stop / per tow
	hold: number?, -- spot jobs: seconds to hold
	vehicle: string?, -- route jobs: vehicle id you must be driving
	stops: string?, -- route jobs: tag of the stops
	description: string,
}

local list: { Job } = {
	{ id = "Trucker", name = "Trucker", kind = "route", pay = 350, vehicle = "BoxTruck", stops = "DropPoint", description = "Deliver freight around the county. Spawn a Box Truck." },
	{ id = "Bus", name = "Bus Driver", kind = "route", pay = 140, vehicle = "Bus", stops = "BusStop", description = "Run the Greenville bus route. Spawn a City Bus." },
	{ id = "Taxi", name = "Taxi Driver", kind = "route", pay = 220, vehicle = "Taxi", stops = "DropPoint", description = "Pick up fares and drop them off. Spawn a Taxi." },
	{ id = "Tow", name = "Tow Operator", kind = "tow", pay = 250, vehicle = "TowTruck", description = "Clear wrecks, abandoned cars, police impounds and player tow requests. Spawn a Tow Truck." },
	{ id = "Stocker", name = "Store Stocker", kind = "spot", pay = 60, hold = 3, description = "Stock shelves at Quik Mart." },
	{ id = "Mechanic", name = "Mechanic", kind = "spot", pay = 95, hold = 5, description = "Fix cars at Greenville Auto Repair." },
	{ id = "Construction", name = "Construction Worker", kind = "spot", pay = 85, hold = 4, description = "Work the construction site downtown." },
	{ id = "Farmer", name = "Farmer", kind = "spot", pay = 75, hold = 4, description = "Harvest crops in Hardenville." },
	{ id = "Logger", name = "Logger", kind = "spot", pay = 90, hold = 5, description = "Cut timber in Millbrook." },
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
