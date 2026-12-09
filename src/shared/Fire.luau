--!strict
-- Fire categories (blueprint 10.8). Pay is per firefighter who worked the fire.

export type Category = {
	id: string,
	name: string, -- shown as "Fire: <name> near ..." and "<name> fire out"
	flamesMin: number,
	flamesMax: number,
	spread: boolean,
	needsEngine: boolean, -- big flames need an OCFD_Engine nearby
	rescueChance: number, -- 0..1
	priority: number, -- 1 emergency, 2 urgent, 3 routine
	reward: number, -- per firefighter
	weight: number, -- random roll weight
	radius: number, -- how far flames sit from the fire's centre
	flameSize: number, -- Fire.Size for a normal flame
	smokeColor: Color3,
	smokeOpacity: number,
	prop: "car"?,
}

local Fire = {
	ENGINE_RANGE = 60, -- an engine must be this close to knock down a Large flame
	ENGINE_VEHICLE_ID = "OCFD_Engine",
	SPREAD_INTERVAL = 20, -- seconds between spread checks
	SPREAD_EXTRA = 3, -- a spreading fire never adds more than this many flames past its max
	SPREAD_RADIUS = 12,
	RESCUE_REWARD = 150, -- extra, for whoever carries the victim out
	RESCUE_DISTANCE = 20, -- studs from the fire's flames the victim is moved to
	RESCUE_HOLD = 4,
	INTERVAL = 480, -- seconds between generated fires while firefighters are on duty

	categories = {
		{
			id = "brush", name = "Brush", flamesMin = 4, flamesMax = 6, spread = true, needsEngine = false,
			rescueChance = 0, priority = 2, reward = 180, weight = 35, radius = 9,
			flameSize = 9, smokeColor = Color3.fromRGB(150, 150, 140), smokeOpacity = 0.25,
		},
		{
			id = "vehicle", name = "Vehicle", flamesMin = 2, flamesMax = 3, spread = false, needsEngine = false,
			rescueChance = 0, priority = 2, reward = 170, weight = 25, radius = 5,
			flameSize = 10, smokeColor = Color3.fromRGB(30, 30, 30), smokeOpacity = 0.6, prop = "car",
		},
		{
			id = "structure", name = "Structure", flamesMin = 6, flamesMax = 9, spread = true, needsEngine = true,
			rescueChance = 0.6, priority = 1, reward = 260, weight = 20, radius = 10,
			flameSize = 14, smokeColor = Color3.fromRGB(45, 45, 45), smokeOpacity = 0.7,
		},
		{
			id = "dumpster", name = "Dumpster", flamesMin = 1, flamesMax = 2, spread = false, needsEngine = false,
			rescueChance = 0, priority = 3, reward = 120, weight = 20, radius = 3,
			flameSize = 7, smokeColor = Color3.fromRGB(70, 70, 70), smokeOpacity = 0.4,
		},
	} :: { Category },

	byId = {} :: { [string]: Category },
}

for _, c in Fire.categories do
	Fire.byId[c.id] = c
end

-- Weighted random category
function Fire.roll(): Category
	local total = 0
	for _, c in Fire.categories do
		total += c.weight
	end
	local pick = math.random() * total
	for _, c in Fire.categories do
		pick -= c.weight
		if pick <= 0 then
			return c
		end
	end
	return Fire.categories[1]
end

return Fire
