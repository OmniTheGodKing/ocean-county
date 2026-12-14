--!strict
-- Clothing Locker data (system 6) and the code that puts an outfit on a character.
-- Both sides use it: the server dresses the real character (WardrobeService), the Locker menu dresses a
-- clone of your own character for the preview (LockerController). One look, one place.
--
-- Textures: shirtId and pantsId are empty on purpose, nothing is uploaded yet (docs/UPLOAD_QUEUE.md).
-- Empty means the fallback: body part colours plus gear parts welded to the standard accessory attachments.
-- Fill an id later and that piece becomes a real Shirt or Pants. Gear stays on top of either one.
-- The matching original PNGs are in assets/clothing, listed in manifest.json (tools/clothing/make_clothing.js).
--
-- Everything the player had on is stashed in attributes on the character itself (OCOrig*), so
-- Outfits.clear can always put it back, on the server or in a preview clone.
--
-- Emblems: GPD is a city shield, no star, no "Ocean County". The star is OCSO's alone.
-- CSHP, SBI, OCFD and OCEMS have their own original marks. Only these in this file draw one.
--
-- Joints: R15 uses AnimationConstraint rigs now, so nothing here touches joints. Gear hangs off the
-- standard accessory attachments with plain Welds, the same as any avatar accessory.

local TeamConfig = require(script.Parent.TeamConfig)

export type Emblem = "Shield" | "Star" | "Disc" | "Diamond" | "Cross" | "Asterisk" | "Gear" | "None"

export type Look = {
	shirt: Color3,
	sleeves: "long" | "short",
	pants: Color3,
	boots: Color3,
	gloves: Color3?,
	metal: Color3?, -- badge metal
	inner: Color3?, -- badge enamel
	vest: Color3?,
	vestText: string?, -- printed across the back of the vest
	hat: Color3?,
	hatTrim: Color3?,
	tie: Color3?,
	hivis: Color3?,
	fur: Color3?,
}

export type Outfit = {
	id: string,
	teamId: string, -- "Civilian" for work clothes
	job: string?, -- civilian job id for work clothes
	unit: string?, -- TeamConfig.units id: needs its requirements
	kind: "uniform" | "dress" | "kit" | "jacket" | "work" | "tactical",
	name: string,
	description: string,
	price: number, -- 0 = free, otherwise game cash, paid once
	shirtId: string,
	pantsId: string,
	look: Look,
	gear: { string },
	emblem: Emblem,
}

local rgb = Color3.fromRGB
local SILVER, GOLD = rgb(196, 202, 210), rgb(208, 170, 70)
local BLACK, LEATHER = rgb(24, 24, 26), rgb(26, 24, 22)

local list: { Outfit } = {}
local byId: { [string]: Outfit } = {}

local function add(o: {
	id: string,
	teamId: string,
	job: string?,
	unit: string?,
	kind: "uniform" | "dress" | "kit" | "jacket" | "work" | "tactical",
	name: string,
	description: string,
	price: number,
	look: Look,
	gear: { string },
	emblem: Emblem,
})
	local outfit: Outfit = {
		id = o.id,
		teamId = o.teamId,
		job = o.job,
		unit = o.unit,
		kind = o.kind,
		name = o.name,
		description = o.description,
		price = o.price,
		shirtId = "", -- paste "rbxassetid://..." here after the upload is approved
		pantsId = "",
		look = o.look,
		gear = o.gear,
		emblem = o.emblem,
	}
	table.insert(list, outfit)
	byId[outfit.id] = outfit
end

local function with(look: Look, change: { [string]: any }): Look
	local copy: any = table.clone(look)
	for key, value in change do
		copy[key] = value
	end
	return copy
end

-- ---------------------------------------------------------------- police agencies
type Agency = {
	teamId: string,
	prefix: string,
	who: string, -- "Greenville police officers"
	emblem: Emblem,
	metal: Color3,
	inner: Color3,
	vestText: string,
	dressPrice: number,
	dressHat: string, -- headwear for Class A
	dutyHat: string?, -- headwear for Class B
	utilHat: string?, -- headwear for Class C
	dress: Color3,
	shirt: Color3,
	pants: Color3,
	util: Color3,
	utilPants: Color3,
	parka: Color3,
	polo: Color3,
	vest: Color3,
	hat: Color3,
	trim: Color3,
	tone: string, -- one line of flavour
}

local function law(a: Agency)
	local base: Look = {
		shirt = a.shirt,
		sleeves = "long",
		pants = a.pants,
		boots = BLACK,
		metal = a.metal,
		inner = a.inner,
		vest = a.vest,
		vestText = a.vestText,
		hat = a.hat,
		hatTrim = a.trim,
		tie = rgb(18, 18, 22),
		fur = rgb(214, 208, 196),
	}
	local function head(hat: string?, ...: string): { string }
		local gear: { string } = { ... }
		if hat then
			table.insert(gear, hat)
		end
		return gear
	end
	local function outfit(suffix: string, kind: "uniform" | "dress" | "kit" | "jacket", name: string, description: string, price: number, look: Look, gear: { string })
		add({ id = `{a.prefix}_{suffix}`, teamId = a.teamId, kind = kind, name = name, description = description, price = price, look = look, gear = gear, emblem = a.emblem })
	end
	local dutyLong = with(base, {})
	local dutyShort = with(base, { sleeves = "short" })
	local utilLong = with(base, { shirt = a.util, pants = a.utilPants })
	local utilShort = with(base, { shirt = a.util, pants = a.utilPants, sleeves = "short" })

	outfit("classa", "dress", "Class A Uniform", `The dress uniform: {a.tone} Worn to ceremonies, funerals and court, with the dress cover and a tie. Dress uniforms cost cash once.`, a.dressPrice,
		with(base, { shirt = a.dress, pants = a.dress:Lerp(BLACK, 0.2) }), head(a.dressHat, "Badge", "Tie"))
	outfit("classb_long", "uniform", "Class B Long Sleeve Uniform", `The everyday button shirt for {a.who}, long sleeves with the badge over the left pocket and the duty belt on.`, 0, dutyLong,
		head(a.dutyHat, "Badge", "Belt", "Radio"))
	outfit("classb_short", "uniform", "Class B Short Sleeve Uniform", `The same crisp button shirt as the long sleeve, cut short for warm days and long shifts.`, 0, dutyShort,
		head(a.dutyHat, "Badge", "Belt", "Radio"))
	outfit("classc_long", "uniform", "Class C Long Sleeve Uniform", `A rugged utility uniform with zip front, cargo pockets and a duty belt. Built for the road and the rough calls.`, 0, utilLong,
		head(a.utilHat, "Badge", "Belt", "Radio"))
	outfit("classc_short", "uniform", "Class C Short Sleeve Uniform", `The utility uniform with the sleeves cut short. Cooler in summer, and the pockets still hold everything.`, 0, utilShort,
		head(a.utilHat, "Badge", "Belt", "Radio"))
	outfit("parka", "jacket", "Class C Parka Uniform", `A hooded cold-weather parka with a fur-trimmed hood and reflective bands, for winter shifts and long nights outside.`, 0,
		with(base, { shirt = a.parka, pants = a.utilPants }), { "Badge", "Collar", "Belt" })
	outfit("polo", "uniform", "Polo Uniform", `A knit polo with the agency name across the back. For desk days, community events and the quiet side of the job.`, 0,
		with(base, { shirt = a.polo, sleeves = "short" }), { "Badge", "Belt" })
	outfit("classb_kit", "kit", "Class B Kit", `Class B long sleeve with a ballistic vest worn over it, plus the duty belt and shoulder radio. Heavier, and what most patrol shifts wear.`, 0,
		dutyLong, head(a.dutyHat, "Badge", "Belt", "Vest", "Radio"))
	outfit("classc_kit", "kit", "Class C Long Kit Bulletproof", `The long sleeve utility uniform with a bulletproof vest and full duty belt, for calls where somebody might shoot back.`, 0,
		utilLong, head(a.utilHat, "Badge", "Belt", "Vest", "Radio"))
	outfit("polo_kit", "kit", "Polo Kit", `A polo under a bulletproof vest with the duty belt, for plainclothes-style patrol and warrants in the heat.`, 0,
		with(base, { shirt = a.polo, sleeves = "short" }), { "Badge", "Belt", "Vest" })
end

law({
	teamId = "GPD", prefix = "gpd", who = "Greenville officers", emblem = "Shield", metal = SILVER, inner = rgb(26, 40, 80), vestText = "POLICE",
	dressPrice = 400, dressHat = "DressCap", dutyHat = nil, utilHat = "Cap",
	dress = rgb(24, 34, 60), shirt = rgb(40, 58, 98), pants = rgb(26, 32, 52), util = rgb(30, 32, 38), utilPants = rgb(28, 30, 34),
	parka = rgb(30, 36, 52), polo = rgb(30, 44, 78), vest = rgb(20, 24, 34), hat = rgb(24, 34, 60), trim = SILVER,
	tone = "midnight blue wool, silver buttons and the Greenville city shield.",
})
law({
	teamId = "OCSO", prefix = "ocso", who = "county deputies", emblem = "Star", metal = GOLD, inner = rgb(60, 44, 28), vestText = "SHERIFF",
	dressPrice = 450, dressHat = "DressCap", dutyHat = nil, utilHat = "Cap",
	dress = rgb(70, 54, 38), shirt = rgb(98, 102, 106), pants = rgb(34, 34, 36), util = rgb(58, 52, 46), utilPants = rgb(38, 34, 30),
	parka = rgb(66, 56, 44), polo = rgb(104, 84, 58), vest = rgb(36, 32, 28), hat = rgb(70, 54, 38), trim = GOLD,
	tone = "brown wool with gold braid and the sheriff's star.",
})
law({
	teamId = "CSHP", prefix = "cshp", who = "state troopers", emblem = "Disc", metal = GOLD, inner = rgb(34, 56, 44), vestText = "STATE PATROL",
	dressPrice = 500, dressHat = "Campaign", dutyHat = "Campaign", utilHat = "Cap",
	dress = rgb(172, 156, 120), shirt = rgb(184, 168, 132), pants = rgb(48, 58, 46), util = rgb(84, 92, 76), utilPants = rgb(52, 58, 46),
	parka = rgb(58, 64, 52), polo = rgb(166, 150, 112), vest = rgb(40, 44, 36), hat = rgb(150, 132, 96), trim = rgb(70, 56, 40),
	tone = "tan wool with a forest green trouser stripe and the campaign hat the Highway Patrol is known for.",
})

-- Tactical unit kits: free once the requirements are met (TeamConfig.units, checked on the server)
local function tactical(unit: string, teamId: string, prefix: string, name: string, description: string, color: Color3, emblem: Emblem, metal: Color3, vestText: string)
	add({
		id = `{prefix}_{string.lower(unit)}`, teamId = teamId, unit = unit, kind = "tactical", name = name, description = description, price = 0,
		look = {
			shirt = color, sleeves = "long", pants = color:Lerp(BLACK, 0.12), boots = BLACK, gloves = rgb(24, 24, 26), metal = metal, inner = rgb(20, 22, 26),
			vest = color:Lerp(BLACK, 0.25), vestText = vestText, hat = color:Lerp(BLACK, 0.35), hatTrim = rgb(24, 24, 26),
		},
		gear = { "Belt", "Carrier", "Radio", "Helmet" }, emblem = emblem,
	})
end
tactical("SWAT", "GPD", "gpd", "GPD SWAT Kit", "Black tactical fatigues with a plate carrier, ballistic helmet and gloves. Greenville's high-risk warrant team.", rgb(30, 32, 36), "Shield", SILVER, "SWAT")
tactical("SERT", "OCSO", "ocso", "OCSO SERT Kit", "Olive tactical fatigues, plate carrier and helmet for the Sheriff's Emergency Response Team at the jail and out in the county.", rgb(68, 74, 54), "Star", GOLD, "SERT")
tactical("ERT", "CSHP", "cshp", "CSHP ERT Kit", "Steel grey tactical fatigues, plate carrier and helmet for the Highway Patrol's Emergency Response Team.", rgb(48, 56, 70), "Disc", GOLD, "ERT")

-- ---------------------------------------------------------------- SBI
local SBI_LOOK: Look = {
	shirt = rgb(44, 46, 52), sleeves = "long", pants = rgb(34, 36, 40), boots = BLACK, metal = GOLD, inner = rgb(24, 26, 32),
	vest = rgb(26, 28, 32), vestText = "SBI", tie = rgb(120, 30, 36), hat = rgb(26, 28, 32), hatTrim = rgb(24, 24, 26),
}
local function sbi(suffix: string, kind: "uniform" | "dress" | "kit" | "jacket", name: string, description: string, price: number, look: Look, gear: { string })
	add({ id = `sbi_{suffix}`, teamId = "SBI", kind = kind, name = name, description = description, price = price, look = look, gear = gear, emblem = "Diamond" })
end
sbi("suit", "dress", "Charcoal Suit", "A charcoal two-piece suit, white shirt and red tie with the diamond badge on the belt. Plainclothes investigators wear it to court and to the scene.", 500,
	SBI_LOOK, { "Badge", "Tie" })
sbi("shirt", "uniform", "Shirt and Tie", "A white dress shirt with a navy tie and the badge clipped on. Office wear for case work and interviews.", 0,
	with(SBI_LOOK, { shirt = rgb(226, 228, 232), tie = rgb(26, 30, 52) }), { "Badge", "Tie" })
sbi("polo", "uniform", "Black Polo", "A black knit polo with SBI in gold on the chest. Low profile for surveillance and community work.", 0,
	with(SBI_LOOK, { shirt = rgb(34, 36, 40), sleeves = "short" }), { "Badge", "Belt" })
sbi("polo_kit", "kit", "Polo Kit", "The black polo under a bulletproof vest with the duty belt, for plainclothes arrests.", 0,
	with(SBI_LOOK, { shirt = rgb(34, 36, 40), sleeves = "short" }), { "Badge", "Belt", "Vest" })
sbi("raid", "jacket", "Raid Jacket", "A black raid jacket with big gold SBI letters across the back so nobody doubts who just came through the door. A specialty jacket, bought once.", 350,
	with(SBI_LOOK, { shirt = rgb(28, 29, 32), pants = rgb(28, 28, 30) }), { "Badge", "Belt" })
sbi("raid_kit", "kit", "Raid Kit", "The raid jacket with a plate carrier and shoulder radio over it, for search warrants and arrests.", 350,
	with(SBI_LOOK, { shirt = rgb(28, 29, 32), pants = rgb(28, 28, 30), gloves = rgb(24, 24, 26) }), { "Badge", "Belt", "Carrier", "Radio" })
sbi("wind", "jacket", "Windbreaker", "A navy windbreaker with the bureau name across the back. Light, quiet, and easy to lose in a crowd.", 0,
	with(SBI_LOOK, { shirt = rgb(24, 32, 46), pants = rgb(28, 28, 30) }), { "Badge", "Belt" })

-- ---------------------------------------------------------------- fire
local FD_LOOK: Look = {
	shirt = rgb(112, 138, 172), sleeves = "long", pants = rgb(30, 38, 62), boots = rgb(30, 26, 22), metal = GOLD, inner = rgb(120, 24, 24),
	vest = rgb(30, 38, 62), hat = rgb(196, 40, 36), hatTrim = GOLD, tie = rgb(26, 26, 30), hivis = rgb(196, 220, 60),
}
local function fd(suffix: string, kind: "uniform" | "dress" | "kit" | "jacket", name: string, description: string, price: number, look: Look, gear: { string })
	add({ id = `fd_{suffix}`, teamId = "OCFD", kind = kind, name = name, description = description, price = price, look = look, gear = gear, emblem = "Cross" })
end
fd("classa", "dress", "Class A Uniform", "The navy dress uniform with gold stripes and the department cross, for funerals, ceremonies and promotions. Dress uniforms cost cash once.", 450,
	with(FD_LOOK, { shirt = rgb(26, 34, 58), pants = rgb(24, 30, 48), hat = rgb(26, 34, 58) }), { "Badge", "Tie", "DressCap" })
fd("classb_long", "uniform", "Station Shirt Long Sleeve", "The light blue station shirt with the cross badge and a utility belt. What crews wear around the firehouse and on inspections.", 0,
	FD_LOOK, { "Badge", "UtilityBelt" })
fd("classb_short", "uniform", "Station Shirt Short Sleeve", "The same light blue station shirt with short sleeves, for summer shifts at the station.", 0,
	with(FD_LOOK, { sleeves = "short" }), { "Badge", "UtilityBelt" })
fd("tee", "uniform", "Station T-Shirt", "A red department t-shirt with OCFD on the chest and the engine company on the back. For chores, the gym and the kitchen.", 0,
	with(FD_LOOK, { shirt = rgb(146, 30, 30), sleeves = "short" }), { "UtilityBelt" })
fd("turnout", "kit", "Turnout Gear", "A tan turnout coat and bunker pants with lime reflective bands, topped with a fire helmet. What goes on when the tones drop.", 0,
	with(FD_LOOK, { shirt = rgb(172, 140, 86), pants = rgb(172, 140, 86), gloves = rgb(36, 32, 28), boots = rgb(26, 22, 18) }), { "FireHelmet" })
fd("fullgear", "kit", "Full Gear with Air Pack", "Turnout coat, bunker pants, helmet and an air pack on the back for the working fire. Heavy, hot, and the only way into a smoke-filled room.", 0,
	with(FD_LOOK, { shirt = rgb(172, 140, 86), pants = rgb(172, 140, 86), gloves = rgb(36, 32, 28), boots = rgb(26, 22, 18) }), { "FireHelmet", "AirPack", "UtilityBelt" })
fd("wildland", "uniform", "Wildland Uniform", "A yellow fire-resistant shirt and green work pants with a hard hat, for brush fires and fields where engines cannot reach.", 0,
	with(FD_LOOK, { shirt = rgb(214, 184, 62), pants = rgb(74, 84, 52), hat = rgb(214, 184, 62), gloves = rgb(120, 96, 60) }), { "HardHat", "UtilityBelt" })
fd("jacket", "jacket", "Station Jacket", "A navy jacket with lime reflective bands and OCFD on the back, for cold nights between calls.", 0,
	with(FD_LOOK, { shirt = rgb(30, 38, 62) }), { "Badge", "UtilityBelt" })

-- ---------------------------------------------------------------- EMS
local EMS_LOOK: Look = {
	shirt = rgb(184, 194, 208), sleeves = "long", pants = rgb(34, 44, 74), boots = BLACK, metal = rgb(226, 232, 238), inner = rgb(30, 48, 96),
	vest = rgb(30, 40, 68), hat = rgb(30, 40, 70), hatTrim = SILVER, tie = rgb(30, 30, 36), hivis = rgb(240, 130, 36),
}
local function ems(suffix: string, kind: "uniform" | "dress" | "kit" | "jacket", name: string, description: string, price: number, look: Look, gear: { string })
	add({ id = `ems_{suffix}`, teamId = "OCEMS", kind = kind, name = name, description = description, price = price, look = look, gear = gear, emblem = "Asterisk" })
end
ems("classa", "dress", "Class A Uniform", "The navy dress uniform with silver trim and the EMS emblem, for ceremonies and hospital events. Dress uniforms cost cash once.", 400,
	with(EMS_LOOK, { shirt = rgb(30, 40, 70), pants = rgb(26, 34, 58) }), { "Badge", "Tie", "DressCap" })
ems("classb_long", "uniform", "Class B Long Sleeve Uniform", "A pale blue button shirt with the EMS emblem over the pocket, and a utility belt with shears and gloves.", 0,
	EMS_LOOK, { "Badge", "UtilityBelt", "Radio" })
ems("classb_short", "uniform", "Class B Short Sleeve Uniform", "The pale blue uniform shirt with short sleeves, easier to work in when you are kneeling at a patient all shift.", 0,
	with(EMS_LOOK, { sleeves = "short" }), { "Badge", "UtilityBelt", "Radio" })
ems("polo", "uniform", "Polo Uniform", "An orange knit polo with OCEMS on the back. Bright enough that a patient can spot you across a parking lot.", 0,
	with(EMS_LOOK, { shirt = rgb(196, 92, 34), sleeves = "short" }), { "Badge", "UtilityBelt" })
ems("scrubs", "uniform", "Scrubs", "Teal scrubs for hospital handoffs and time in the ER. Light, loose, and easy to wash.", 0,
	with(EMS_LOOK, { shirt = rgb(38, 130, 140), pants = rgb(38, 130, 140), sleeves = "short", boots = rgb(236, 236, 240) }), {})
ems("jumpsuit", "uniform", "Flight Jumpsuit", "A navy jumpsuit with orange reflective bands, a zip front and cargo pockets, the all-in-one most crews pick for rescue calls.", 0,
	with(EMS_LOOK, { shirt = rgb(30, 40, 68), pants = rgb(30, 40, 68) }), { "Badge", "UtilityBelt", "Radio" })
ems("jacket", "jacket", "EMS Jacket", "A navy jacket with orange reflective bands and PARAMEDIC across the back, so people at a crash scene know who to wave over.", 0,
	with(EMS_LOOK, { shirt = rgb(30, 40, 68) }), { "Badge", "UtilityBelt" })
ems("trauma", "kit", "Trauma Kit", "The orange polo with a high-visibility vest and a loaded utility belt, for roadside calls where traffic does not slow down.", 0,
	with(EMS_LOOK, { shirt = rgb(196, 92, 34), sleeves = "short" }), { "Badge", "UtilityBelt", "HiVis" })

-- ---------------------------------------------------------------- civilian work clothes
local function work(job: string, name: string, description: string, look: Look, gear: { string }, emblem: Emblem?)
	add({ id = `work_{string.lower(job)}`, teamId = "Civilian", job = job, kind = "work", name = name, description = description, price = 0, look = look, gear = gear, emblem = emblem or "None" })
end
local DENIM = rgb(58, 82, 120)
work("Trucker", "Trucker Work Clothes", "A grey work shirt and worn jeans with a ball cap. Comfortable for a long haul, with a name stitched on the chest.",
	{ shirt = rgb(118, 124, 134), sleeves = "long", pants = DENIM, boots = rgb(60, 40, 26), hat = rgb(150, 40, 36) }, { "Cap" })
work("Bus", "Bus Driver Uniform", "A light blue short sleeve shirt with a navy tie and trousers, plus a city transit cap. Neat enough for the people who ride every day.",
	{ shirt = rgb(150, 180, 214), sleeves = "short", pants = rgb(28, 36, 58), boots = BLACK, hat = rgb(28, 36, 58), tie = rgb(26, 36, 66) }, { "Cap", "Tie" })
work("Taxi", "Taxi Driver Clothes", "A white shirt with a black tie and slacks, topped with a yellow cap so fares can pick you out of a line of cars.",
	{ shirt = rgb(226, 228, 230), sleeves = "short", pants = rgb(28, 28, 30), boots = BLACK, hat = rgb(240, 190, 40), tie = rgb(26, 26, 28) }, { "Cap", "Tie" })
work("Tow", "Tow Operator Coveralls", "Charcoal coveralls with an orange reflective band, tough enough for chains, grease and a roadside at night.",
	{ shirt = rgb(62, 64, 70), sleeves = "long", pants = rgb(62, 64, 70), boots = BLACK, gloves = rgb(120, 96, 60), hat = rgb(240, 130, 36), hivis = rgb(240, 130, 36) }, { "Cap", "UtilityBelt" })
work("Stocker", "Quik Mart Uniform", "A red knit polo with the Quik Mart name, khaki pants and a cap. Easy to spot in the aisles when a customer needs help.",
	{ shirt = rgb(176, 36, 40), sleeves = "short", pants = rgb(168, 150, 112), boots = rgb(60, 40, 26), hat = rgb(176, 36, 40) }, { "Cap" })
work("Mechanic", "Mechanic Coveralls", "Navy coveralls with a name patch and a cap, shop tools on the belt. The grease stains come free.",
	{ shirt = rgb(36, 54, 92), sleeves = "long", pants = rgb(36, 54, 92), boots = BLACK, gloves = rgb(120, 96, 60), hat = rgb(36, 54, 92) }, { "Cap", "UtilityBelt" }, "Gear")
work("PublicWorks", "Public Works Crew Gear", "A grey work shirt with an orange high-visibility vest and a hard hat, so plow drivers and traffic can see the crew from far off.",
	{ shirt = rgb(90, 96, 100), sleeves = "long", pants = rgb(50, 56, 66), boots = rgb(60, 40, 26), gloves = rgb(120, 96, 60), hat = rgb(240, 130, 36), hivis = rgb(240, 130, 36) }, { "HardHat", "HiVis", "UtilityBelt" }, "Gear")
work("Construction", "Construction Site Gear", "A tan duck canvas shirt and jeans with a yellow high-visibility vest and hard hat. Site rules say the hat stays on.",
	{ shirt = rgb(150, 120, 80), sleeves = "long", pants = DENIM, boots = rgb(60, 40, 26), gloves = rgb(120, 96, 60), hat = rgb(236, 196, 36), hivis = rgb(214, 228, 60) }, { "HardHat", "HiVis", "UtilityBelt" })
work("Farmer", "Farmer Clothes", "A red plaid shirt, blue overalls and a straw hat. Good for long days in the field and a lot of sun.",
	{ shirt = rgb(150, 50, 44), sleeves = "long", pants = rgb(66, 90, 126), boots = rgb(60, 40, 26), hat = rgb(214, 190, 120), hatTrim = rgb(90, 56, 30) }, { "StrawHat" })
work("Logger", "Logger Clothes", "A green plaid flannel and canvas work pants with an orange hard hat, for cutting timber out in Millbrook.",
	{ shirt = rgb(42, 84, 52), sleeves = "long", pants = rgb(96, 84, 60), boots = rgb(60, 40, 26), gloves = rgb(120, 96, 60), hat = rgb(240, 130, 36) }, { "HardHat", "UtilityBelt" })

-- ---------------------------------------------------------------- lookups
local Outfits = { list = list, byId = byId }

-- Outfits on offer for a job-menu entry id: an agency id ("GPD") or a civilian job id ("Trucker")
function Outfits.forEntry(entryId: string): { Outfit }
	local out: { Outfit } = {}
	for _, o in list do
		if (o.job == nil and o.teamId == entryId) or o.job == entryId then
			table.insert(out, o)
		end
	end
	return out
end

-- The key the save uses for "last outfit worn" (profile.outfit): team id, or job id for work clothes
function Outfits.slotOf(o: Outfit): string
	return o.job or o.teamId
end

function Outfits.unitOf(o: Outfit): TeamConfig.UnitConfig?
	if not o.unit then
		return nil
	end
	for _, unit in TeamConfig.units do
		if unit.id == o.unit and unit.agency == o.teamId then
			return unit
		end
	end
	return nil
end

-- ---------------------------------------------------------------- building gear
type Ctx = {
	char: Model,
	k: Vector3, -- torso scale against the default R15 body
	hk: Vector3, -- head scale
	look: Look,
	emblem: Emblem,
	textured: boolean, -- a real shirt is on, so painted details are not repeated in 3D
	lift: number, -- how far chest items stand off the body when a vest is worn (studs)
}

type Piece = {
	add: (size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?) -> Part,
	cyl: (diameter: number, height: number, offset: CFrame, color: Color3, material: Enum.Material?) -> Part,
	ball: (size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?) -> Part,
	finish: () -> (),
}

local DEFAULT_TORSO = Vector3.new(2, 1.6, 1)
local DEFAULT_HEAD = Vector3.new(2, 1, 1)

local function findAttachment(char: Model, names: { string }): Attachment?
	for _, name in names do
		local found = char:FindFirstChild(name, true)
		if found and found:IsA("Attachment") and found.Parent and found.Parent:IsA("BasePart") then
			return found
		end
	end
	return nil
end

local function basePart(size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Size = Vector3.new(math.max(size.X, 0.04), math.max(size.Y, 0.04), math.max(size.Z, 0.04))
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	-- Gear never touches physics or raycasts: it is dressing, not a body
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Anchored = false
	return p
end

-- Starts an accessory. Every offset is in the character attachment's own space, scaled by k, so one set
-- of numbers fits tall, short, wide and slim R15 bodies. The first piece added becomes the Handle.
local function piece(ctx: Ctx, name: string, accType: Enum.AccessoryType, attachNames: { string }, k: Vector3): Piece?
	local anchor = findAttachment(ctx.char, attachNames)
	if not anchor then
		return nil
	end
	local acc = Instance.new("Accessory")
	acc.Name = name
	acc.AccessoryType = accType
	acc:SetAttribute("OCGear", true)
	local handle: Part? = nil
	local handleOffset = CFrame.new()

	local function scaled(offset: CFrame): CFrame
		return CFrame.new(offset.Position * k) * offset.Rotation
	end
	local function place(p: Part, offset: CFrame)
		local at = scaled(offset)
		local first = handle
		if not first then
			p.Name = "Handle"
			handle = p
			handleOffset = at
			p.Parent = acc
			return
		end
		p.Parent = acc
		local weld = Instance.new("Weld")
		weld.Name = "GearWeld"
		weld.Part0 = first
		weld.Part1 = p
		weld.C0 = handleOffset:Inverse() * at
		weld.C1 = CFrame.new()
		weld.Parent = p
	end

	local self: Piece = {} :: any
	self.add = function(size, offset, color, material)
		local p = basePart(size * k, color, material)
		place(p, offset)
		return p
	end
	self.cyl = function(diameter, height, offset, color, material)
		-- Cylinders lie along X, so turn them to stand up
		local p = basePart(Vector3.new(height * k.Y, diameter * k.X, diameter * k.Z), color, material)
		p.Shape = Enum.PartType.Cylinder
		place(p, offset * CFrame.Angles(0, 0, math.pi / 2))
		return p
	end
	self.ball = function(size, offset, color, material)
		local p = basePart(size * k, color, material)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
		place(p, offset)
		return p
	end
	self.finish = function()
		local h = handle
		if not h then
			acc:Destroy()
			return
		end
		local mine = Instance.new("Attachment")
		mine.Name = anchor.Name
		mine.CFrame = handleOffset:Inverse()
		mine.Parent = h
		h.CFrame = (anchor.Parent :: BasePart).CFrame * anchor.CFrame * handleOffset
		-- Welds only move parts inside the workspace, and the locker preview isn't in it, so put each piece in place too
		for _, p in acc:GetChildren() do
			local own = p:FindFirstChild("GearWeld")
			if p:IsA("BasePart") and own and own:IsA("Weld") then
				p.CFrame = h.CFrame * own.C0
			end
		end
		local weld = Instance.new("Weld")
		weld.Name = "AccessoryWeld"
		weld.Part0 = anchor.Parent :: BasePart
		weld.Part1 = h
		weld.C0 = anchor.CFrame
		weld.C1 = mine.CFrame
		weld.Parent = h
		acc.Parent = ctx.char
	end
	return self
end

local FRONT = { "BodyFrontAttachment", "WaistFrontAttachment" }
local BACK = { "BodyBackAttachment" }
local WAIST = { "WaistCenterAttachment", "WaistFrontAttachment" }
local HEAD = { "HatAttachment" }
local CF = CFrame.new
local V3 = Vector3.new
local PLASTIC, FABRIC, METAL = Enum.Material.SmoothPlastic, Enum.Material.Fabric, Enum.Material.Metal

local function darker(c: Color3, f: number): Color3
	return c:Lerp(BLACK, 1 - f)
end

-- A badge made of small flat parts. Shape follows the emblem kind.
local function badgeAt(p: Piece, kind: Emblem, x: number, y: number, z: number, metal: Color3, enamel: Color3)
	local rim = darker(metal, 0.55)
	if kind == "Shield" then
		-- Stepped shield, flat top, point at the bottom. No star, ever.
		p.add(V3(0.36, 0.16, 0.05), CF(x, y + 0.12, z), rim, METAL)
		p.add(V3(0.32, 0.14, 0.06), CF(x, y + 0.12, z - 0.01), metal, METAL)
		p.add(V3(0.26, 0.12, 0.05), CF(x, y - 0.02, z), rim, METAL)
		p.add(V3(0.22, 0.1, 0.06), CF(x, y - 0.02, z - 0.01), metal, METAL)
		p.add(V3(0.14, 0.1, 0.05), CF(x, y - 0.12, z), rim, METAL)
		p.add(V3(0.1, 0.07, 0.06), CF(x, y - 0.12, z - 0.01), metal, METAL)
		p.add(V3(0.2, 0.2, 0.07), CF(x, y + 0.04, z - 0.025), enamel, PLASTIC)
	elseif kind == "Star" then
		p.add(V3(0.34, 0.34, 0.05), CF(x, y, z) * CFrame.Angles(0, 0, math.rad(45)), rim, METAL)
		p.add(V3(0.3, 0.3, 0.06), CF(x, y, z - 0.01) * CFrame.Angles(0, 0, math.rad(45)), metal, METAL)
		p.add(V3(0.3, 0.3, 0.06), CF(x, y, z - 0.012), metal, METAL)
		p.add(V3(0.13, 0.13, 0.07), CF(x, y, z - 0.03), enamel, PLASTIC)
	elseif kind == "Disc" then
		p.cyl(0.34, 0.05, CF(x, y, z) * CFrame.Angles(math.pi / 2, 0, 0), rim, METAL)
		p.cyl(0.3, 0.06, CF(x, y, z - 0.01) * CFrame.Angles(math.pi / 2, 0, 0), metal, METAL)
		p.cyl(0.2, 0.07, CF(x, y, z - 0.02) * CFrame.Angles(math.pi / 2, 0, 0), enamel, PLASTIC)
	elseif kind == "Diamond" then
		p.add(V3(0.3, 0.3, 0.05), CF(x, y, z) * CFrame.Angles(0, 0, math.rad(45)), rim, METAL)
		p.add(V3(0.26, 0.26, 0.06), CF(x, y, z - 0.01) * CFrame.Angles(0, 0, math.rad(45)), metal, METAL)
		p.add(V3(0.14, 0.14, 0.07), CF(x, y, z - 0.025) * CFrame.Angles(0, 0, math.rad(45)), enamel, PLASTIC)
	elseif kind == "Cross" then
		p.add(V3(0.34, 0.14, 0.05), CF(x, y, z), rim, METAL)
		p.add(V3(0.14, 0.34, 0.05), CF(x, y, z), rim, METAL)
		p.add(V3(0.3, 0.1, 0.06), CF(x, y, z - 0.01), metal, METAL)
		p.add(V3(0.1, 0.3, 0.06), CF(x, y, z - 0.01), metal, METAL)
		p.add(V3(0.1, 0.1, 0.07), CF(x, y, z - 0.025), enamel, PLASTIC)
	elseif kind == "Asterisk" then
		for i = 0, 2 do
			p.add(V3(0.36, 0.09, 0.05), CF(x, y, z) * CFrame.Angles(0, 0, math.rad(60 * i)), metal, METAL)
		end
		p.cyl(0.1, 0.06, CF(x, y, z - 0.02) * CFrame.Angles(math.pi / 2, 0, 0), enamel, PLASTIC)
	elseif kind == "Gear" then
		p.cyl(0.32, 0.05, CF(x, y, z) * CFrame.Angles(math.pi / 2, 0, 0), metal, METAL)
		p.cyl(0.16, 0.07, CF(x, y, z - 0.015) * CFrame.Angles(math.pi / 2, 0, 0), enamel, PLASTIC)
	end
end

local function backText(plate: Part, text: string, color: Color3)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Parent = plate
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 0.5)
	label.Position = UDim2.fromScale(0, 0.04)
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color
	label.Parent = gui
end

type GearBuilder = (Ctx) -> ()
local builders: { [string]: GearBuilder } = {}

builders.Badge = function(ctx)
	if ctx.emblem == "None" then
		return
	end
	local p = piece(ctx, "OCBadge", Enum.AccessoryType.Front, FRONT, ctx.k)
	if not p then
		return
	end
	-- Wearer's left chest is -X. Stand it off the body (and the vest, if there is one)
	badgeAt(p, ctx.emblem, -0.5, 0.3, -0.04 - ctx.lift, ctx.look.metal or SILVER, ctx.look.inner or rgb(20, 28, 52))
	p.finish()
end

builders.Radio = function(ctx)
	local p = piece(ctx, "OCRadio", Enum.AccessoryType.Front, FRONT, ctx.k)
	if not p then
		return
	end
	local z = -0.1 - ctx.lift
	p.add(V3(0.3, 0.5, 0.2), CF(0.6, 0.38, z), rgb(24, 24, 28), PLASTIC)
	p.add(V3(0.22, 0.14, 0.04), CF(0.6, 0.5, z - 0.11), rgb(60, 66, 72), PLASTIC)
	p.add(V3(0.04, 0.45, 0.04), CF(0.7, 0.88, z + 0.02), rgb(20, 20, 22), PLASTIC)
	p.add(V3(0.2, 0.26, 0.1), CF(0.38, 0.62, z - 0.02), rgb(30, 30, 34), PLASTIC)
	p.finish()
end

-- Duty belt: band around the hips, holster, magazine pouches, cuff case, keepers
local function beltParts(ctx: Ctx, duty: boolean)
	local p = piece(ctx, if duty then "OCDutyBelt" else "OCUtilityBelt", Enum.AccessoryType.Waist, WAIST, ctx.k)
	if not p then
		return
	end
	p.add(V3(2.14, 0.28, 1.14), CF(0, 0.0, 0), LEATHER, Enum.Material.Leather)
	p.add(V3(0.3, 0.22, 0.05), CF(0, 0, -0.59), SILVER, METAL)
	if duty then
		p.add(V3(0.3, 0.72, 0.56), CF(1.12, -0.3, -0.1), darker(LEATHER, 0.8), Enum.Material.Leather) -- holster
		p.add(V3(0.2, 0.3, 0.42), CF(1.12, 0.2, -0.1), rgb(40, 42, 46), PLASTIC) -- grip
		p.add(V3(0.1, 0.1, 0.05), CF(1.12, 0.05, -0.4), rgb(20, 20, 22), PLASTIC) -- thumb strap
		p.add(V3(0.3, 0.44, 0.3), CF(-0.5, 0.0, -0.6), LEATHER, Enum.Material.Leather) -- mag pouch
		p.add(V3(0.3, 0.44, 0.3), CF(-0.85, 0.0, -0.55), LEATHER, Enum.Material.Leather)
		p.add(V3(0.5, 0.36, 0.2), CF(0.3, 0.0, 0.6), LEATHER, Enum.Material.Leather) -- cuff case
		p.add(V3(0.3, 0.5, 0.4), CF(-1.12, -0.2, -0.1), rgb(36, 36, 40), PLASTIC) -- taser holster
		p.add(V3(0.18, 0.1, 0.1), CF(-1.12, -0.38, -0.34), rgb(240, 200, 40), PLASTIC)
	else
		p.add(V3(0.4, 0.4, 0.3), CF(1.0, 0.0, -0.55), rgb(40, 44, 50), FABRIC) -- glove pouch
		p.add(V3(0.3, 0.5, 0.26), CF(-0.9, -0.05, -0.56), rgb(48, 52, 58), FABRIC) -- tool pouch
		p.add(V3(0.4, 0.3, 0.2), CF(0.3, 0.0, 0.6), rgb(48, 52, 58), FABRIC)
	end
	p.finish()
end
builders.Belt = function(ctx)
	beltParts(ctx, true)
end
builders.UtilityBelt = function(ctx)
	beltParts(ctx, false)
end

-- Carrier plate and shoulder straps, shared by the vest and the tactical carrier
local function vestParts(ctx: Ctx, name: string, color: Color3, heavy: boolean, hivis: boolean)
	local p = piece(ctx, name, Enum.AccessoryType.Front, FRONT, ctx.k)
	if not p then
		return
	end
	local t = if heavy then 0.26 else 0.2
	local h = if hivis then 1.5 else 1.4
	local w = if hivis then 2.06 else 2.1
	local mat = FABRIC
	local frontZ = -t / 2
	p.add(V3(w, h, t), CF(0, 0.12, frontZ), color, mat) -- first piece: the Handle
	local back = p.add(V3(w, h, t), CF(0, 0.12, 1.0 + t / 2), color, mat)
	for _, side in { -1, 1 } do
		p.add(V3(0.42, 0.1, 1.0 + t * 2), CF(side * 0.64, 0.86, 0.5), color, mat) -- shoulder strap over the top
	end
	if hivis then
		for _, side in { -1, 1 } do
			p.add(V3(0.18, h, 0.02), CF(side * 0.5, 0.12, frontZ - t / 2), rgb(214, 218, 224), METAL)
			p.add(V3(0.18, h, 0.02), CF(side * 0.5, 0.12, 1.0 + t + 0.01), rgb(214, 218, 224), METAL)
		end
		p.add(V3(w, 0.16, 0.02), CF(0, -0.35, frontZ - t / 2), rgb(214, 218, 224), METAL)
		p.add(V3(w, 0.16, 0.02), CF(0, -0.35, 1.0 + t + 0.01), rgb(214, 218, 224), METAL)
	else
		local pouch = darker(color, 0.8)
		local rows = if heavy then 2 else 1
		for row = 1, rows do
			for i = -1, 1 do
				p.add(V3(0.5, 0.42, 0.2), CF(i * 0.62, -0.5 + (row - 1) * 0.4, frontZ - t / 2 - 0.1), pouch, FABRIC)
			end
		end
		p.add(V3(0.8, 0.3, 0.04), CF(0, 0.4, frontZ - t / 2 - 0.02), darker(color, 1.2), FABRIC) -- ID panel
		if heavy then
			for _, side in { -1, 1 } do
				p.add(V3(0.2, 0.7, 0.5), CF(side * 1.12, 0.1, 0.5), darker(color, 0.85), FABRIC) -- side plate pockets
			end
			p.add(V3(0.4, 0.3, 0.06), CF(0.7, 0.45, frontZ - t / 2 - 0.03), darker(color, 0.7), FABRIC) -- admin pouch
		end
		if ctx.look.vestText then
			backText(back, ctx.look.vestText, rgb(236, 236, 240))
		end
	end
	p.finish()
end
builders.Vest = function(ctx)
	vestParts(ctx, "OCVest", ctx.look.vest or rgb(24, 26, 32), false, false)
end
builders.Carrier = function(ctx)
	vestParts(ctx, "OCCarrier", ctx.look.vest or rgb(24, 26, 32), true, false)
end
builders.HiVis = function(ctx)
	vestParts(ctx, "OCHiVis", ctx.look.hivis or rgb(214, 228, 60), false, true)
end

-- Painted on the real shirt, so only the fallback needs the 3D tie
builders.Tie = function(ctx)
	if ctx.textured then
		return
	end
	local p = piece(ctx, "OCTie", Enum.AccessoryType.Front, FRONT, ctx.k)
	if not p then
		return
	end
	local color = ctx.look.tie or rgb(18, 18, 22)
	local z = -0.05 - ctx.lift
	p.add(V3(0.2, 0.9, 0.04), CF(0, 0.2, z), color, FABRIC)
	p.add(V3(0.2, 0.16, 0.07), CF(0, 0.66, z - 0.01), darker(color, 0.8), FABRIC)
	p.add(V3(0.26, 0.05, 0.06), CF(0, 0.2, z - 0.02), SILVER, METAL)
	p.finish()
end

builders.Collar = function(ctx)
	local p = piece(ctx, "OCCollar", Enum.AccessoryType.Neck, { "NeckAttachment", "NeckRigAttachment" }, ctx.k)
	if not p then
		return
	end
	local fur = ctx.look.fur or rgb(214, 208, 196)
	p.ball(V3(1.5, 0.4, 1.1), CF(0, 0.05, 0), fur, FABRIC)
	p.ball(V3(0.5, 0.36, 0.5), CF(0, 0.12, 0.45), darker(fur, 0.9), FABRIC)
	p.finish()
end

builders.AirPack = function(ctx)
	local p = piece(ctx, "OCAirPack", Enum.AccessoryType.Back, BACK, ctx.k)
	if not p then
		return
	end
	p.add(V3(1.1, 1.3, 0.14), CF(0, 0.1, 0.1), rgb(30, 30, 34), PLASTIC)
	for _, side in { -1, 1 } do
		p.cyl(0.4, 1.2, CF(side * 0.27, 0.1, 0.32), rgb(214, 214, 218), METAL)
		p.cyl(0.42, 0.1, CF(side * 0.27, 0.72, 0.32), rgb(40, 40, 44), METAL)
	end
	p.add(V3(1.6, 0.2, 0.1), CF(0, 0.75, -0.0), rgb(30, 30, 34), FABRIC)
	p.finish()
end

-- Headwear. HatAttachment is the top of the head, so everything sits at or under y = 0.
local function hatPiece(ctx: Ctx): Piece?
	return piece(ctx, "OCHat", Enum.AccessoryType.Hat, HEAD, ctx.hk)
end

builders.Cap = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(30, 36, 52)
	p.ball(V3(1.32, 0.78, 1.32), CF(0, -0.12, 0), c, FABRIC)
	p.add(V3(1.0, 0.05, 0.62), CF(0, -0.3, -0.78) * CFrame.Angles(math.rad(10), 0, 0), darker(c, 0.7), PLASTIC)
	p.add(V3(0.1, 0.06, 0.1), CF(0, 0.26, 0), darker(c, 0.8), FABRIC)
	p.finish()
end

builders.DressCap = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(24, 34, 60)
	local trim = ctx.look.hatTrim or SILVER
	p.cyl(1.38, 0.42, CF(0, -0.15, 0), c, FABRIC)
	p.cyl(1.56, 0.12, CF(0, 0.1, 0), c, FABRIC)
	p.cyl(1.4, 0.1, CF(0, -0.3, 0), darker(c, 0.6), FABRIC)
	p.add(V3(1.1, 0.05, 0.62), CF(0, -0.34, -0.8) * CFrame.Angles(math.rad(8), 0, 0), BLACK, PLASTIC)
	p.add(V3(1.0, 0.04, 0.08), CF(0, -0.32, -0.74), trim, METAL)
	p.add(V3(0.2, 0.22, 0.05), CF(0, -0.08, -0.7), trim, METAL)
	p.finish()
end

builders.Campaign = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(150, 132, 96)
	local band = ctx.look.hatTrim or rgb(70, 56, 40)
	p.cyl(2.3, 0.06, CF(0, -0.28, 0), c, FABRIC) -- flat brim all the way round
	p.cyl(1.22, 0.64, CF(0, 0.05, 0), c, FABRIC)
	p.cyl(0.92, 0.1, CF(0, 0.4, 0), darker(c, 0.85), FABRIC) -- pinched crown top
	p.cyl(1.25, 0.12, CF(0, -0.16, 0), band, FABRIC)
	p.add(V3(0.14, 0.14, 0.05), CF(0, -0.16, -0.62), GOLD, METAL)
	p.finish()
end

builders.Helmet = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(30, 32, 36)
	p.ball(V3(1.5, 1.0, 1.55), CF(0, -0.1, 0), c, PLASTIC)
	p.add(V3(0.5, 0.22, 0.26), CF(0, 0.08, -0.72), rgb(20, 20, 22), PLASTIC) -- helmet mount
	p.add(V3(0.1, 0.34, 0.8), CF(0.74, -0.1, 0), rgb(20, 20, 22), PLASTIC) -- side rails
	p.add(V3(0.1, 0.34, 0.8), CF(-0.74, -0.1, 0), rgb(20, 20, 22), PLASTIC)
	p.add(V3(1.0, 0.14, 0.1), CF(0, -0.36, 0.7), rgb(20, 20, 22), PLASTIC)
	p.finish()
end

builders.FireHelmet = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(196, 40, 36)
	local gold = ctx.look.hatTrim or GOLD
	p.ball(V3(1.46, 0.95, 1.5), CF(0, -0.08, 0), c, PLASTIC)
	p.add(V3(0.14, 0.1, 1.4), CF(0, 0.4, 0), darker(c, 0.8), PLASTIC) -- comb
	p.add(V3(1.7, 0.06, 0.6), CF(0, -0.34, 0.85) * CFrame.Angles(math.rad(-12), 0, 0), c, PLASTIC) -- long rear brim
	p.add(V3(1.2, 0.06, 0.3), CF(0, -0.36, -0.78), c, PLASTIC)
	p.add(V3(0.5, 0.42, 0.05), CF(0, 0.04, -0.72), gold, METAL) -- front shield
	p.finish()
end

builders.HardHat = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(236, 196, 36)
	p.ball(V3(1.42, 0.9, 1.46), CF(0, -0.1, 0), c, PLASTIC)
	p.add(V3(1.2, 0.06, 0.5), CF(0, -0.34, -0.78), c, PLASTIC) -- front brim
	for _, x in { -0.3, 0, 0.3 } do
		p.add(V3(0.1, 0.08, 1.1), CF(x, 0.34 - math.abs(x) * 0.4, 0), darker(c, 0.85), PLASTIC)
	end
	p.finish()
end

builders.StrawHat = function(ctx)
	local p = hatPiece(ctx)
	if not p then
		return
	end
	local c = ctx.look.hat or rgb(214, 190, 120)
	p.cyl(2.3, 0.06, CF(0, -0.3, 0), c, Enum.Material.Fabric)
	p.cyl(1.2, 0.5, CF(0, -0.05, 0), c, Enum.Material.Fabric)
	p.cyl(1.24, 0.12, CF(0, -0.2, 0), ctx.look.hatTrim or rgb(90, 56, 30), FABRIC)
	p.finish()
end

-- Gear kinds that need what slot of the avatar's own things hidden
local HIDES: { [string]: { string } } = {
	Cap = { "Hat", "Hair" }, DressCap = { "Hat", "Hair" }, Campaign = { "Hat", "Hair" }, Helmet = { "Hat", "Hair" },
	FireHelmet = { "Hat", "Hair" }, HardHat = { "Hat", "Hair" }, StrawHat = { "Hat", "Hair" },
	Belt = { "Waist" }, UtilityBelt = { "Waist" }, Vest = { "Front", "Back" }, Carrier = { "Front", "Back" }, HiVis = { "Front", "Back" },
	AirPack = { "Back" }, Collar = { "Neck" },
}
local VESTS: { [string]: boolean } = { Vest = true, Carrier = true, HiVis = true }

local LIMBS = {
	torso = { "UpperTorso" },
	hips = { "LowerTorso" },
	armsUpper = { "LeftUpperArm", "RightUpperArm" },
	armsLower = { "LeftLowerArm", "RightLowerArm" },
	hands = { "LeftHand", "RightHand" },
	legs = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg" },
	feet = { "LeftFoot", "RightFoot" },
}

local function recolor(char: Model, names: { string }, color: Color3)
	for _, name in names do
		local part = char:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			if part:GetAttribute("OCBaseColor") == nil then
				part:SetAttribute("OCBaseColor", part.Color)
			end
			part.Color = color
		end
	end
end

-- Takes everything this module put on a character off again and gives the avatar's own clothes back
function Outfits.clear(char: Model)
	for _, child in char:GetChildren() do
		if (child:IsA("Accessory") and child:GetAttribute("OCGear")) or child:GetAttribute("OCClothes") then
			child:Destroy()
		end
	end
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			local color = d:GetAttribute("OCBaseColor")
			if typeof(color) == "Color3" then
				d.Color = color
				d:SetAttribute("OCBaseColor", nil)
			end
			local transparency = d:GetAttribute("OCBaseTransparency")
			if typeof(transparency) == "number" then
				d.Transparency = transparency
				d:SetAttribute("OCBaseTransparency", nil)
			end
		end
	end
	local shirt = char:GetAttribute("OCOrigShirt")
	if typeof(shirt) == "string" then
		if shirt ~= "" then
			local back = Instance.new("Shirt")
			back.ShirtTemplate = shirt
			back.Parent = char
		end
		char:SetAttribute("OCOrigShirt", nil)
	end
	local pants = char:GetAttribute("OCOrigPants")
	if typeof(pants) == "string" then
		if pants ~= "" then
			local back = Instance.new("Pants")
			back.PantsTemplate = pants
			back.Parent = char
		end
		char:SetAttribute("OCOrigPants", nil)
	end
	local graphic = char:GetAttribute("OCOrigGraphic")
	if typeof(graphic) == "string" then
		if graphic ~= "" then
			local back = Instance.new("ShirtGraphic")
			back.Graphic = graphic
			back.Parent = char
		end
		char:SetAttribute("OCOrigGraphic", nil)
	end
	char:SetAttribute("OCOutfit", nil)
end

-- Puts an outfit on an R15 character. Returns false if the body can't take it (R6, no torso yet).
function Outfits.apply(char: Model, outfit: Outfit): boolean
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local upper = char:FindFirstChild("UpperTorso")
	local head = char:FindFirstChild("Head")
	if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 or not upper or not upper:IsA("BasePart") or not head or not head:IsA("BasePart") then
		return false
	end
	Outfits.clear(char)
	local look = outfit.look
	local textured = outfit.shirtId ~= ""

	-- The avatar's own shirt, pants and graphic tee go to attributes (not lost), ours take over
	local function stash(class: string, attribute: string, property: string, ours: string?)
		for _, child in char:GetChildren() do
			if child.ClassName == class and not child:GetAttribute("OCClothes") then
				char:SetAttribute(attribute, (child :: any)[property])
				child:Destroy()
			end
		end
		if char:GetAttribute(attribute) == nil then
			char:SetAttribute(attribute, "")
		end
		if ours and ours ~= "" then
			local made = (Instance :: any).new(class)
			made[property] = ours
			made.Name = "OC" .. class
			made:SetAttribute("OCClothes", true)
			made.Parent = char
		end
	end
	stash("Shirt", "OCOrigShirt", "ShirtTemplate", outfit.shirtId)
	stash("Pants", "OCOrigPants", "PantsTemplate", outfit.pantsId)
	stash("ShirtGraphic", "OCOrigGraphic", "Graphic", nil)

	-- Fallback colours stand in for whichever texture is missing
	if outfit.shirtId == "" then
		recolor(char, LIMBS.torso, look.shirt)
		recolor(char, LIMBS.armsUpper, look.shirt)
		if look.sleeves == "long" then
			recolor(char, LIMBS.armsLower, look.shirt)
		end
	end
	if outfit.pantsId == "" then
		recolor(char, LIMBS.hips, look.pants)
		recolor(char, LIMBS.legs, look.pants)
	end
	recolor(char, LIMBS.feet, look.boots)
	if look.gloves then
		recolor(char, LIMBS.hands, look.gloves)
	end

	local ctx: Ctx = {
		char = char,
		k = (upper :: BasePart).Size / DEFAULT_TORSO,
		hk = (head :: BasePart).Size / DEFAULT_HEAD,
		look = look,
		emblem = outfit.emblem,
		textured = textured,
		lift = 0,
	}
	local hide: { [string]: boolean } = {}
	for _, kind in outfit.gear do
		if VESTS[kind] then
			ctx.lift = 0.24
		end
		local slots = HIDES[kind]
		if slots then
			for _, slot in slots do
				hide[slot] = true
			end
		end
	end
	-- The avatar's own hats, hair, belts and packs would poke through ours: hide them for now
	for _, child in char:GetChildren() do
		if child:IsA("Accessory") and not child:GetAttribute("OCGear") and hide[child.AccessoryType.Name] then
			for _, d in child:GetDescendants() do
				if d:IsA("BasePart") then
					d:SetAttribute("OCBaseTransparency", d.Transparency)
					d.Transparency = 1
				end
			end
		end
	end
	for _, kind in outfit.gear do
		local build = builders[kind]
		if build then
			build(ctx)
		end
	end
	char:SetAttribute("OCOutfit", outfit.id)
	return true
end

return Outfits
