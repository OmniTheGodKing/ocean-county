--!strict
-- Civilian vehicle customization options (blueprint 9.3 / 11): paint, wheels, custom plate.
-- Shared so the Mod Shop menu and the server read the same list and prices.

export type Paint = { id: string, name: string, color: Color3? } -- color nil = the car's factory color
export type WheelStyle = { id: string, name: string, color: Color3, material: Enum.Material }

local PAINTS: { Paint } = {
	{ id = "factory", name = "Factory", color = nil },
	{ id = "black", name = "Gloss Black", color = Color3.fromRGB(20, 20, 22) },
	{ id = "white", name = "Pearl White", color = Color3.fromRGB(240, 240, 238) },
	{ id = "silver", name = "Silver", color = Color3.fromRGB(165, 170, 178) },
	{ id = "red", name = "Race Red", color = Color3.fromRGB(190, 25, 30) },
	{ id = "orange", name = "Sunset Orange", color = Color3.fromRGB(235, 115, 25) },
	{ id = "yellow", name = "Canary Yellow", color = Color3.fromRGB(240, 205, 35) },
	{ id = "green", name = "Forest Green", color = Color3.fromRGB(35, 110, 60) },
	{ id = "blue", name = "Ocean Blue", color = Color3.fromRGB(30, 85, 190) },
	{ id = "purple", name = "Royal Purple", color = Color3.fromRGB(100, 45, 150) },
}

local WHEELS: { WheelStyle } = {
	{ id = "stock", name = "Stock", color = Color3.fromRGB(25, 25, 25), material = Enum.Material.SmoothPlastic },
	{ id = "chrome", name = "Chrome", color = Color3.fromRGB(200, 205, 212), material = Enum.Material.Metal },
	{ id = "black", name = "Matte Black", color = Color3.fromRGB(8, 8, 8), material = Enum.Material.Metal },
	{ id = "gold", name = "Gold", color = Color3.fromRGB(212, 175, 55), material = Enum.Material.Metal },
}

local paintById: { [string]: Paint } = {}
for _, p in PAINTS do
	paintById[p.id] = p
end
local wheelById: { [string]: WheelStyle } = {}
for _, w in WHEELS do
	wheelById[w.id] = w
end

local MIN_PLATE = 1
local MAX_PLATE = 7

-- Uppercases and trims. Returns the plate, or nil and a reason.
local function checkPlate(text: string): (string?, string?)
	local plate = string.upper(string.match(text, "^%s*(.-)%s*$") or "")
	if #plate < MIN_PLATE then
		return nil, "Plate can't be empty."
	end
	if #plate > MAX_PLATE then
		return nil, `Plates are {MAX_PLATE} characters max.`
	end
	if string.find(plate, "[^A-Z0-9 ]") then
		return nil, "Plates can only use letters, numbers and spaces."
	end
	return plate, nil
end

return {
	PAINTS = PAINTS,
	WHEELS = WHEELS,
	paintById = paintById,
	wheelById = wheelById,
	PRICES = { paint = 250, wheels = 500, plate = 750 } :: { [string]: number },
	MIN_PLATE = MIN_PLATE,
	MAX_PLATE = MAX_PLATE,
	SHOP_RANGE = 25, -- studs from a ModShop spot
	checkPlate = checkPlate,
}
