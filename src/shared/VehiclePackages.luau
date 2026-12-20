--!strict
-- Vehicle packages, light options, and the visual builder for the code-built stand-in cars (system 7).
-- Shared on purpose: the server (VehicleService) builds the real car from this, and the dealer preview
-- (DealerController) builds the same car with finish() anchoring everything, so what you see is what spawns.
--
-- A package changes looks only: paint, accent, door text, emblem, roof bar or slicktop, and which light groups exist.
-- It never touches speed, mass or handling (those come from VehicleConfig and VehicleService alone).
-- Emblems: GPD is a city agency, so its shield has no star and no county name. Stars (in the decal text) are OCSO only.
--
-- The code-built body is a STAND-IN until the Blender meshes are uploaded (docs/VEHICLE_MODELS.md, docs/ART_RULES.md).
-- Kendrick rejected blocky cars, so this cheaply rounds the plan view with cylinders, slopes the hood and glass with
-- tilted slabs, puts the glass in one dark band between black pillars and sets the lamps into dark housings.
-- (No WedgeParts: their facing is easy to get backwards and there was no Studio to check, so slabs do the sloping.)

local Vehicles = require(script.Parent.Vehicles)
local VehicleLighting = require(script.Parent.VehicleLighting)

export type Look = {
	package: string,
	color: Color3,
	accent: Color3?,
	livery: string?,
	decalText: string?,
	decalColor: Color3?,
	emblem: string?, -- "shield" or nil
	roof: string, -- "bar" or "none" (slicktop)
}
-- Which light groups exist on the car. Off = those parts are never built.
export type Options = { bar: boolean, grille: boolean, side: boolean, dash: boolean }
export type Package = { id: string, name: string, price: number, blurb: string }
export type Shape = {
	L: number, W: number, bodyH: number, cabH: number, cabL: number, cabZ: number, wheelR: number, box: number?,
}
export type Finish = (Part, boolean) -> () -- called for every part; the bool is "this one collides"
-- Leaning side glass, measured on the model: half width x at height y, and how far it comes in per stud going up
export type SideGlass = { x: number, y: number, slope: number }
export type Dims = { width: number, belt: number, roof: number, zf: number, zr: number, dashZ: number, dashY: number, sideGlass: SideGlass? }

local Packages = {}

local K = Vehicles.SCALE
local LC = VehicleLighting.COLORS
local PLASTIC = Enum.Material.SmoothPlastic
local WHITE = Color3.fromRGB(235, 235, 235)
local BLACK = Color3.fromRGB(14, 14, 16)
local GLASS = Color3.fromRGB(16, 20, 26)

Packages.OPTIONS = {
	{ id = "grille", name = "Grille lights" },
	{ id = "side", name = "Side window lights" },
	{ id = "dash", name = "Dash lights" },
}

-- Shapes (moved here from VehicleService so the preview can use them). True size, then scaled by K.
local BASE_SHAPES: { [string]: Shape } = {
	sedan = { L = 13, W = 6.4, bodyH = 2.2, cabH = 1.8, cabL = 6.5, cabZ = 0.6, wheelR = 1.4 },
	suv = { L = 14, W = 6.8, bodyH = 3, cabH = 2.4, cabL = 9, cabZ = 1.5, wheelR = 1.6 },
	pickup = { L = 15, W = 6.8, bodyH = 2.8, cabH = 2.4, cabL = 5, cabZ = -1.5, wheelR = 1.6 },
	sports = { L = 12.5, W = 6.4, bodyH = 1.7, cabH = 1.4, cabL = 5, cabZ = 0.8, wheelR = 1.3 },
	box = { L = 20, W = 7.4, bodyH = 3, cabH = 2.6, cabL = 4.5, cabZ = -6.5, wheelR = 1.7, box = 5.6 },
	engine = { L = 24, W = 7.6, bodyH = 4, cabH = 3, cabL = 6, cabZ = -8, wheelR = 1.8, box = 5 },
	bus = { L = 30, W = 8, bodyH = 3, cabH = 5, cabL = 29, cabZ = 0, wheelR = 1.8 },
}
local SHAPES: { [string]: Shape } = {}
for id, b in BASE_SHAPES do
	SHAPES[id] = {
		L = b.L * K, W = b.W * K, bodyH = b.bodyH * K, cabH = b.cabH * K, cabL = b.cabL * K, cabZ = b.cabZ * K,
		wheelR = b.wheelR * K, box = if b.box then b.box * K else nil,
	}
end
Packages.SHAPES = SHAPES

-- Packages -----------------------------------------------------------------------------

-- marked = needs lettering to change. letters = changes what the lettering says or its color, so it can't work on printed markings
type Def = { id: string, name: string, price: number, blurb: string, marked: boolean?, letters: boolean?, apply: (Vehicles.VehicleConfig, Look) -> () }

local function brightness(c: Color3): number
	return c.R * 0.299 + c.G * 0.587 + c.B * 0.114
end

-- Dark paint goes lighter, light paint goes darker: the Ghost "tone on tone" marking color
local function toneOn(c: Color3, amount: number): Color3
	return if brightness(c) > 0.5 then c:Lerp(Color3.new(0, 0, 0), amount) else c:Lerp(Color3.new(1, 1, 1), amount)
end

local function word(config: Vehicles.VehicleConfig, text: string): string
	local d = config.decal
	if d and string.find(d.text, "★", 1, true) then
		return "★ " .. text -- the sheriff's star stays on sheriff cars only
	end
	return text
end

local function nothing() end

local policeDefs: { Def } = {
	{ id = "regular", name = "Regular", price = 0, blurb = "Standard agency markings.", apply = nothing },
	{ id = "unmarked", name = "Unmarked", price = 0, blurb = "Plain paint, no markings, no roof bar. Grille, window and dash lights only.", marked = true,
		apply = function(_, look)
			look.livery, look.accent, look.decalText, look.emblem, look.roof = "slick", nil, nil, nil, "none"
		end },
	{ id = "ghost", name = "Ghost", price = 0, blurb = "Dark tone-on-tone markings that only show up close.", letters = true,
		apply = function(config, look)
			look.accent = toneOn(config.color, 0.16)
			look.decalColor = toneOn(config.color, 0.22)
		end },
	{ id = "supervisor", name = "Supervisor", price = 0, blurb = "Regular look with supervisor lettering.", marked = true, letters = true,
		apply = function(config, look)
			look.decalText = word(config, "SUPERVISOR")
		end },
	{ id = "k9", name = "K-9", price = 0, blurb = "K-9 unit lettering.", marked = true, letters = true,
		apply = function(config, look)
			look.decalText = word(config, "K-9 UNIT")
		end },
	{ id = "traffic", name = "Traffic", price = 0, blurb = "Traffic enforcement lettering.", marked = true, letters = true,
		apply = function(config, look)
			look.decalText = word(config, "TRAFFIC")
		end },
	{ id = "slicktop", name = "Slicktop", price = 0, blurb = "Full markings, no roof bar.",
		apply = function(_, look)
			look.roof = "none"
		end },
}

local serviceDefs: { Def } = {
	{ id = "regular", name = "Regular", price = 0, blurb = "Standard livery.", apply = nothing },
	{ id = "command", name = "Command", price = 0, blurb = "Chief and supervisor car lettering.", marked = true,
		apply = function(config, look)
			look.decalText = if string.find(config.id, "OCFD", 1, true) then "CHIEF" else "SUPERVISOR"
		end },
	{ id = "reserve", name = "Reserve", price = 0, blurb = "Duller reserve paint with reserve lettering.", marked = true,
		apply = function(config, look)
			look.color = config.color:Lerp(Color3.new(0, 0, 0), 0.22)
			look.decalText = "RESERVE"
		end },
}

local civilianDefs: { Def } = {
	{ id = "base", name = "Base", price = 0, blurb = "Factory trim.", apply = nothing },
	{ id = "sport", name = "Sport", price = 1000, blurb = "Dark side stripes.",
		apply = function(config, look)
			look.accent = config.color:Lerp(Color3.new(0, 0, 0), 0.6)
		end },
	{ id = "blackout", name = "Blackout", price = 2500, blurb = "Near-black paint, dark stripes.",
		apply = function(config, look)
			look.color = config.color:Lerp(Color3.new(0, 0, 0), 0.82)
			look.accent = Color3.fromRGB(34, 34, 38)
		end },
	{ id = "pearl", name = "Pearl", price = 4000, blurb = "Pearl paint with a silver stripe.",
		apply = function(config, look)
			look.color = config.color:Lerp(WHITE, 0.6)
			look.accent = Color3.fromRGB(170, 172, 178)
		end },
}

local plainDefs: { Def } = { { id = "regular", name = "Standard", price = 0, blurb = "Job vehicle.", apply = nothing } }

local function defsFor(config: Vehicles.VehicleConfig): { Def }
	local source: { Def }
	if config.lightbar then
		source = if config.altLight then serviceDefs else policeDefs
	elseif Vehicles.customizable(config) then
		source = civilianDefs
	else
		return plainDefs
	end
	local out: { Def } = {}
	for _, d in source do
		-- Lettering packages need lettering to change (SBI cars have none)
		-- Printed cars keep Regular, Unmarked and Slicktop until the other looks get their own sheets
		if (not d.marked or config.decal ~= nil) and not (d.letters and config.printed) then
			table.insert(out, d)
		end
	end
	return out
end

-- What each agency calls its liveries in the menus. Ids stay the same (saves use them).
local LIVERY_NAMES: { [string]: { [string]: string } } = {
	GPD = { regular = "City Navy", unmarked = "Plain White", ghost = "White Ghost", supervisor = "Watch Supervisor", k9 = "K-9 Unit", traffic = "Traffic Unit", slicktop = "City Slicktop" },
	OCSO = { regular = "County Black and White", unmarked = "Plain White", ghost = "White Ghost", supervisor = "Shift Sergeant", k9 = "K-9 Deputy", traffic = "Traffic Deputy", slicktop = "County Slicktop" },
	CSHP = { regular = "Trooper Black and Silver", unmarked = "Plain Black", ghost = "Black Ghost", supervisor = "Troop Supervisor", k9 = "K-9 Trooper", traffic = "Highway Traffic", slicktop = "Trooper Slicktop" },
	SBI = { regular = "Field Grey", ghost = "Grey Ghost", slicktop = "Grey Slicktop" },
	OCFD = { regular = "Engine Red", command = "Fire Chief", reserve = "Reserve Engine" },
	OCEMS = { regular = "Ocean Blue", command = "EMS Supervisor", reserve = "Reserve Ambulance" },
}

local function defById(config: Vehicles.VehicleConfig, id: string): Def?
	for _, d in defsFor(config) do
		if d.id == id then
			return d
		end
	end
	return nil
end

function Packages.defaultId(config: Vehicles.VehicleConfig): string
	return defsFor(config)[1].id
end

function Packages.key(vehicleId: string, packageId: string): string
	return vehicleId .. ":" .. packageId
end

function Packages.list(config: Vehicles.VehicleConfig): { Package }
	local out: { Package } = {}
	local names = if config.lightbar then LIVERY_NAMES[config.teams[1]] else nil
	for _, d in defsFor(config) do
		table.insert(out, { id = d.id, name = names and names[d.id] or d.name, price = d.price, blurb = d.blurb })
	end
	return out
end

function Packages.price(config: Vehicles.VehicleConfig, packageId: string): number?
	local d = defById(config, packageId)
	return if d then d.price else nil
end

function Packages.resolve(config: Vehicles.VehicleConfig, packageId: string?): Look
	local d = (if packageId then defById(config, packageId) else nil) or defsFor(config)[1]
	local text = if config.decal then config.decal.text else nil
	local team = config.teams[1]
	local look: Look = {
		package = d.id,
		color = config.color,
		accent = config.accent,
		livery = config.livery,
		decalText = text,
		decalColor = if config.decal then (config.decal.color or config.accent) else nil,
		emblem = if team == "GPD" and config.decal then "shield" else nil,
		roof = if config.lightbar then "bar" else "none",
	}
	d.apply(config, look)
	return look
end

-- Valid package id and light options from a saved or requested setup. Anything unknown, or a paid package
-- the player doesn't own, falls back to the default. owns(packageId) is only asked for priced packages.
function Packages.sanitize(config: Vehicles.VehicleConfig, setup: unknown, owns: (string) -> boolean): (string, Options)
	local id = Packages.defaultId(config)
	local lights: unknown = nil
	if typeof(setup) == "table" then
		local t = setup :: { [string]: unknown }
		local want = t.package
		if typeof(want) == "string" then
			local d = defById(config, want)
			if d and (d.price == 0 or owns(d.id)) then
				id = d.id
			end
		end
		lights = t.lights
	end
	local opts: Options = { bar = true, grille = true, side = true, dash = true }
	if typeof(lights) == "table" then
		local l = lights :: { [string]: unknown }
		for _, o in Packages.OPTIONS do
			if l[o.id] == false then
				(opts :: any)[o.id] = false
			end
		end
	end
	if not config.lightbar then
		opts = { bar = false, grille = false, side = false, dash = false }
	else
		opts.bar = Packages.resolve(config, id).roof == "bar"
	end
	return id, opts
end

-- The config with this look painted on (same speed, same everything else)
function Packages.effective(config: Vehicles.VehicleConfig, look: Look): Vehicles.VehicleConfig
	local eff = table.clone(config)
	eff.color = look.color
	eff.accent = look.accent
	eff.livery = look.livery
	eff.decal = if look.decalText then { text = look.decalText, color = look.decalColor } else nil
	return eff
end

-- The Ocean County crest (Kendrick picked it, 2026-12-15; drawing in docs/previews/crest_a.svg): a sun over
-- waves in a blue ring that reads OCEAN COUNTY over the top and CAROLINA STATE upright along the bottom.
-- Goes on county vehicles and buildings, never GPD (a city agency). Sizes are fractions of the diameter.
-- SurfaceGuis don't clip to round corners, so the sea is thin columns cut to the circle and the ring
-- text is one rotated label per letter.
function Packages.countySeal(parent: Instance, blue: Color3, pixels: number): Frame
	local white = Color3.new(1, 1, 1)
	local seal = Instance.new("Frame")
	seal.Name = "CountySeal"
	seal.BackgroundTransparency = 1
	seal.Size = UDim2.fromOffset(pixels, pixels)
	seal.Parent = parent
	local function shape(x: number, y: number, w: number, h: number, color: Color3, round: boolean, z: number): Frame
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromScale(w, h)
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		f.ZIndex = z
		f.Parent = seal
		if round then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = f
		end
		return f
	end
	local function ring(size: number, thick: number, color: Color3, z: number)
		local f = shape(0.5, 0.5, size, size, color, true, z)
		f.BackgroundTransparency = 1
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = math.max(thick * pixels, 1)
		stroke.Color = color
		stroke.Parent = f
	end
	shape(0.5, 0.5, 1, 1, blue, true, 1)
	ring(0.958, 0.0104, white, 2)
	shape(0.5, 0.5, 0.646, 0.646, white, true, 2)
	shape(0.5, 0.5, 0.583, 0.583, Color3.fromRGB(196, 226, 240), true, 3)
	shape(0.5, 0.458, 0.25, 0.25, Color3.fromRGB(244, 190, 66), true, 4)
	local radius, columns = 0.2917, 40
	local width = 2 * radius / columns
	for row, color in { blue:Lerp(white, 0.45), blue } do
		local waterline = if row == 1 then 0.021 else 0.115
		for i = 0, columns - 1 do
			local x = -radius + (i + 0.5) * width
			local bottom = math.sqrt(math.max(radius * radius - x * x, 0))
			local top = waterline - 0.021 * math.sin((x + 0.2917) * 33.5 + (row - 1) * 0.6)
			if bottom > top then
				shape(0.5 + x, 0.5 + (top + bottom) / 2, width + 0.003, bottom - top, color, false, 4 + row)
			end
		end
	end
	ring(0.583, 0.016, blue, 8)

	-- Ring text. Top reads clockwise with the letters' feet inward; bottom reads left to right, upright.
	local function arc(text: string, r: number, size: number, bottom: boolean)
		local gap = size * 0.3 -- letter spacing
		local widths: { number } = {}
		local total = 0
		for i = 1, #text do
			local w = (if string.sub(text, i, i) == " " then size * 0.45 else size * 0.78) + gap
			widths[i] = w
			total += w
		end
		local angle = math.rad(if bottom then 90 else -90) + (if bottom then 1 else -1) * total / r / 2
		for i = 1, #text do
			local step = widths[i] / r
			local mid = angle + (if bottom then -1 else 1) * step / 2
			local char = string.sub(text, i, i)
			if char ~= " " then
				local label = Instance.new("TextLabel")
				label.AnchorPoint = Vector2.new(0.5, 0.5)
				label.Position = UDim2.fromScale(0.5 + r * math.cos(mid), 0.5 + r * math.sin(mid))
				label.Size = UDim2.fromScale(size * 1.3, size * 1.3)
				label.Rotation = math.deg(mid) + (if bottom then -90 else 90)
				label.BackgroundTransparency = 1
				label.Text = char
				label.TextScaled = true
				label.Font = Enum.Font.GothamBold
				label.TextColor3 = white
				label.ZIndex = 9
				label.Parent = seal
			end
			angle += (if bottom then -1 else 1) * step
		end
	end
	arc("OCEAN COUNTY", 0.41, 0.075, false)
	arc("CAROLINA STATE", 0.405, 0.064, true)
	return seal
end

-- County branding panel: the seal with lines of text beside it
function Packages.fillCountyMark(gui: SurfaceGui, lines: { string }, color: Color3, share: number, pixels: number)
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Size = UDim2.fromScale(1, 1)
	row.Parent = gui
	Packages.countySeal(row, color, pixels)
	local left = share + 0.02
	local y = 0
	for i, text in lines do
		local h = if #lines == 1 then 0.8 elseif i == 1 then 0.58 else 0.34
		local label = Instance.new("TextLabel")
		label.Name = "DecalText" .. i
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextScaled = true
		label.Font = if i == 1 then Enum.Font.GothamBlack else Enum.Font.GothamBold
		label.TextColor3 = color
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Position = UDim2.fromScale(left, if #lines == 1 then 0.1 else y)
		label.Size = UDim2.fromScale(1 - left, h)
		label.Parent = row
		y += h + 0.06
	end
end

-- Sheriff star: a gold five-point star with the county crest in its middle. pixels is the star's size.
function Packages.starCrest(parent: Instance, gold: Color3, blue: Color3, pixels: number, at: UDim2?): Frame
	local holder = Instance.new("Frame")
	holder.Name = "StarCrest"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromOffset(pixels, pixels)
	holder.Position = at or UDim2.new()
	holder.Parent = parent
	-- Measured in Studio: the GothamBlack star fills 68% x 64% of its label, its box sits 1.8% right and 3.1% low,
	-- and the middle of the star (centre of its inner pentagon) is 6.4% below the label centre.
	-- The label is 1.42x the holder so the star fills it; scaled text stops at 100 px, so keep pixels under 70.
	local label = pixels * 1.42
	local star = Instance.new("TextLabel")
	star.BackgroundTransparency = 1
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromOffset(pixels / 2 - label * 0.018, pixels / 2 - label * 0.031)
	star.Size = UDim2.fromOffset(label, label)
	star.Text = "★"
	star.Font = Enum.Font.GothamBlack
	star.TextScaled = true
	star.TextColor3 = gold
	star.Parent = holder
	local edge = Instance.new("UIStroke")
	edge.Color = Color3.fromRGB(120, 92, 22)
	edge.Thickness = math.max(pixels * 0.015, 1)
	edge.Parent = star
	local size = label * 0.28
	local seal = Packages.countySeal(holder, blue, size)
	seal.Position = UDim2.fromOffset((pixels - size) / 2, pixels / 2 + label * 0.033 - size / 2)
	seal.ZIndex = 2
	for _, d in seal:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex += 2
		end
	end
	return holder
end

-- Sheriff door lettering like a real slab-door car: county name over a big SHERIFF in navy with a gold edge,
-- and the star crest at the end. w and h are the panel size in pixels.
function Packages.fillSheriff(gui: SurfaceGui, w: number, h: number, navy: Color3, gold: Color3, blue: Color3, starLeft: boolean)
	local textX = if starLeft then h * 1.05 / w else 0
	local function label(text: string, y: number, height: number, stroke: number)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Text = text
		l.TextScaled = true
		l.Font = Enum.Font.GothamBlack
		l.TextColor3 = navy
		l.Position = UDim2.fromScale(textX, y)
		l.Size = UDim2.fromScale(1 - h * 1.05 / w, height)
		l.Parent = gui
		local s = Instance.new("UIStroke")
		s.Color = gold
		s.Thickness = math.max(h * stroke, 1)
		s.Parent = l
	end
	label("OCEAN COUNTY", 0.04, 0.3, 0.012)
	label("SHERIFF", 0.36, 0.6, 0.02)
	Packages.starCrest(gui, gold, blue, h, if starLeft then UDim2.new() else UDim2.fromOffset(w - h, 0))
end

-- Big box-side title: agency name in the livery color over a large white word with a heartbeat line
-- through it on both sides (OCEAN COUNTY / -/\- EMS -/\-). w and h are the panel size in pixels.
function Packages.fillTitle(gui: SurfaceGui, top: string, word: string, color: Color3, w: number, h: number)
	local function label(text: string, y: number, height: number, font: Enum.Font, textColor: Color3, x: number?, width: number?)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Text = text
		l.TextScaled = true
		l.Font = font
		l.TextColor3 = textColor
		l.Position = UDim2.fromScale(x or 0, y)
		l.Size = UDim2.fromScale(width or 1, height)
		l.Parent = gui
		return l
	end
	label(top, 0, 0.3, Enum.Font.GothamBlack, color)
	local big = label(word, 0.34, 0.66, Enum.Font.GothamBlack, Color3.new(1, 1, 1), 0.3, 0.4)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(120, 126, 136)
	stroke.Thickness = math.max(h * 0.012, 1)
	stroke.Parent = big
	-- Heartbeat: flat, a sharp spike up and down, flat again. Points are fractions of one side's box.
	local beat = { { 0, 0.5 }, { 0.42, 0.5 }, { 0.5, 0.25 }, { 0.6, 0.85 }, { 0.7, 0.05 }, { 0.8, 0.7 }, { 0.86, 0.5 }, { 1, 0.5 } }
	local thick = math.max(h * 0.035, 2)
	for side = 0, 1 do
		local x0, x1 = if side == 0 then 0.02 else 0.71, if side == 0 then 0.29 else 0.98
		local y0, y1 = 0.38, 0.95
		for i = 1, #beat - 1 do
			local a, b = beat[i], beat[i + 1]
			if side == 1 then
				a, b = { 1 - beat[#beat - i + 1][1], beat[#beat - i + 1][2] }, { 1 - beat[#beat - i][1], beat[#beat - i][2] }
			end
			local ax, ay = (x0 + (x1 - x0) * a[1]) * w, (y0 + (y1 - y0) * a[2]) * h
			local bx, by = (x0 + (x1 - x0) * b[1]) * w, (y0 + (y1 - y0) * b[2]) * h
			local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
			local seg = Instance.new("Frame")
			seg.AnchorPoint = Vector2.new(0.5, 0.5)
			seg.Position = UDim2.fromOffset((ax + bx) / 2, (ay + by) / 2)
			seg.Size = UDim2.fromOffset(len + thick * 0.8, thick)
			seg.Rotation = math.deg(math.atan2(by - ay, bx - ax))
			seg.BackgroundColor3 = color
			seg.BorderSizePixel = 0
			seg.Parent = gui
		end
	end
end

-- Door text with an optional shield. Used by the code-built cars and by VehicleDressing's mesh decals.
function Packages.fillDecal(gui: SurfaceGui, text: string, color: Color3, emblem: string?, accent: Color3?)
	local label = Instance.new("TextLabel")
	label.Name = "DecalText"
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color
	label.Parent = gui
	if emblem == "shield" then
		label.Position = UDim2.fromScale(0.2, 0)
		label.Size = UDim2.fromScale(0.8, 1)
		local outer = Instance.new("Frame")
		outer.Name = "Shield"
		outer.AnchorPoint = Vector2.new(0, 0.5)
		outer.Position = UDim2.fromScale(0.02, 0.5)
		outer.Size = UDim2.fromScale(0.15, 0.9)
		outer.BackgroundColor3 = color
		outer.BorderSizePixel = 0
		outer.Parent = gui
		local aspect = Instance.new("UIAspectRatioConstraint")
		aspect.AspectRatio = 0.85
		aspect.Parent = outer
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0.4, 0)
		round.Parent = outer
		local inner = Instance.new("Frame")
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.5)
		inner.Size = UDim2.fromScale(0.62, 0.62)
		inner.BackgroundColor3 = accent or Color3.fromRGB(25, 35, 70)
		inner.BorderSizePixel = 0
		inner.Parent = outer
		local round2 = Instance.new("UICorner")
		round2.CornerRadius = UDim.new(0.4, 0)
		round2.Parent = inner
	else
		label.Size = UDim2.fromScale(1, 1)
	end
end

-- Builder --------------------------------------------------------------------------------

local function panel(a: Vector3, b: Vector3, vx: Vector3, width: number, thick: number): (Vector3, CFrame)
	-- A flat slab from a to b whose width runs along vx (vx must be perpendicular to b - a)
	local d = b - a
	local dir = d.Unit
	local vy = dir:Cross(vx)
	return Vector3.new(width, thick, d.Magnitude), CFrame.fromMatrix((a + b) / 2, vx, vy, dir)
end

-- Side and dash light parts: the two light options that have no mesh. Each is only created if its option is on.
-- Used by the code-built body and by VehicleDressing for mesh cars (with dims taken from the model).
function Packages.addInteriorLights(model: Model, finish: Finish, at: CFrame, d: Dims, config: Vehicles.VehicleConfig, opts: Options)
	local blue = config.altLight or LC.blueOn
	local function zone(name: string, size: Vector3, pos: Vector3, red: boolean, lean: number?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = at * CFrame.new(pos) * CFrame.Angles(0, 0, lean or 0)
		local color = if red then LC.redOn else blue
		p.Color = color
		p.Material = PLASTIC
		p.Transparency = VehicleLighting.ZONE_OFF_TRANSPARENCY
		p:SetAttribute("OnColor", color)
		p.Parent = model
		finish(p, false)
	end
	if opts.side then
		local x = d.width / 2 - 0.55 * K
		local y = d.belt + math.min(0.9 * K, (d.roof - d.belt) * 0.6)
		local thick, lean = 0.14 * K, 0
		local glass = d.sideGlass
		if glass then -- thin lamps lying on the glass
			x = glass.x - (y - glass.y) * glass.slope
			thick = 0.06 * K
			lean = math.atan(glass.slope)
		end
		local zA = d.zf + (d.zr - d.zf) * 0.3
		local zB = d.zf + (d.zr - d.zf) * 0.7
		-- Diagonal pairs, so each side shows both colors
		zone("LightRed_Side", Vector3.new(thick, 0.28 * K, 0.8 * K), Vector3.new(-x, y, zA), true, -lean)
		zone("LightBlue_Side", Vector3.new(thick, 0.28 * K, 0.8 * K), Vector3.new(-x, y, zB), false, -lean)
		zone("LightBlue_Side", Vector3.new(thick, 0.28 * K, 0.8 * K), Vector3.new(x, y, zA), false, lean)
		zone("LightRed_Side", Vector3.new(thick, 0.28 * K, 0.8 * K), Vector3.new(x, y, zB), true, lean)
	end
	if opts.dash then
		zone("LightRed_Dash", Vector3.new(d.width * 0.2, 0.1 * K, 0.3 * K), Vector3.new(-d.width * 0.13, d.dashY, d.dashZ), true)
		zone("LightBlue_Dash", Vector3.new(d.width * 0.2, 0.1 * K, 0.3 * K), Vector3.new(d.width * 0.13, d.dashY, d.dashZ), false)
	end
end

-- Tire detail for a physics wheel (server) : rim and hub cylinders welded on, they spin with it
function Packages.addRim(model: Model, wheel: Part, wheelR: number, wheelW: number, rimColor: Color3?)
	local function disc(name: string, dia: number, width: number, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(width, dia, dia) -- cylinder axis is X, same as the wheel
		p.CFrame = wheel.CFrame
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Parent = model
		local w = Instance.new("WeldConstraint")
		w.Part0 = wheel
		w.Part1 = p
		w.Parent = p
	end
	disc("RimVisual", wheelR * 1.2, wheelW + 0.08 * K, rimColor or Color3.fromRGB(170, 172, 178), Enum.Material.Metal)
	disc("HubVisual", wheelR * 0.5, wheelW + 0.14 * K, Color3.fromRGB(60, 62, 66), Enum.Material.Metal)
end

-- Builds the whole visible car body into `model`, in chassis space (chassis center = at.Position, front = -Z).
-- finish(part, collides) is where the caller welds (server) or anchors (preview). Wheels are only built here
-- when withWheels is true (the preview); the server builds real physics wheels and calls addRim on them.
-- config must already carry the package look (use Packages.effective).
-- Stand-in stance: where the bottom of the body sits above the chassis center, and how far in the wheels tuck
Packages.BASE = -0.45 * K
function Packages.wheelX(s: Shape): number
	return s.W / 2 - 0.5 * K
end

function Packages.buildBody(model: Model, finish: Finish, at: CFrame, config: Vehicles.VehicleConfig, s: Shape, look: Look, opts: Options, withWheels: boolean)
	local function piece(name: string, size: Vector3, where: Vector3 | CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = at * (if typeof(where) == "Vector3" then CFrame.new(where) else where)
		p.Color = color
		p.Material = material or PLASTIC
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		finish(p, collide == true)
		return p
	end
	local function cylinderUp(name: string, dia: number, height: number, pos: Vector3, color: Color3): Part
		local p = piece(name, Vector3.new(height, dia, dia), CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2), color)
		p.Shape = Enum.PartType.Cylinder
		return p
	end
	local function zone(name: string, size: Vector3, pos: Vector3, red: boolean)
		local color = if red then LC.redOn else (config.altLight or LC.blueOn)
		local p = piece(name, size, pos, color)
		p.Transparency = VehicleLighting.ZONE_OFF_TRANSPARENCY
		p:SetAttribute("OnColor", color)
	end

	local paint = look.color
	local base = Packages.BASE
	local belt = base + s.bodyH
	local lowH = s.bodyH * 0.62
	local roofY = belt + s.cabH
	local R = math.min(s.W * 0.14, 1.1 * K) -- corner radius of the plan view
	local half = s.L / 2

	-- Collision proxies: exactly the old Body and Cabin boxes, invisible, so ramming and clearance are unchanged
	local body = piece("Body", Vector3.new(s.W, s.bodyH, s.L), Vector3.new(0, base + s.bodyH / 2, 0), paint, nil, true)
	body.Transparency = 1
	local cabinBox = piece("Cabin", Vector3.new(s.W - 0.6 * K, s.cabH, s.cabL), Vector3.new(0, belt + s.cabH / 2, s.cabZ), GLASS, nil, true)
	cabinBox.Transparency = 1

	-- Lower body with rounded corners: a center block, two end blocks and four upright cylinders
	local lowY = base + lowH / 2
	piece("Paint", Vector3.new(s.W, lowH, s.L - 2 * R), Vector3.new(0, lowY, 0), paint)
	for _, zSign in { -1, 1 } do
		piece("Paint", Vector3.new(s.W - 2 * R, lowH, R), Vector3.new(0, lowY, zSign * (half - R / 2)), paint)
		for _, xSign in { -1, 1 } do
			cylinderUp("Paint", 2 * R, lowH, Vector3.new(xSign * (s.W / 2 - R), lowY, zSign * (half - R)), paint)
		end
	end

	-- Shoulder (beltline) and the sloped hood and trunk
	local nose, tail = 1.6 * K, 1.4 * K
	local shoulderTop = if look.livery == "twotone" and look.accent then look.accent else paint
	local shoulderH = belt - (base + lowH)
	piece(if shoulderTop == paint then "Paint" else "Accent", Vector3.new(s.W - 0.3 * K, shoulderH, s.L - nose - tail), Vector3.new(0, base + lowH + shoulderH / 2, (nose - tail) / 2), shoulderTop)
	for _, front in { true, false } do
		local run = if front then nose else tail
		local zEdge = if front then -half + 0.15 * K else half - 0.15 * K
		local zIn = if front then -half + run else half - run
		local size, cf = panel(Vector3.new(0, base + lowH + 0.05 * K, zEdge), Vector3.new(0, belt, zIn), Vector3.xAxis, s.W - 0.5 * K, 0.22 * K)
		piece("Paint", size, cf, paint)
	end

	-- Greenhouse: one dark glass band, black pillars, a narrower roof
	local zf = s.cabZ - s.cabL / 2
	local zr = s.cabZ + s.cabL / 2
	local runF = math.min(s.cabH * 0.75, s.cabL * 0.35)
	local runR = math.min(s.cabH * 0.8, s.cabL * 0.3)
	local roofW = s.W * 0.74
	local gx = s.W / 2 - 0.25 * K -- glass base x, leaning in toward the roof
	local ws, wc = panel(Vector3.new(0, belt, zf), Vector3.new(0, roofY, zf + runF), Vector3.xAxis, roofW + 0.9 * K, 0.1 * K)
	piece("Glass", ws, wc, GLASS, Enum.Material.Glass).Transparency = 0.3
	local rs, rc = panel(Vector3.new(0, roofY, zr - runR), Vector3.new(0, belt, zr), Vector3.xAxis, roofW + 0.9 * K, 0.1 * K)
	piece("Glass", rs, rc, GLASS, Enum.Material.Glass).Transparency = 0.3
	piece("Paint", Vector3.new(roofW, 0.14 * K, math.max(zr - runR - (zf + runF), 0.5 * K)), Vector3.new(0, roofY + 0.05 * K, (zf + runF + zr - runR) / 2), paint)
	local sideZ0, sideZ1 = zf + runF * 0.5, zr - runR * 0.5
	for _, side in { -1, 1 } do
		local ss, sc = panel(Vector3.new(side * gx, belt, 0), Vector3.new(side * roofW / 2, roofY, 0), Vector3.zAxis, sideZ1 - sideZ0, 0.08 * K)
		piece("Glass", ss, CFrame.new(0, 0, (sideZ0 + sideZ1) / 2) * sc, GLASS, Enum.Material.Glass).Transparency = 0.3
		local function pillar(z0: number, z1: number)
			local a = Vector3.new(side * gx, belt, z0)
			local b = Vector3.new(side * roofW / 2, roofY, z1)
			piece("Pillar", Vector3.new(0.22 * K, 0.22 * K, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), BLACK)
		end
		pillar(zf + 0.05 * K, zf + runF)
		pillar((sideZ0 + sideZ1) / 2, (sideZ0 + sideZ1) / 2)
		pillar(zr - 0.05 * K, zr - runR)
		-- Mirrors on a short sail
		piece("Mirror", Vector3.new(0.12 * K, 0.35 * K, 0.12 * K), Vector3.new(side * (s.W / 2 + 0.05 * K), belt + 0.25 * K, zf + runF * 0.3), BLACK)
		piece("Mirror", Vector3.new(0.35 * K, 0.4 * K, 0.5 * K), Vector3.new(side * (s.W / 2 + 0.28 * K), belt + 0.45 * K, zf + runF * 0.3), BLACK)
	end

	-- Interior you can see through the glass: floor, dash, wheel, seats
	local seatX = s.W * 0.22
	piece("Interior", Vector3.new(s.W - 1 * K, 0.08 * K, s.cabL - 0.4 * K), Vector3.new(0, belt + 0.04 * K, s.cabZ), Color3.fromRGB(34, 34, 38))
	local dashZ = zf + runF * 0.55
	piece("Interior", Vector3.new(s.W - 1.2 * K, 0.45 * K, 0.9 * K), Vector3.new(0, belt + 0.3 * K, dashZ), Color3.fromRGB(28, 28, 32))
	local sw = piece("Interior", Vector3.new(0.12 * K, 0.9 * K, 0.9 * K), CFrame.new(-seatX, belt + 0.75 * K, dashZ + 0.95 * K) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0.45, 0, 0), Color3.fromRGB(20, 20, 22))
	sw.Shape = Enum.PartType.Cylinder
	local seatZ = s.cabZ - s.cabL * 0.05
	local seatColor = Color3.fromRGB(58, 58, 64)
	for _, x in { -seatX, seatX } do
		piece("Interior", Vector3.new(1.6 * K, 0.4 * K, 1.6 * K), Vector3.new(x, belt + 0.25 * K, seatZ), seatColor)
		piece("Interior", Vector3.new(1.6 * K, 1.3 * K, 0.3 * K), Vector3.new(x, belt + 0.85 * K, seatZ + 0.8 * K), seatColor)
	end
	if not s.box and s.cabL > 6 * K then
		local rz = seatZ + s.cabL * 0.32
		piece("Interior", Vector3.new(s.W * 0.62, 0.4 * K, 1.5 * K), Vector3.new(0, belt + 0.25 * K, rz), seatColor)
		piece("Interior", Vector3.new(s.W * 0.62, 1.2 * K, 0.3 * K), Vector3.new(0, belt + 0.8 * K, rz + 0.75 * K), seatColor)
	end

	-- Cargo box, plow, accent stripe and door text
	if s.box then
		local boxStart = s.cabZ + s.cabL / 2 + 0.5 * K
		local boxLength = half - boxStart
		piece("Box", Vector3.new(s.W + 0.2 * K, s.box, boxLength), Vector3.new(0, belt + s.box / 2, boxStart + boxLength / 2), paint)
	end
	if config.id == "PlowTruck" then
		piece("PlowBlade", Vector3.new(s.W + 2 * K, 2.4 * K, 0.6 * K), Vector3.new(0, base + 1.2 * K, -half - 0.7 * K), Color3.fromRGB(200, 200, 205), Enum.Material.Metal, true)
	end
	local stripeH = s.bodyH * (if look.livery == "bw" then 0.5 else 0.22)
	if look.accent and look.livery ~= "slick" and look.livery ~= "twotone" then
		for _, side in { -1, 1 } do
			piece("Stripe", Vector3.new(0.06 * K, stripeH, s.L * 0.5), Vector3.new(side * (s.W / 2 + 0.03 * K), base + lowH * 0.5, s.cabZ * 0.4), look.accent)
		end
	end
	if look.decalText then
		local color = look.decalColor or look.accent or Color3.new(1, 1, 1)
		for _, side in { -1, 1 } do
			local panelPart = piece("DecalPanel", Vector3.new(0.05 * K, s.bodyH * 0.45, s.L * 0.3), Vector3.new(side * (s.W / 2 + 0.07 * K), base + lowH * 0.55, s.cabZ * 0.4), paint)
			panelPart.Transparency = 1
			local gui = Instance.new("SurfaceGui")
			gui.Name = "DecalGui"
			gui.Face = if side < 0 then Enum.NormalId.Left else Enum.NormalId.Right
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.Parent = panelPart
			Packages.fillDecal(gui, look.decalText, color, look.emblem, look.accent)
		end
	end

	-- Lamps, set into dark housings. Names and the L / R sides are what VehicleLights reads.
	local lampY = base + s.bodyH * 0.6
	local lampX = s.W / 2 - K
	piece("Grille", Vector3.new(s.W * 0.4, 0.5 * K, 0.2 * K), Vector3.new(0, base + lowH * 0.55, -half + 0.02 * K), BLACK)
	for _, bz in { -1, 1 } do
		piece("Bumper", Vector3.new(s.W - 2 * R, 0.4 * K, 0.35 * K), Vector3.new(0, base + 0.3 * K, bz * (half + 0.02 * K)), BLACK)
	end
	for _, side in { -1, 1 } do
		local left = side < 0
		piece("LampHousing", Vector3.new(1.7, 0.8, 0.2) * K, Vector3.new(side * lampX, lampY, -half + 0.0 * K), BLACK)
		piece("HeadLight", Vector3.new(1.3, 0.3, 0.1) * K, Vector3.new(side * lampX, lampY + 0.12 * K, -half - 0.08 * K), LC.headOff)
		piece(if left then "SignalFL" else "SignalFR", Vector3.new(0.9, 0.2, 0.1) * K, Vector3.new(side * lampX, lampY - 0.18 * K, -half - 0.08 * K), LC.signalOff)
		piece("LampHousing", Vector3.new(1.7, 0.7, 0.2) * K, Vector3.new(side * lampX, lampY, half), BLACK)
		piece(if left then "BrakeL" else "BrakeR", Vector3.new(1.5, 0.35, 0.1) * K, Vector3.new(side * lampX, lampY, half + 0.08 * K), LC.brakeOff)
	end
	piece("ReverseLight", Vector3.new(1.2, 0.3, 0.1) * K, Vector3.new(0, base + s.bodyH * 0.35 + 0.75 * K, half + 0.08 * K), LC.reverseOff)

	-- Emergency lights: roof bar (unless slicktop), grille strips, rear deck, then side windows and dash
	if config.lightbar then
		if opts.bar then
			local bz = s.cabZ - s.cabL * 0.2
			local by = roofY + 0.12 * K
			piece("BarBase", Vector3.new(roofW * 0.84, 0.2 * K, 1.3 * K), Vector3.new(0, by + 0.1 * K, bz), BLACK)
			for _, mx in { -0.3, 0.3 } do
				piece("BarMount", Vector3.new(0.3 * K, 0.18 * K, 0.5 * K), Vector3.new(mx * roofW, by - 0.01 * K, bz), BLACK)
			end
			local bw = roofW * 0.2
			local lenses: { { x: number, red: boolean, zone: string } } = {
				{ x = -0.34, red = true, zone = "BarOuter" },
				{ x = -0.11, red = true, zone = "BarInner" },
				{ x = 0.11, red = false, zone = "BarInner" },
				{ x = 0.34, red = false, zone = "BarOuter" },
			}
			for _, lens in lenses do
				zone((if lens.red then "LightRed_" else "LightBlue_") .. lens.zone, Vector3.new(bw, 0.32 * K, 1.0 * K), Vector3.new(lens.x * roofW * 1.12, by + 0.3 * K, bz), lens.red)
			end
		end
		if opts.grille then
			zone("LightRed_Front", Vector3.new(s.W * 0.16, 0.18 * K, 0.12 * K), Vector3.new(-s.W * 0.2, base + lowH * 0.55, -half - 0.05 * K), true)
			zone("LightBlue_Front", Vector3.new(s.W * 0.16, 0.18 * K, 0.12 * K), Vector3.new(s.W * 0.2, base + lowH * 0.55, -half - 0.05 * K), false)
		end
		zone("LightRed_Rear", Vector3.new(s.W * 0.2, 0.14 * K, 0.2 * K), Vector3.new(-s.W * 0.2, belt + 0.55 * K, zr - runR * 0.45), true)
		zone("LightBlue_Rear", Vector3.new(s.W * 0.2, 0.14 * K, 0.2 * K), Vector3.new(s.W * 0.2, belt + 0.55 * K, zr - runR * 0.45), false)
		Packages.addInteriorLights(model, finish, at, {
			width = s.W, belt = belt, roof = roofY, zf = zf, zr = zr, dashZ = dashZ, dashY = belt + 0.56 * K,
		}, config, opts)
	end

	-- Dark wheel openings, so the wheels sit in the body instead of outside it
	for _, z in { -s.L * 0.33, s.L * 0.33 } do
		for _, side in { -1, 1 } do
			local arch = piece("Arch", Vector3.new(1.3 * K, s.wheelR * 2.3, s.wheelR * 2.3), Vector3.new(side * (s.W / 2 - 0.62 * K), -0.3 * K, z), BLACK)
			arch.Shape = Enum.PartType.Cylinder
		end
	end

	if withWheels then
		local wheelX = Packages.wheelX(s)
		for _, z in { -s.L * 0.33, s.L * 0.33 } do
			for _, side in { -1, 1 } do
				local pos = Vector3.new(side * wheelX, -0.3 * K, z)
				local tire = piece("Wheel", Vector3.new(1.2 * K, s.wheelR * 2, s.wheelR * 2), CFrame.new(pos), Color3.fromRGB(25, 25, 25))
				tire.Shape = Enum.PartType.Cylinder
				local rim = piece("Rim", Vector3.new(1.28 * K, s.wheelR * 1.2, s.wheelR * 1.2), CFrame.new(pos), Color3.fromRGB(170, 172, 178), Enum.Material.Metal)
				rim.Shape = Enum.PartType.Cylinder
			end
		end
	end
end

-- Where the light rig (floods, glows) goes for a code-built car; same numbers the old builder used
function Packages.rigFor(s: Shape): { headX: number, headY: number, headZ: number, roofY: number, roofZ: number, frontZ: number }
	local base = Packages.BASE
	return {
		headX = s.W / 2 - K,
		headY = base + s.bodyH * 0.6,
		headZ = -s.L / 2 - 0.1 * K,
		roofY = base + s.bodyH + s.cabH + 0.25 * K,
		roofZ = s.cabZ - s.cabL * 0.2,
		frontZ = -s.L / 2,
	}
end

return Packages
