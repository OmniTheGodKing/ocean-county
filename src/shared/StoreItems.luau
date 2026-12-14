--!strict
-- Everything the store sells, in one place: config, prices, gun stats, flavor text and the code-built
-- in-hand models (system 8). Server and client both read this file. No Robux or gamepass path exists.
--
-- Models: one builder function per item (see `builders` below). Every builder lays parts out around a part named
-- "Handle" at the origin, the barrel or business end toward -Z and up toward +Y. To swap in a mesh later, replace that one
-- builder with a function that returns the same part names (Handle, and Muzzle / Flash / Lens / Screen where listed).
--
--   StoreItems.build(id, opts) -> Model   welded, unanchored, PrimaryPart = Handle. opts.held scales placeable items down
--                                         for the hand; opts.number is the digit on an evidence marker.
--   StoreItems.priceFor(item, isLaw) -> (price, buyRule)   police are issued some civilian items free

export type Stats = {
	damage: number, -- per pellet
	fireDelay: number, -- seconds between shots (all guns are semi-auto: one shot per click)
	range: number, -- studs
	pellets: number, -- 1 for everything but shotguns
	spread: number, -- degrees of cone, 0 = perfectly on the crosshair
	magazine: number,
	reload: number, -- seconds
}

-- Placeable gear. size: X is the long side, Z the side a car drives across.
export type Place = {
	size: Vector3,
	lift: number, -- distance from the model's Handle up from the ground
	range: number, -- how far from the player it can be set down
	lawOnly: boolean,
	consume: boolean, -- true: the tool is used up on placing (picking it up gives it back)
	spawnBuffer: number, -- studs of clearance needed from any spawn (0 = none)
	burn: number?, -- seconds a flare glows
	flatten: boolean?, -- spike strip and stop stick
	numbered: boolean?, -- evidence marker
}

export type Item = {
	id: string,
	name: string,
	tier: "Firearm" | "Equipment",
	price: number,
	who: "any" | "civilian" | "law", -- who the store sells it to
	buy: "free" | "once" | "item" | "life", -- free: just take it. once: buy once, kept forever (officers get it back after death).
	-- item: one purchase, one item, lost on death. life: same, and civilians lose it on arrest too.
	issuedLaw: boolean, -- police get it free with the job (loadout), and cost nothing at the armory
	blurb: string,
	kind: "gun" | "tool",
	stats: Stats?,
	place: Place?,
	heldScale: number?, -- placeable items shrink to this in the hand
	order: number,
}

local StoreItems = {}

StoreItems.BUY_RANGE = 14 -- studs from a counter
StoreItems.SPAWN_BUFFER = 30 -- spike strips and stop sticks never go this close to a spawn
StoreItems.PLACE_LIMIT = 8 -- placed items per player (evidence markers have their own 9)
StoreItems.MARKER_LIMIT = 9
StoreItems.PLACED_LIFETIME = 600 -- seconds
StoreItems.FLAT_SECONDS = 180
StoreItems.FLAT_SPEED = 0.35
StoreItems.RADAR_RANGE = 250

local function gun(
	order: number,
	id: string,
	name: string,
	who: "any" | "civilian" | "law",
	price: number,
	buy: "free" | "once" | "item" | "life",
	issuedLaw: boolean,
	stats: Stats,
	blurb: string
): Item
	return {
		id = id,
		name = name,
		tier = "Firearm",
		price = price,
		who = who,
		buy = buy,
		issuedLaw = issuedLaw,
		blurb = blurb,
		kind = "gun",
		stats = stats,
		order = order,
	}
end

local function tool(
	order: number,
	id: string,
	name: string,
	who: "any" | "civilian" | "law",
	price: number,
	buy: "free" | "once" | "item" | "life",
	issuedLaw: boolean,
	blurb: string,
	place: Place?,
	heldScale: number?
): Item
	return {
		id = id,
		name = name,
		tier = "Equipment",
		price = price,
		who = who,
		buy = buy,
		issuedLaw = issuedLaw,
		blurb = blurb,
		kind = "tool",
		place = place,
		heldScale = heldScale,
		order = order,
	}
end

local list: { Item } = {
	-- Firearms. Prices are proposals from DESIGN_DECISIONS 2026-12-14. Every gun is semi-auto.
	gun(
		1,
		"pistol",
		"CA-9 Pistol",
		"any",
		1200,
		"life",
		true,
		{ damage = 22, fireDelay = 0.3, range = 250, pellets = 1, spread = 0, magazine = 15, reload = 1.8 },
		"The CA-9 is a striker-fired, semi-automatic pistol made by Carolina Arms for duty and personal carry. Its slim polymer frame and fifteen-round magazine make it easy to wear all day. Most agencies in the county issue it as the standard sidearm."
	),
	gun(
		2,
		"revolver",
		"Marlow Model 6 Revolver",
		"civilian",
		1400,
		"life",
		false,
		{ damage = 38, fireDelay = 0.5, range = 260, pellets = 1, spread = 0, magazine = 6, reload = 2.8 },
		"The Marlow Model 6 is a six-shot revolver built on a heavy steel frame with a four-inch barrel. It hits harder than a pistol and takes longer to reload, so every shot has to count. Owners like it for its simple, dependable action."
	),
	gun(
		3,
		"hunting_shotgun",
		"Ridgeline H12 Shotgun",
		"civilian",
		2200,
		"life",
		false,
		{ damage = 9, fireDelay = 0.8, range = 110, pellets = 8, spread = 4.5, magazine = 5, reload = 3.2 },
		"The Ridgeline H12 is a twelve-gauge shotgun with a walnut stock, a tube magazine and a plain bead sight. It is sold for bird hunting and home defense, and it throws a wide pattern that is deadly up close and weak at range. Pellets spread out the farther they fly."
	),
	gun(
		4,
		"hunting_rifle",
		"Ridgeline H30 Rifle",
		"civilian",
		3000,
		"life",
		false,
		{ damage = 40, fireDelay = 0.6, range = 500, pellets = 1, spread = 0, magazine = 5, reload = 2.8 },
		"The Ridgeline H30 is a semi-automatic hunting rifle with a walnut stock and a short scope rail. It is accurate at long range and holds only five rounds, which keeps hunters honest. Carry it openly and expect questions from patrol."
	),
	gun(
		5,
		"patrol_shotgun",
		"Bulwark PS-12 Patrol Shotgun",
		"law",
		750,
		"once",
		false,
		{ damage = 10, fireDelay = 0.7, range = 120, pellets = 9, spread = 4, magazine = 6, reload = 3 },
		"The Bulwark PS-12 is a twelve-gauge police shotgun with a black synthetic stock, a rail and a six-round magazine tube. Departments keep one in the cruiser for barricaded suspects and tight entries. Once you buy it, it is yours for good and comes back after every shift."
	),
	gun(
		6,
		"patrol_rifle",
		"Bulwark PR-5 Patrol Rifle",
		"law",
		1500,
		"once",
		false,
		{ damage = 30, fireDelay = 0.2, range = 400, pellets = 1, spread = 0, magazine = 20, reload = 2.4 },
		"The Bulwark PR-5 is a semi-automatic patrol carbine with a twenty-round magazine, a flip-up sight and a collapsible stock. It reaches farther than any pistol and gives one officer real answers to a rifle. Once you buy it, it is yours for good and comes back after every shift."
	),

	-- Equipment
	tool(
		10,
		"cone",
		"Traffic Cone",
		"any",
		0,
		"free",
		false,
		"A standard orange traffic cone with a weighted rubber base and a reflective band near the top. Use it to mark a hazard, close a lane or keep people off a scene. Pick it back up when you are finished.",
		{ size = Vector3.new(1.4, 2.4, 1.4), lift = 0.05, range = 14, lawOnly = false, consume = false, spawnBuffer = 0 },
		0.35
	),
	tool(
		11,
		"flare",
		"Road Flare",
		"any",
		0,
		"free",
		false,
		"A red highway flare that burns bright for about three minutes before it dies out. Drop it behind a stopped car or a crash to warn traffic that something is ahead. A burned-out flare stays on the road until someone picks it up.",
		{ size = Vector3.new(0.4, 0.4, 1.6), lift = 0.2, range = 14, lawOnly = false, consume = false, spawnBuffer = 0, burn = 180 },
		0.8
	),
	tool(
		12,
		"marker",
		"Evidence Marker",
		"any",
		0,
		"free",
		false,
		"A yellow numbered tent used to mark where evidence was found, so it can be photographed and logged in place. Your markers are numbered one through nine in the order you set them down. Pick one up and its number is free to use again.",
		{ size = Vector3.new(0.9, 0.9, 0.8), lift = 0.03, range = 14, lawOnly = false, consume = false, spawnBuffer = 0, numbered = true },
		0.6
	),
	tool(
		13,
		"clipboard",
		"Clipboard",
		"any",
		0,
		"free",
		false,
		"A hardboard clipboard with a steel clip and a few sheets of lined paper. It does nothing but look right in your hands while you take notes, interview a witness or wait on a tow truck. It is carried only and cannot be set down.",
		nil,
		nil
	),
	tool(
		14,
		"flashlight",
		"Patrol Flashlight",
		"any",
		0,
		"free",
		true,
		"A heavy aluminum flashlight with a knurled grip and a bright white beam that carries across a parking lot. Click to turn it on or off while it is in your hand. Anyone nearby can see the beam, so expect to be seen too.",
		nil,
		nil
	),
	tool(
		15,
		"radar",
		"Handheld Radar Gun",
		"law",
		0,
		"free",
		true,
		"A handheld radar gun with a digital display. Point it at a car and click to read its speed out to two hundred and fifty studs. It only shows a number, so you still need to see the driver break the law yourself to make a stop.",
		nil,
		nil
	),
	tool(
		16,
		"stop_stick",
		"Stop Stick",
		"law",
		60,
		"item",
		false,
		"A short, collapsible strip of hollow spikes that police throw across a lane ahead of a fleeing vehicle. Cars that roll over it lose air in their tires and slow to a crawl. Lay it down before the chase reaches you, never in front of a spawn.",
		{ size = Vector3.new(8, 0.5, 1.2), lift = 0.1, range = 16, lawOnly = true, consume = true, spawnBuffer = 30, flatten = true },
		0.3
	),
	tool(
		17,
		"riot_shield",
		"Riot Shield",
		"law",
		100,
		"item",
		false,
		"A clear polycarbonate shield with a steel-framed edge and a padded arm strap. Hold it out front and it stops bullets that hit it from the front, but it does nothing for your back or sides. Great for the first officer through a door.",
		nil,
		nil
	),
	tool(
		18,
		"spike_strip",
		"Spike Strip",
		"law",
		150,
		"item",
		false,
		"A long folding strip of steel spikes that spans a whole road. Any car that crosses it will lose air in all four tires, then slow to about a third of its speed and drift to one side. Emergency vehicles are not exempt, so mind your own units.",
		{ size = Vector3.new(14, 0.6, 1.6), lift = 0.075, range = 18, lawOnly = true, consume = true, spawnBuffer = 30, flatten = true },
		0.18
	),
}

StoreItems.list = list
StoreItems.byId = {} :: { [string]: Item }
for _, item in list do
	StoreItems.byId[item.id] = item
end

-- Price and buy rule for this buyer. Police are issued some items free (pistol, flashlight, radar gun).
function StoreItems.priceFor(item: Item, isLaw: boolean): (number, "free" | "once" | "item" | "life")
	if isLaw and item.issuedLaw then
		return 0, "free"
	end
	return item.price, item.buy
end

-- Can this side of the counter see (and take or buy) the item at all?
function StoreItems.visibleTo(item: Item, isLaw: boolean): boolean
	return item.who == "any" or (item.who == "law") == isLaw
end

-- Model building -----------------------------------------------------------------------------------------------

type Opts = { held: boolean?, number: number? }
type Extra = { shape: Enum.PartType?, transparency: number?, reflectance: number? }
type Adder = (name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, extra: Extra?) -> Part

local BLACK = Color3.fromRGB(20, 21, 24)
local FRAME = Color3.fromRGB(44, 47, 53)
local STEEL = Color3.fromRGB(62, 66, 73)
local EDGE = Color3.fromRGB(78, 82, 90)
local GRIP = Color3.fromRGB(26, 27, 30)
local WOOD = Color3.fromRGB(84, 56, 36)
local WOOD_DARK = Color3.fromRGB(64, 42, 28)
local ORANGE = Color3.fromRGB(235, 110, 30)
local WHITE = Color3.fromRGB(235, 235, 235)
local FLASH_COLOR = Color3.fromRGB(255, 205, 110)

local METAL = Enum.Material.Metal
local PLASTIC = Enum.Material.SmoothPlastic
local V = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local rad = math.rad

-- A cylinder of `length` along the cf's Z axis (barrels, tubes)
local function cylZ(add: Adder, name: string, length: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material): Part
	return add(name, V(length, diameter, diameter), cf * ANG(0, rad(90), 0), color, material, { shape = Enum.PartType.Cylinder })
end

-- A cylinder standing along the cf's Y axis
local function cylY(add: Adder, name: string, height: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material): Part
	return add(name, V(height, diameter, diameter), cf * ANG(0, 0, rad(90)), color, material, { shape = Enum.PartType.Cylinder })
end

-- Muzzle point plus a flash the server blinks on a shot. Hidden until then.
local function muzzle(add: Adder, position: Vector3)
	add("Muzzle", V(0.1, 0.1, 0.1), CF(position), BLACK, PLASTIC, { transparency = 1 })
	local flash = add("Flash", V(0.55, 0.55, 0.55), CF(position + V(0, 0, -0.3)), FLASH_COLOR, Enum.Material.Neon, { shape = Enum.PartType.Ball, transparency = 1 })
	local light = Instance.new("PointLight")
	light.Color = FLASH_COLOR
	light.Brightness = 6
	light.Range = 14
	light.Enabled = false
	light.Parent = flash
end

local builders: { [string]: (add: Adder, opts: Opts) -> () } = {}

builders.pistol = function(add)
	add("Handle", V(0.34, 1.0, 0.48), CFrame.identity, GRIP, PLASTIC)
	add("GripPanel", V(0.38, 0.78, 0.1), CF(0, -0.06, 0.2), Color3.fromRGB(36, 37, 41), PLASTIC)
	add("Frame", V(0.36, 0.28, 1.5), CF(0, 0.62, -0.42), FRAME, METAL)
	add("Slide", V(0.32, 0.34, 1.58), CF(0, 0.9, -0.46), Color3.fromRGB(24, 26, 30), METAL)
	add("SlideTop", V(0.16, 0.05, 1.4), CF(0, 1.09, -0.46), EDGE, METAL)
	for i = 0, 3 do
		add("Serration", V(0.34, 0.22, 0.04), CF(0, 0.9, 0.18 + i * 0.1), BLACK, METAL)
	end
	cylZ(add, "BarrelTip", 0.18, 0.16, CF(0, 0.9, -1.3), BLACK, METAL)
	add("FrontSight", V(0.06, 0.12, 0.08), CF(0, 1.16, -1.15), BLACK, METAL)
	add("RearSight", V(0.2, 0.1, 0.08), CF(0, 1.15, 0.2), BLACK, METAL)
	add("GuardFront", V(0.08, 0.26, 0.07), CF(0, 0.38, -0.7), FRAME, METAL)
	add("GuardBottom", V(0.08, 0.06, 0.5), CF(0, 0.27, -0.47), FRAME, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.4, -0.38), STEEL, METAL)
	add("MagBase", V(0.36, 0.08, 0.52), CF(0, -0.54, 0), STEEL, METAL)
	muzzle(add, V(0, 0.9, -1.4))
end

builders.revolver = function(add)
	add("Handle", V(0.36, 1.0, 0.5), CFrame.identity, WOOD, Enum.Material.Wood)
	add("GripCap", V(0.38, 0.1, 0.52), CF(0, -0.52, 0.02), STEEL, METAL)
	add("Frame", V(0.3, 0.55, 0.9), CF(0, 0.7, -0.15), STEEL, METAL)
	cylZ(add, "Cylinder", 0.7, 0.66, CF(0, 0.82, -0.62), Color3.fromRGB(52, 56, 62), METAL)
	for i = 0, 5 do
		local a = rad(i * 60)
		cylZ(add, "Chamber", 0.06, 0.12, CF(math.cos(a) * 0.22, 0.82 + math.sin(a) * 0.22, -0.98), BLACK, METAL)
	end
	cylZ(add, "Barrel", 1.4, 0.2, CF(0, 0.92, -1.35), Color3.fromRGB(34, 36, 40), METAL)
	add("Rib", V(0.1, 0.06, 1.3), CF(0, 1.05, -1.3), EDGE, METAL)
	add("Hammer", V(0.1, 0.28, 0.14), CF(0, 1.08, 0.3), STEEL, METAL)
	add("FrontSight", V(0.06, 0.12, 0.08), CF(0, 1.12, -1.95), BLACK, METAL)
	add("GuardBottom", V(0.08, 0.06, 0.55), CF(0, 0.28, -0.42), STEEL, METAL)
	add("GuardFront", V(0.08, 0.3, 0.07), CF(0, 0.42, -0.68), STEEL, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.4, -0.35), EDGE, METAL)
	muzzle(add, V(0, 0.92, -2.08))
end

-- Pump shotgun parts shared by both models are written out in each builder so a mesh can replace either one alone.
builders.hunting_shotgun = function(add)
	add("Handle", V(0.36, 0.9, 0.5), CFrame.identity, WOOD, Enum.Material.Wood)
	add("Stock", V(0.38, 0.7, 1.9), CF(0, 0.15, 1.2), WOOD, Enum.Material.Wood)
	add("StockPad", V(0.4, 0.8, 0.12), CF(0, 0.12, 2.2), BLACK, PLASTIC)
	add("Receiver", V(0.4, 0.52, 1.5), CF(0, 0.66, -0.2), Color3.fromRGB(34, 36, 40), METAL)
	add("ReceiverTop", V(0.2, 0.05, 1.4), CF(0, 0.95, -0.2), EDGE, METAL)
	cylZ(add, "Barrel", 3.3, 0.26, CF(0, 0.82, -2.65), Color3.fromRGB(30, 32, 36), METAL)
	cylZ(add, "MagTube", 2.6, 0.22, CF(0, 0.5, -2.2), STEEL, METAL)
	add("Forend", V(0.42, 0.34, 1.2), CF(0, 0.5, -1.6), WOOD_DARK, Enum.Material.Wood)
	add("Bead", V(0.07, 0.1, 0.07), CF(0, 1.02, -4.2), WHITE, PLASTIC)
	add("GuardBottom", V(0.08, 0.06, 0.6), CF(0, 0.26, -0.3), STEEL, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.36, -0.28), EDGE, METAL)
	muzzle(add, V(0, 0.82, -4.35))
end

builders.patrol_shotgun = function(add)
	add("Handle", V(0.36, 0.9, 0.5), CFrame.identity, GRIP, PLASTIC)
	add("Stock", V(0.36, 0.6, 1.8), CF(0, 0.2, 1.15), FRAME, PLASTIC)
	add("StockPad", V(0.4, 0.7, 0.12), CF(0, 0.18, 2.1), BLACK, PLASTIC)
	add("Receiver", V(0.4, 0.5, 1.5), CF(0, 0.66, -0.2), BLACK, METAL)
	add("Rail", V(0.16, 0.06, 1.5), CF(0, 0.97, -0.2), EDGE, METAL)
	for i = 0, 5 do
		add("RailNotch", V(0.18, 0.04, 0.06), CF(0, 1.0, -0.8 + i * 0.25), BLACK, METAL)
	end
	cylZ(add, "Barrel", 2.7, 0.28, CF(0, 0.82, -2.35), Color3.fromRGB(26, 28, 32), METAL)
	cylZ(add, "MagTube", 2.2, 0.24, CF(0, 0.5, -2.0), STEEL, METAL)
	add("Forend", V(0.42, 0.36, 1.1), CF(0, 0.5, -1.55), FRAME, PLASTIC)
	add("Ghost", V(0.1, 0.16, 0.08), CF(0, 1.0, -3.4), STEEL, METAL)
	add("GuardBottom", V(0.08, 0.06, 0.6), CF(0, 0.26, -0.3), STEEL, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.36, -0.28), EDGE, METAL)
	muzzle(add, V(0, 0.82, -3.75))
end

builders.hunting_rifle = function(add)
	add("Handle", V(0.36, 0.9, 0.5), CFrame.identity, WOOD, Enum.Material.Wood)
	add("Stock", V(0.38, 0.75, 2.0), CF(0, 0.18, 1.25), WOOD, Enum.Material.Wood)
	add("StockPad", V(0.4, 0.85, 0.12), CF(0, 0.15, 2.3), BLACK, PLASTIC)
	add("Receiver", V(0.38, 0.5, 1.7), CF(0, 0.66, -0.35), Color3.fromRGB(32, 34, 38), METAL)
	add("Mount", V(0.18, 0.1, 1.0), CF(0, 0.98, -0.3), EDGE, METAL)
	cylZ(add, "ScopeTube", 1.5, 0.3, CF(0, 1.2, -0.3), BLACK, METAL)
	cylZ(add, "ScopeFront", 0.4, 0.46, CF(0, 1.2, -1.15), BLACK, METAL)
	cylZ(add, "ScopeRear", 0.35, 0.4, CF(0, 1.2, 0.55), BLACK, METAL)
	cylZ(add, "Barrel", 3.0, 0.22, CF(0, 0.8, -2.55), Color3.fromRGB(30, 32, 36), METAL)
	add("Forend", V(0.4, 0.34, 1.5), CF(0, 0.56, -1.6), WOOD_DARK, Enum.Material.Wood)
	add("Magazine", V(0.28, 0.5, 0.4), CF(0, 0.3, -0.45), STEEL, METAL)
	add("GuardBottom", V(0.08, 0.06, 0.6), CF(0, 0.26, -0.1), STEEL, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.36, -0.1), EDGE, METAL)
	muzzle(add, V(0, 0.8, -4.1))
end

builders.patrol_rifle = function(add)
	add("Handle", V(0.34, 0.95, 0.5), CFrame.identity, GRIP, PLASTIC)
	add("Stock", V(0.3, 0.45, 1.5), CF(0, 0.6, 1.3), FRAME, PLASTIC)
	add("StockPad", V(0.36, 0.6, 0.1), CF(0, 0.55, 2.1), BLACK, PLASTIC)
	add("Lower", V(0.4, 0.4, 1.6), CF(0, 0.6, -0.3), BLACK, METAL)
	add("Upper", V(0.4, 0.36, 2.0), CF(0, 0.97, -0.5), Color3.fromRGB(30, 32, 36), METAL)
	add("Rail", V(0.16, 0.06, 2.4), CF(0, 1.19, -0.5), EDGE, METAL)
	for i = 0, 7 do
		add("RailNotch", V(0.18, 0.04, 0.06), CF(0, 1.22, -1.5 + i * 0.28), BLACK, METAL)
	end
	add("Optic", V(0.24, 0.3, 0.6), CF(0, 1.38, -0.2), BLACK, PLASTIC)
	add("Handguard", V(0.46, 0.46, 1.7), CF(0, 0.82, -2.0), FRAME, METAL)
	cylZ(add, "Barrel", 1.3, 0.2, CF(0, 0.84, -3.5), STEEL, METAL)
	cylZ(add, "Brake", 0.35, 0.28, CF(0, 0.84, -4.25), BLACK, METAL)
	add("Magazine", V(0.3, 0.9, 0.5), CF(0, 0.0, -0.75), STEEL, METAL)
	add("FrontGrip", V(0.22, 0.6, 0.26), CF(0, 0.35, -1.9), GRIP, PLASTIC)
	add("GuardBottom", V(0.08, 0.06, 0.55), CF(0, 0.34, -0.2), STEEL, METAL)
	add("Trigger", V(0.05, 0.2, 0.05), CF(0, 0.42, -0.22), EDGE, METAL)
	muzzle(add, V(0, 0.84, -4.5))
end

-- Equipment. Placed items are built at full size with the Handle on the ground; held ones are scaled by heldScale.
builders.cone = function(add)
	add("Handle", V(1.4, 0.1, 1.4), CFrame.identity, Color3.fromRGB(30, 30, 32), PLASTIC)
	local heights = { 0.6, 0.6, 0.6, 0.55 }
	local widths = { 1.15, 0.95, 0.75, 0.55 }
	local y = 0.05
	for i = 1, 4 do
		local h, w = heights[i], widths[i]
		cylY(add, "Cone" .. i, h, w, CF(0, y + h / 2, 0), ORANGE, PLASTIC)
		y += h
	end
	cylY(add, "BandLow", 0.2, 0.9, CF(0, 1.1, 0), WHITE, PLASTIC)
	cylY(add, "BandHigh", 0.18, 0.7, CF(0, 1.7, 0), WHITE, PLASTIC)
	cylY(add, "Tip", 0.1, 0.4, CF(0, 2.45, 0), Color3.fromRGB(215, 95, 25), PLASTIC)
end

builders.flare = function(add)
	-- Lies on its side: the long axis is Z
	local body = cylZ(add, "Handle", 1.4, 0.38, CFrame.identity, Color3.fromRGB(190, 30, 30), PLASTIC)
	body.Name = "Handle"
	cylZ(add, "StripeA", 0.18, 0.4, CF(0, 0, 0.3), WHITE, PLASTIC)
	cylZ(add, "StripeB", 0.18, 0.4, CF(0, 0, 0.0), WHITE, PLASTIC)
	cylZ(add, "Cap", 0.25, 0.32, CF(0, 0, 0.8), Color3.fromRGB(40, 40, 40), PLASTIC)
	local tip = cylZ(add, "Tip", 0.2, 0.3, CF(0, 0, -0.8), Color3.fromRGB(70, 20, 20), Enum.Material.Slate)
	tip.Name = "Tip"
	local fire = Instance.new("PointLight")
	fire.Name = "Glow"
	fire.Color = Color3.fromRGB(255, 70, 50)
	fire.Brightness = 3
	fire.Range = 26
	fire.Enabled = false
	fire.Parent = tip
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 120, 80), Color3.fromRGB(255, 40, 20))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.3, 0.7)
	sparks.Rate = 25
	sparks.Speed = NumberRange.new(2, 5)
	sparks.SpreadAngle = Vector2.new(60, 60)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Enabled = false
	sparks.Parent = tip
end

builders.marker = function(add, opts)
	add("Handle", V(0.9, 0.05, 0.8), CFrame.identity, Color3.fromRGB(230, 190, 20), PLASTIC)
	for _, side in { -1, 1 } do
		local panel = add("Panel", V(0.9, 0.8, 0.05), CF(0, 0.4, side * 0.2) * ANG(side * rad(-14), 0, 0), Color3.fromRGB(240, 200, 25), PLASTIC)
		if opts.number then
			local face = if side == 1 then Enum.NormalId.Front else Enum.NormalId.Back
			local gui = Instance.new("SurfaceGui")
			gui.Face = face
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 80
			gui.Parent = panel
			local label = Instance.new("TextLabel")
			label.Name = "Number"
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Text = tostring(opts.number)
			label.TextColor3 = Color3.fromRGB(20, 20, 20)
			label.Font = Enum.Font.GothamBold
			label.TextScaled = true
			label.Parent = gui
		end
	end
	add("Cap", V(0.9, 0.06, 0.12), CF(0, 0.82, 0), Color3.fromRGB(200, 160, 15), PLASTIC)
end

builders.clipboard = function(add)
	add("Handle", V(0.9, 1.2, 0.1), CFrame.identity, WOOD_DARK, Enum.Material.Wood)
	add("Paper", V(0.78, 0.98, 0.03), CF(0, -0.05, -0.06), WHITE, PLASTIC)
	for i = 0, 5 do
		add("Line", V(0.6, 0.03, 0.01), CF(0, 0.3 - i * 0.16, -0.08), Color3.fromRGB(120, 130, 150), PLASTIC)
	end
	add("Clip", V(0.4, 0.14, 0.12), CF(0, 0.58, -0.04), STEEL, METAL)
	add("ClipTop", V(0.22, 0.06, 0.14), CF(0, 0.67, -0.04), EDGE, METAL)
end

builders.flashlight = function(add)
	add("Handle", V(0.3, 0.3, 1.3), CFrame.identity, Color3.fromRGB(28, 29, 33), Enum.Material.Metal)
	for i = 0, 4 do
		cylZ(add, "Knurl", 0.08, 0.34, CF(0, 0, 0.35 + i * 0.12), BLACK, METAL)
	end
	cylZ(add, "Head", 0.5, 0.5, CF(0, 0, -0.85), Color3.fromRGB(36, 38, 43), METAL)
	cylZ(add, "Ring", 0.1, 0.56, CF(0, 0, -1.08), EDGE, METAL)
	cylZ(add, "Tail", 0.15, 0.32, CF(0, 0, 0.72), STEEL, METAL)
	local lens = cylZ(add, "Lens", 0.04, 0.42, CF(0, 0, -1.14), Color3.fromRGB(240, 240, 220), Enum.Material.Neon)
	lens.Transparency = 0.2
	local beam = Instance.new("SpotLight")
	beam.Name = "Beam"
	beam.Face = Enum.NormalId.Front
	beam.Brightness = 4
	beam.Range = 70
	beam.Angle = 55
	beam.Color = Color3.fromRGB(255, 250, 235)
	beam.Shadows = false
	beam.Enabled = false
	beam.Parent = lens
end

builders.radar = function(add)
	add("Handle", V(0.36, 0.9, 0.5), CFrame.identity, GRIP, PLASTIC)
	add("Body", V(0.6, 0.7, 1.5), CF(0, 0.75, -0.5), FRAME, PLASTIC)
	add("TopCap", V(0.52, 0.08, 1.4), CF(0, 1.14, -0.5), EDGE, PLASTIC)
	cylZ(add, "Dish", 0.4, 0.8, CF(0, 0.8, -1.45), BLACK, METAL)
	cylZ(add, "Lens", 0.06, 0.66, CF(0, 0.8, -1.68), Color3.fromRGB(30, 60, 70), Enum.Material.Glass)
	local screen = add("Screen", V(0.5, 0.3, 0.04), CF(0, 0.88, 0.27) * ANG(rad(-25), 0, 0), Color3.fromRGB(8, 14, 10), PLASTIC)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 120
	gui.Parent = screen
	local label = Instance.new("TextLabel")
	label.Name = "Reading"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "---"
	label.TextColor3 = Color3.fromRGB(80, 255, 120)
	label.Font = Enum.Font.Code
	label.TextScaled = true
	label.Parent = gui
	add("Trigger", V(0.06, 0.22, 0.06), CF(0, 0.3, -0.3), STEEL, METAL)
end

builders.stop_stick = function(add)
	add("Handle", V(8, 0.2, 1.2), CFrame.identity, Color3.fromRGB(34, 35, 38), METAL)
	add("EndA", V(0.6, 0.3, 1.3), CF(-3.8, 0.02, 0), ORANGE, PLASTIC)
	add("EndB", V(0.6, 0.3, 1.3), CF(3.8, 0.02, 0), ORANGE, PLASTIC)
	add("Rail", V(7.2, 0.08, 0.2), CF(0, 0.14, 0), EDGE, METAL)
	for i = 0, 9 do
		add("Spike", V(0.1, 0.5, 0.1), CF(-3.15 + i * 0.7, 0.35, 0.3 * (if i % 2 == 0 then 1 else -1)), STEEL, METAL)
	end
end

builders.riot_shield = function(add)
	-- The Handle is the grip bar behind the panel; the panel stands out front (-Z)
	add("Handle", V(0.2, 0.2, 0.9), CFrame.identity, BLACK, PLASTIC)
	local glass = add("Panel", V(2.4, 3.5, 0.1), CF(0, 0.7, -0.75), Color3.fromRGB(150, 190, 210), Enum.Material.Glass, { transparency = 0.55, reflectance = 0.1 })
	glass.Name = "Panel"
	add("FrameTop", V(2.5, 0.15, 0.2), CF(0, 2.5, -0.75), BLACK, PLASTIC)
	add("FrameBottom", V(2.5, 0.15, 0.2), CF(0, -1.1, -0.75), BLACK, PLASTIC)
	add("FrameLeft", V(0.15, 3.6, 0.2), CF(-1.25, 0.7, -0.75), BLACK, PLASTIC)
	add("FrameRight", V(0.15, 3.6, 0.2), CF(1.25, 0.7, -0.75), BLACK, PLASTIC)
	add("Strap", V(0.2, 0.9, 0.12), CF(0, 0.3, -0.35), STEEL, PLASTIC)
	add("Brace", V(0.14, 0.14, 0.4), CF(0, 0, -0.55), FRAME, PLASTIC)
end

builders.spike_strip = function(add)
	add("Handle", V(14, 0.15, 1.6), CFrame.identity, Color3.fromRGB(30, 31, 34), METAL)
	for i = 0, 6 do
		add("Segment", V(1.9, 0.12, 1.7), CF(-6 + i * 2, 0.02, 0), if i % 2 == 0 then Color3.fromRGB(235, 190, 25) else Color3.fromRGB(26, 26, 28), PLASTIC)
	end
	add("EdgeA", V(14, 0.08, 0.1), CF(0, 0.1, 0.78), STEEL, METAL)
	add("EdgeB", V(14, 0.08, 0.1), CF(0, 0.1, -0.78), STEEL, METAL)
	for i = 0, 13 do
		for row = -1, 1, 2 do
			add("Spike", V(0.1, 0.55, 0.1), CF(-6.5 + i * 1, 0.4, row * 0.35), STEEL, METAL)
		end
	end
end

-- Builds the model. Parts never collide or take raycasts, so a gun in the hand can't block a shot.
function StoreItems.build(id: string, opts: Opts?): Model
	local options: Opts = opts or {}
	local model = Instance.new("Model")
	model.Name = id
	local handle: Part? = nil

	local function add(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, extra: Extra?): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Color = color
		part.Material = material
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		if extra then
			if extra.shape then
				part.Shape = extra.shape
			end
			part.Transparency = extra.transparency or 0
			part.Reflectance = extra.reflectance or 0
		end
		if not handle then
			handle = part
			part.Name = "Handle"
			part.CFrame = CFrame.identity
			part.Parent = model
			model.PrimaryPart = part
			return part
		end
		part.CFrame = cf
		part.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = part
		weld.Parent = part
		return part
	end

	local builder = builders[id]
	if builder then
		builder(add, options)
	else
		add("Handle", V(0.5, 0.5, 0.5), CFrame.identity, STEEL, PLASTIC)
	end

	local item = StoreItems.byId[id]
	if options.held and item and item.heldScale then
		model:ScaleTo(item.heldScale)
	end
	return model
end

return StoreItems
