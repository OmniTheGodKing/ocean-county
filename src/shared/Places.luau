--!strict
-- Where is this position, in words? Used by calls ("NEW 911 CALL at Quik Mart (100 block of Main St)") and radio announcements.
--
--   Places.describe(position) -> { place: string?, address: string, district: string, street: string? }
--     place     the building or landmark you are in or right beside (nil in the street or the open)
--     address   "100 block of Main St" style from the nearest street, or the district name when no street is close
--     district  Districts name, or "Ocean County" when outside every district
--     street    nearest street name (nil when none is close)
--   Places.format(d) -> "Quik Mart (100 block of Main St)" or just the address when there is no place
--   Places.intersection(position) -> "Main St & Market St" when two streets cross here, else nil
--   Places.hasMap() -> bool
--
-- Needs MapData (generated from the downtown layout), so it only knows the downtown map. On the old placeholder
-- map every call falls back to the district name, or "Ocean County". Never errors, whatever the input.

local Districts = require(script.Parent.Districts)
local MapConfig = require(script.Parent.MapConfig)
local MapData = require(script.Parent.MapData)

export type Description = { place: string?, address: string, district: string, street: string? }

local FALLBACK = "Ocean County"
local PLACE_MARGIN = 18 -- studs outside a footprint that still counts as "at" the building
local STREET_REACH = 90 -- studs beyond the street's edge before we stop calling it "on" that street
local NUMBERS_PER_STUD = 0.5 -- house numbers: 100 per 200 studs along the street
local CROSS_REACH = 30 -- studs beyond a street's edge that still counts as being at its intersection

type Segment = { ax: number, az: number, bx: number, bz: number, start: number, length: number }
type StreetIndex = { name: string, w: number, segments: { Segment } }

local indexed: { StreetIndex }? = nil

local function streets(): { StreetIndex }
	if indexed then
		return indexed
	end
	local list: { StreetIndex } = {}
	for _, street in MapData.streets do
		local segments: { Segment } = {}
		local run = 0
		local pts = street.pts
		for i = 1, #pts / 2 - 1 do
			local ax, az, bx, bz = pts[i * 2 - 1], pts[i * 2], pts[i * 2 + 1], pts[i * 2 + 2]
			local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			table.insert(segments, { ax = ax, az = az, bx = bx, bz = bz, start = run, length = length })
			run += length
		end
		table.insert(list, { name = street.name, w = street.w, segments = segments })
	end
	indexed = list
	return list
end

-- Distance from (x, z) to the street centerline, and how far along the street that nearest point is
local function nearestOn(street: StreetIndex, x: number, z: number): (number, number)
	local bestDistance = math.huge
	local bestAlong = 0
	for _, seg in street.segments do
		local dx, dz = seg.bx - seg.ax, seg.bz - seg.az
		local k = 0
		if seg.length > 0 then
			k = math.clamp(((x - seg.ax) * dx + (z - seg.az) * dz) / (seg.length * seg.length), 0, 1)
		end
		local px, pz = seg.ax + dx * k, seg.az + dz * k
		local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
		if d < bestDistance then
			bestDistance = d
			bestAlong = seg.start + seg.length * k
		end
	end
	return bestDistance, bestAlong
end

local Places = {}

function Places.hasMap(): boolean
	return MapConfig.ACTIVE == "downtown"
end

local function districtName(position: Vector3): string
	local district = Districts.districtAt(position)
	return if district then district.name else FALLBACK
end

function Places.describe(position: Vector3): Description
	local district = districtName(position)
	-- Anything that isn't a finite position, or an old map with no street data, gets the district only
	local x, z = position.X, position.Z
	if x ~= x or z ~= z or not Places.hasMap() then
		return { place = nil, address = district, district = district, street = nil }
	end

	local place: string? = nil
	local placeArea = math.huge
	for _, b in MapData.buildings do
		if math.abs(x - b.x) <= b.w / 2 + PLACE_MARGIN and math.abs(z - b.z) <= b.d / 2 + PLACE_MARGIN then
			local area = b.w * b.d
			if area < placeArea then -- the smallest footprint wins when they overlap (a shop inside a lot)
				place, placeArea = b.name, area
			end
		end
	end

	local bestStreet: StreetIndex? = nil
	local bestGap = math.huge
	local bestAlong = 0
	for _, street in streets() do
		local d, along = nearestOn(street, x, z)
		local gap = d - street.w / 2
		if gap < bestGap then
			bestStreet, bestGap, bestAlong = street, gap, along
		end
	end

	if bestStreet and bestGap <= STREET_REACH then
		local block = (math.floor(bestAlong * NUMBERS_PER_STUD / 100) + 1) * 100
		return {
			place = place,
			address = `{block} block of {bestStreet.name}`,
			district = district,
			street = bestStreet.name,
		}
	end
	return { place = place, address = district, district = district, street = nil }
end

-- "Quik Mart (100 block of Main St)", or just the address when there is no named place
function Places.format(d: Description): string
	if d.place and d.place ~= "" then
		return `{d.place} ({d.address})`
	end
	return d.address
end

-- "Main St & Market St" when two streets cross at this spot (a signal outage is an intersection, not a street)
function Places.intersection(position: Vector3): string?
	if not Places.hasMap() or position.X ~= position.X or position.Z ~= position.Z then
		return nil
	end
	local near: { { name: string, gap: number } } = {}
	for _, street in streets() do
		local d = nearestOn(street, position.X, position.Z)
		local gap = d - street.w / 2
		if gap <= CROSS_REACH then
			table.insert(near, { name = street.name, gap = gap })
		end
	end
	if #near < 2 then
		return nil
	end
	table.sort(near, function(a, b)
		return a.gap < b.gap
	end)
	return `{near[1].name} & {near[2].name}`
end

-- Street (or intersection) name for announcements: "Main St & Market St", "Main St", or the district name
function Places.streetLabel(position: Vector3): string
	return Places.intersection(position) or Places.describe(position).street or districtName(position)
end

return Places
