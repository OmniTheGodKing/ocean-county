--!strict
-- Districts: the unit of the abstract power grid (Phase 4). Greenville plus one district per community
-- built by MapBuilder (centers match MapBuilder.community). Radius is flat (X/Z) studs.
--
--   Districts.list / Districts.byId
--   Districts.districtAt(position) -> District?   -- nearest center among the districts containing the point
--   Districts.contains(district, position) -> boolean

export type District = {
	id: string,
	name: string,
	center: Vector3,
	radius: number,
}

local MapConfig = require(script.Parent.MapConfig)

local placeholder: { District } = {
	{ id = "greenville", name = "Greenville", center = Vector3.new(0, 0, 0), radius = 430 },
	{ id = "millbrook", name = "Millbrook", center = Vector3.new(-860, 0, -700), radius = 220 },
	{ id = "hardenville", name = "Hardenville", center = Vector3.new(-860, 0, 700), radius = 220 },
	{ id = "pelican_cove", name = "Pelican Cove", center = Vector3.new(850, 0, -450), radius = 220 },
	{ id = "sandy_point", name = "Sandy Point", center = Vector3.new(850, 0, 250), radius = 220 },
	{ id = "dunmore", name = "Dunmore", center = Vector3.new(450, 0, 820), radius = 220 },
}

-- The new downtown map is bigger and has no outer towns yet
local downtown: { District } = {
	{ id = "greenville", name = "Greenville", center = Vector3.new(0, 0, 0), radius = 1280 },
	{ id = "south_bank", name = "South Bank", center = Vector3.new(0, 0, 1700), radius = 1070 },
}

local list: { District } = if MapConfig.ACTIVE == "downtown" then downtown else placeholder

local byId: { [string]: District } = {}
for _, district in list do
	byId[district.id] = district
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function contains(district: District, position: Vector3): boolean
	return flatDistance(district.center, position) <= district.radius
end

local function districtAt(position: Vector3): District?
	local best: District? = nil
	local bestDistance = math.huge
	for _, district in list do
		local d = flatDistance(district.center, position)
		if d <= district.radius and d < bestDistance then
			best = district
			bestDistance = d
		end
	end
	return best
end

-- Matches an id or the start of a name, case-insensitive (admin commands)
local function find(text: string): District?
	local needle = string.lower((string.gsub(text, "[%s_]+", "")))
	if needle == "" then
		return nil
	end
	for _, district in list do
		local id = string.lower((string.gsub(district.id, "_", "")))
		local name = string.lower((string.gsub(district.name, "%s+", "")))
		if id == needle or string.sub(name, 1, #needle) == needle then
			return district
		end
	end
	return nil
end

return {
	list = list,
	byId = byId,
	districtAt = districtAt,
	contains = contains,
	find = find,
}
