--!strict
-- Every vehicle you can spawn. price = 0 means free for the listed teams.
-- Civilians buy the rest once at Greenville Motors and keep them.
-- body picks the shape VehicleService builds. Speeds are studs per second.

export type Body = "sedan" | "suv" | "pickup" | "sports" | "box" | "bus" | "engine"

export type VehicleConfig = {
	id: string,
	name: string, -- agency + make and model, the same names the Blender models use
	role: string, -- what it is for, shown under the name
	teams: { string },
	price: number,
	body: Body,
	color: Color3,
	accent: Color3?, -- doors / stripe
	lightbar: boolean, -- police-style lights (L) and siren (H)
	maxSpeed: number,
	job: string?, -- only players with this civilian Job can spawn it (job vehicles)
	-- Blender mesh look (docs/VEHICLE_MODELS.md); used only when ServerStorage.VehicleModels has the mesh
	model: string?, -- model id, e.g. "calder_sentinel"
	livery: string?, -- which Livery_<name> mesh to keep
	decal: { text: string, color: Color3? }?, -- door / rear text (color defaults to accent)
	trim: Color3?, -- colour of LiveryTrim_<livery> parts (gold if unset)
	printed: boolean?, -- the mesh's markings are printed on it, so packages can't change the lettering
	crest: boolean?, -- county crest at the model's crestSpots (county agencies only, never GPD)
	altLight: Color3?, -- second emergency light color (LightBlue parts); fire and EMS use white
}

local NAVY = Color3.fromRGB(25, 35, 70)
local OCEAN = Color3.fromRGB(0, 98, 155) -- county blue (Kendrick, 2026-12-14: county vehicles are ocean blue)
local WHITE = Color3.fromRGB(235, 235, 235)
local SOFT_WHITE = Color3.fromRGB(200, 203, 207) -- white for textured paint: anything brighter blows out in daylight and hides the body
local BLACK = Color3.fromRGB(20, 20, 22)
local SILVER = Color3.fromRGB(160, 160, 165)
local GOLD = Color3.fromRGB(212, 175, 55)
local SHERIFF_NAVY = Color3.fromRGB(0, 40, 85) -- navy with white doors and the star crest (Kendrick, 2026-12-15)

local list: { VehicleConfig } = {
	-- Greenville PD: white, navy side band
	{ id = "GPD_Sedan", name = "GPD Forge Regent", role = "Patrol Sedan", teams = { "GPD" }, price = 0, body = "sedan", color = SOFT_WHITE, accent = NAVY, lightbar = true, maxSpeed = 120, model = "forge_regent", livery = "gpd", decal = { text = "POLICE" }, printed = true },
	{ id = "GPD_SUV", name = "GPD Forge Vanguard", role = "Patrol SUV", teams = { "GPD" }, price = 0, body = "suv", color = WHITE, accent = NAVY, lightbar = true, maxSpeed = 110, model = "forge_vanguard", livery = "slick", decal = { text = "POLICE" } },
	{ id = "GPD_Truck", name = "GPD Calder Ridgeback", role = "Patrol Truck", teams = { "GPD" }, price = 0, body = "pickup", color = WHITE, accent = NAVY, lightbar = true, maxSpeed = 105, model = "calder_ridgeback", livery = "stripe", decal = { text = "POLICE" } },
	-- Sheriff: black and white, gold lettering
	{ id = "OCSO_Sedan", name = "OCSO Danton Striker", role = "Patrol Sedan", teams = { "OCSO" }, price = 0, body = "sedan", color = SHERIFF_NAVY, accent = WHITE, lightbar = true, maxSpeed = 120, model = "danton_striker", livery = "sheriff", crest = true },
	{ id = "OCSO_SUV", name = "OCSO Calder Sentinel", role = "Patrol SUV", teams = { "OCSO" }, price = 0, body = "suv", color = WHITE, accent = BLACK, lightbar = true, maxSpeed = 110, model = "calder_sentinel", livery = "bw", decal = { text = "★ SHERIFF", color = GOLD } },
	{ id = "OCSO_Truck", name = "OCSO Granite 2500", role = "Patrol Truck", teams = { "OCSO" }, price = 0, body = "pickup", color = WHITE, accent = BLACK, lightbar = true, maxSpeed = 105, model = "granite_2500", livery = "bw", decal = { text = "★ SHERIFF", color = GOLD } },
	-- Highway Patrol: black, silver upper
	{ id = "CSHP_Interceptor", name = "CSHP Danton Striker", role = "Highway Interceptor", teams = { "CSHP" }, price = 0, body = "sedan", color = BLACK, accent = SILVER, lightbar = true, maxSpeed = 140, model = "danton_striker", livery = "twotone", decal = { text = "STATE TROOPER" } },
	{ id = "CSHP_SUV", name = "CSHP Danton Mesa", role = "Patrol SUV", teams = { "CSHP" }, price = 0, body = "suv", color = BLACK, accent = SILVER, lightbar = true, maxSpeed = 120, model = "danton_mesa", livery = "cshp", decal = { text = "STATE TROOPER" }, printed = true },
	-- SBI: dark grey, unmarked
	{ id = "SBI_Unmarked", name = "SBI Danton Striker", role = "Unmarked Sedan", teams = { "SBI" }, price = 0, body = "sedan", color = Color3.fromRGB(50, 50, 54), lightbar = true, maxSpeed = 130, model = "danton_striker", livery = "slick" },
	-- Fire / EMS
	{ id = "OCFD_Engine", name = "OCFD Keystone Guardian", role = "Fire Engine", teams = { "OCFD" }, price = 0, body = "engine", color = Color3.fromRGB(180, 25, 25), accent = WHITE, lightbar = true, maxSpeed = 85, model = "keystone_guardian", livery = "stripe", decal = { text = "FIRE RESCUE" }, altLight = WHITE },
	{ id = "OCEMS_Ambulance", name = "OCEMS Forge Medix", role = "Ambulance", teams = { "OCEMS" }, price = 0, body = "box", color = BLACK, accent = OCEAN, lightbar = true, maxSpeed = 100, model = "forge_medix", livery = "stripe", decal = { text = "AMBULANCE" }, altLight = WHITE },

	-- Civilian: free
	{ id = "Sedan", name = "Kaido Meridian", role = "Family Sedan", teams = { "Civilian" }, price = 0, body = "sedan", color = Color3.fromRGB(120, 130, 140), maxSpeed = 95, lightbar = false, model = "kaido_meridian" },
	{ id = "Taxi", name = "Kaido Meridian Taxi", role = "Taxi", teams = { "Civilian" }, price = 0, body = "sedan", color = Color3.fromRGB(240, 190, 20), maxSpeed = 95, lightbar = false, model = "kaido_meridian", livery = "taxi" },
	{ id = "BoxTruck", name = "Forge Workline", role = "Box Truck, for trucking", teams = { "Civilian" }, price = 0, body = "box", color = WHITE, maxSpeed = 80, lightbar = false, model = "forge_workline" },
	{ id = "Bus", name = "Cityline 40", role = "City Bus", teams = { "Civilian" }, price = 0, body = "bus", color = Color3.fromRGB(30, 100, 180), accent = WHITE, maxSpeed = 75, lightbar = false, model = "cityline_40", livery = "stripe" },
	{ id = "TowTruck", name = "Granite Rollback", role = "Tow Truck", teams = { "Civilian" }, price = 0, body = "pickup", color = Color3.fromRGB(240, 140, 20), accent = Color3.fromRGB(35, 35, 38), maxSpeed = 90, lightbar = false, model = "granite_rollback", livery = "stripe" },
	{ id = "PlowTruck", name = "Granite Plow", role = "Plow Truck", teams = { "Civilian" }, price = 0, body = "pickup", color = Color3.fromRGB(235, 190, 30), accent = Color3.fromRGB(35, 35, 38), maxSpeed = 70, lightbar = false, job = "PublicWorks", model = "granite_plow", livery = "chevron" },
	-- Civilian: buy at Greenville Motors
	{ id = "EconomySedan", name = "Kaido Arc", role = "Economy Sedan", teams = { "Civilian" }, price = 3500, body = "sedan", color = Color3.fromRGB(190, 175, 140), maxSpeed = 90, lightbar = false, model = "kaido_arc" },
	{ id = "FamilySedan", name = "Kaido Meridian LX", role = "Family Sedan", teams = { "Civilian" }, price = 5000, body = "sedan", color = Color3.fromRGB(60, 110, 120), maxSpeed = 95, lightbar = false, model = "kaido_meridian" },
	{ id = "Pickup", name = "Forge Hauler 150", role = "Pickup Truck", teams = { "Civilian" }, price = 6000, body = "pickup", color = Color3.fromRGB(140, 30, 30), maxSpeed = 105, lightbar = false, model = "forge_hauler" },
	{ id = "SUV", name = "Forge Trailhead", role = "SUV", teams = { "Civilian" }, price = 9000, body = "suv", color = Color3.fromRGB(40, 60, 45), maxSpeed = 105, lightbar = false, model = "forge_trailhead" },
	{ id = "Sports", name = "Forge Bolt GT", role = "Sports Coupe", teams = { "Civilian" }, price = 28000, body = "sports", color = Color3.fromRGB(20, 80, 200), maxSpeed = 150, lightbar = false, model = "forge_bolt" },
	{ id = "LuxurySedan", name = "Valen Executive", role = "Luxury Sedan", teams = { "Civilian" }, price = 35000, body = "sedan", color = Color3.fromRGB(25, 25, 30), maxSpeed = 130, lightbar = false, model = "valen_executive" },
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
	-- Every vehicle is built this much bigger than its real-world size. The player's body is much wider than
	-- a real person's, so true scale reads small. Players are NOT scaled. VehicleDressing scales the Blender
	-- metadata, VehicleService scales the code-built shapes, and densities / torques follow so mass and
	-- acceleration (studs/s^2) stay the same. Speeds in studs/s are never scaled.
	SCALE = 4 / 3,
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
