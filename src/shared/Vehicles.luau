--!strict
-- Every vehicle you can spawn. price = 0 means free for the listed teams.
-- Civilians buy the rest once at Greenville Motors and keep them.
-- body picks the shape VehicleService builds. Speeds are studs per second.

export type Body = "sedan" | "suv" | "pickup" | "sports" | "box" | "bus" | "engine"

export type VehicleConfig = {
	id: string,
	name: string,
	teams: { string },
	price: number,
	body: Body,
	color: Color3,
	accent: Color3?, -- doors / stripe
	lightbar: boolean, -- police-style lights (L) and siren (H)
	maxSpeed: number,
	job: string?, -- only players with this civilian Job can spawn it (job vehicles)
}

local POLICE = Color3.fromRGB(25, 35, 70)
local WHITE = Color3.fromRGB(235, 235, 235)

local list: { VehicleConfig } = {
	-- Greenville PD
	{ id = "GPD_Sedan", name = "GPD Patrol Sedan", teams = { "GPD" }, price = 0, body = "sedan", color = POLICE, accent = WHITE, lightbar = true, maxSpeed = 120 },
	{ id = "GPD_SUV", name = "GPD Patrol SUV", teams = { "GPD" }, price = 0, body = "suv", color = POLICE, accent = WHITE, lightbar = true, maxSpeed = 110 },
	-- Sheriff
	{ id = "OCSO_Sedan", name = "OCSO Patrol Sedan", teams = { "OCSO" }, price = 0, body = "sedan", color = Color3.fromRGB(95, 70, 45), accent = Color3.fromRGB(215, 195, 150), lightbar = true, maxSpeed = 120 },
	{ id = "OCSO_SUV", name = "OCSO Patrol SUV", teams = { "OCSO" }, price = 0, body = "suv", color = Color3.fromRGB(95, 70, 45), accent = Color3.fromRGB(215, 195, 150), lightbar = true, maxSpeed = 110 },
	-- Highway Patrol
	{ id = "CSHP_Interceptor", name = "CSHP Interceptor", teams = { "CSHP" }, price = 0, body = "sedan", color = Color3.fromRGB(20, 20, 22), accent = Color3.fromRGB(160, 160, 165), lightbar = true, maxSpeed = 140 },
	{ id = "CSHP_SUV", name = "CSHP Patrol SUV", teams = { "CSHP" }, price = 0, body = "suv", color = Color3.fromRGB(20, 20, 22), accent = Color3.fromRGB(160, 160, 165), lightbar = true, maxSpeed = 120 },
	-- SBI
	{ id = "SBI_Unmarked", name = "SBI Unmarked", teams = { "SBI" }, price = 0, body = "sedan", color = Color3.fromRGB(30, 30, 32), lightbar = true, maxSpeed = 130 },
	-- Fire / EMS
	{ id = "OCFD_Engine", name = "OCFD Engine", teams = { "OCFD" }, price = 0, body = "engine", color = Color3.fromRGB(180, 25, 25), accent = WHITE, lightbar = true, maxSpeed = 85 },
	{ id = "OCEMS_Ambulance", name = "OCEMS Ambulance", teams = { "OCEMS" }, price = 0, body = "box", color = WHITE, accent = Color3.fromRGB(230, 120, 20), lightbar = true, maxSpeed = 100 },

	-- Civilian: free
	{ id = "Sedan", name = "Family Sedan", teams = { "Civilian" }, price = 0, body = "sedan", color = Color3.fromRGB(120, 130, 140), maxSpeed = 95, lightbar = false },
	{ id = "Taxi", name = "Taxi", teams = { "Civilian" }, price = 0, body = "sedan", color = Color3.fromRGB(240, 190, 20), maxSpeed = 95, lightbar = false },
	{ id = "BoxTruck", name = "Box Truck (trucking)", teams = { "Civilian" }, price = 0, body = "box", color = WHITE, maxSpeed = 80, lightbar = false },
	{ id = "Bus", name = "City Bus", teams = { "Civilian" }, price = 0, body = "bus", color = Color3.fromRGB(30, 100, 180), accent = WHITE, maxSpeed = 75, lightbar = false },
	{ id = "TowTruck", name = "Tow Truck", teams = { "Civilian" }, price = 0, body = "pickup", color = Color3.fromRGB(240, 140, 20), accent = Color3.fromRGB(35, 35, 38), maxSpeed = 90, lightbar = false },
	{ id = "PlowTruck", name = "Plow Truck", teams = { "Civilian" }, price = 0, body = "pickup", color = Color3.fromRGB(235, 190, 30), accent = Color3.fromRGB(35, 35, 38), maxSpeed = 70, lightbar = false, job = "PublicWorks" },
	-- Civilian: buy at Greenville Motors
	{ id = "EconomySedan", name = "Economy Sedan", teams = { "Civilian" }, price = 3500, body = "sedan", color = Color3.fromRGB(190, 175, 140), maxSpeed = 90, lightbar = false },
	{ id = "FamilySedan", name = "Family Sedan LX", teams = { "Civilian" }, price = 5000, body = "sedan", color = Color3.fromRGB(60, 110, 120), maxSpeed = 95, lightbar = false },
	{ id = "Pickup", name = "Pickup Truck", teams = { "Civilian" }, price = 6000, body = "pickup", color = Color3.fromRGB(140, 30, 30), maxSpeed = 105, lightbar = false },
	{ id = "SUV", name = "SUV", teams = { "Civilian" }, price = 9000, body = "suv", color = Color3.fromRGB(40, 60, 45), maxSpeed = 105, lightbar = false },
	{ id = "Sports", name = "Sports Coupe", teams = { "Civilian" }, price = 28000, body = "sports", color = Color3.fromRGB(20, 80, 200), maxSpeed = 150, lightbar = false },
	{ id = "LuxurySedan", name = "Luxury Sedan", teams = { "Civilian" }, price = 35000, body = "sedan", color = Color3.fromRGB(25, 25, 30), maxSpeed = 130, lightbar = false },
}

local byId: { [string]: VehicleConfig } = {}
for _, v in list do
	byId[v.id] = v
end

local function allowed(v: VehicleConfig, teamId: string): boolean
	return table.find(v.teams, teamId) ~= nil
end

-- Cars the Mod Shop works on: the free starter Sedan and anything bought at Greenville Motors.
-- (Taxi, bus, box truck, tow truck and plow truck are job vehicles.)
local function customizable(v: VehicleConfig): boolean
	return table.find(v.teams, "Civilian") ~= nil and (v.price > 0 or v.id == "Sedan")
end

-- Cars that burn fuel and take crash damage: the same personal civilian cars the Mod Shop works on.
-- Agency vehicles and job vehicles (Taxi, Bus, BoxTruck, TowTruck, PlowTruck) are exempt from both.
local function usesCare(v: VehicleConfig): boolean
	return customizable(v)
end

return {
	list = list,
	customizable = customizable,
	usesCare = usesCare,
	byId = byId,
	allowed = allowed,
	SPAWN_RANGE = 50, -- how close to a vehicle pad you must be
	SPAWN_COOLDOWN = 20, -- seconds between spawns per player
	-- Paste a siren sound id here (rbxassetid://...) to turn sirens on. Empty = lights only.
	SIREN_SOUND = "",
}
