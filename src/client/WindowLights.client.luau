--!strict
-- Lit windows, storefronts and powered signs at night.
--
-- Windows come from SHARED/WindowData, a list baked once from the glass meshes (no runtime mesh reads). Each entry is one whole
-- window. A small fixed pool of thin glow slabs is moved onto the nearest lit windows around the camera. A window is not a
-- lamp: dim warm white, a little variation, slightly see-through so the dark glass still shows.
--
-- Which windows are lit is a pure function of the window's position, the hour, the weather and the grid power, so every client
-- agrees and a late joiner sees the same thing. A district that is out of power goes dark (windows and signs) unless the building
-- is within BACKUP_RADIUS of a backup anchor (LightState.backup, replicated by PowerService).
--
-- Signs: every sign is a SurfaceGui that ignores light (LightInfluence 0, so it glows). They are registered as they stream in
-- (any name: Sign, NameSign, BadgeName, parking, FOR LEASE), at any distance. In an outage without backup power a sign is switched
-- to LightInfluence 1 on this client, which makes it an ordinary dark panel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Districts = require(Shared:WaitForChild("Districts"))
local WindowData = require(Shared:WaitForChild("WindowData")) :: { [string]: { string } }
local LightState = require(script.Parent:WaitForChild("LightState"))

local STEP = 0.6 -- seconds between window updates
local BACKUP_RADIUS = 70 -- same radius PowerService uses for backup power

-- Dim, low-saturation warm whites (about 2400 to 4000 K) that differ window to window, and an occasional cool television
local WARM = Color3.fromRGB(178, 128, 78)
local NEUTRAL = Color3.fromRGB(168, 156, 138)
local TV_COLOR = Color3.fromRGB(74, 90, 122)
local SHOP_WARM = Color3.fromRGB(186, 146, 100)
local SHOP_NEUTRAL = Color3.fromRGB(176, 166, 150)

type Window = { pos: Vector3, size: Vector3, rank: number, shop: boolean, color: Color3, vacant: boolean }
type Building = {
	name: string,
	center: Vector3,
	radius: number,
	windows: { Window },
	occupancy: number, -- 0.35..1, how many of its windows are ever used
	districtId: string?,
	backup: boolean,
	model: Instance?,
}

local function hash01(a: number, b: number, c: number): number
	local v = math.sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
	return v - math.floor(v)
end

local buildings: { Building } = {}
local buildingByName: { [string]: Building } = {}

local function parseWindows(strings: { string }): ({ Window }, Vector3, number)
	local list: { Window } = {}
	local sum = Vector3.zero
	for _, s in strings do
		local f = string.split(s, ",")
		local pos = Vector3.new(tonumber(f[1]) or 0, tonumber(f[2]) or 0, tonumber(f[3]) or 0)
		local size = Vector3.new(tonumber(f[4]) or 1, tonumber(f[5]) or 1, tonumber(f[6]) or 1)
		local rank = hash01(pos.X, pos.Y, pos.Z)
		local shop = f[7] == "1"
		local warmth = hash01(pos.Z, pos.X, 3.1)
		local level = 0.75 + 0.25 * hash01(pos.Y, pos.Z, 5.7) -- brightness varies a lot between windows
		local base = if shop then SHOP_WARM:Lerp(SHOP_NEUTRAL, warmth) else WARM:Lerp(NEUTRAL, warmth)
		local color = if rank > 0.93 and not shop then TV_COLOR else Color3.new(base.R * level, base.G * level, base.B * level)
		table.insert(list, { pos = pos, size = size, rank = rank, shop = shop, color = color, vacant = false })
		sum += pos
	end
	local center = if #list > 0 then sum / #list else Vector3.zero
	local radius = 0
	for _, w in list do
		radius = math.max(radius, (w.pos - center).Magnitude)
	end
	return list, center, radius
end

local function isBackup(center: Vector3): boolean
	for _, anchor in LightState.backup do
		if Vector3.new(center.X - anchor.X, 0, center.Z - anchor.Z).Magnitude <= BACKUP_RADIUS then
			return true
		end
	end
	return false
end

local function build()
	local map = workspace:WaitForChild("Map", 60)
	local folder = if map then map:WaitForChild("Buildings", 30) else nil
	for name, strings in WindowData do
		local list, center, radius = parseWindows(strings)
		local district = Districts.districtAt(center)
		local model = if folder then folder:FindFirstChild(name) else nil
		local entry: Building = {
			name = name,
			center = center,
			radius = radius,
			windows = list,
			occupancy = 0.4 + 0.6 * hash01(center.X, center.Z, 7),
			districtId = if district then district.id else nil,
			backup = false,
			model = model,
		}
		table.insert(buildings, entry)
		buildingByName[name] = entry
	end
end
task.spawn(build)

-- Buildings made of plain glass Parts (agencies, hospital, the outer-road shops) are not in WindowData: their windows are read
-- straight from the parts, which costs nothing. A flat pane is one window, a glass band around a building or a long storefront is
-- cut at the wall piers, or into even sections. See-through glass (you can look into the room) and doors are left alone. Parts can stream in late, so a
-- building is marked dirty when glass arrives and rebuilt, one per update.
local SECTION = 9.5 -- studs, about one window
local STAFFED = 0.75 -- these places are mostly in use at night
local dirty: { [Instance]: boolean } = {}

local function addPane(list: { Window }, pos: Vector3, size: Vector3, shop: boolean)
	-- rank decides how early a window lights
	local rank = hash01(pos.X, math.floor(pos.Y / 16), pos.Z)
	local tone = if shop then SHOP_WARM:Lerp(SHOP_NEUTRAL, 0.5) else WARM:Lerp(NEUTRAL, 0.55 + 0.45 * hash01(pos.Z, pos.X, 3.1))
	table.insert(list, { pos = pos, size = size, rank = rank, shop = shop, color = tone, vacant = false })
end

-- World size of a part: buildings only stand on right angles
local function worldSize(part: BasePart): Vector3
	local s = part.CFrame:VectorToWorldSpace(part.Size)
	return Vector3.new(math.abs(s.X), math.abs(s.Y), math.abs(s.Z))
end

-- Openings along one face as { center offset, width }: the gaps between wall piers if there are any, else even sections
local function openings(part: BasePart, size: Vector3, face: Vector3, piers: { BasePart }): { { number } }
	local alongX = face.X == 0
	local depth = if alongX then size.Z else size.X
	local width = if alongX then size.X else size.Z
	local spans: { { number } } = {}
	for _, pier in piers do
		local off = pier.Position - part.Position
		if math.abs(face:Dot(off) - depth / 2) < 3 and math.abs(off.Y) < pier.Size.Y / 2 then
			local ps = worldSize(pier)
			local half = (if alongX then ps.X else ps.Z) / 2
			local at = if alongX then off.X else off.Z
			table.insert(spans, { at - half, at + half })
		end
	end
	local out: { { number } } = {}
	if #spans > 0 then
		table.sort(spans, function(a, b)
			return a[1] < b[1]
		end)
		local from = -width / 2
		table.insert(spans, { width / 2, width / 2 })
		for _, span in spans do
			local gap = span[1] - from
			if gap > 2 then
				table.insert(out, { from + gap / 2, gap * 0.94 })
			end
			from = math.max(from, span[2])
		end
		return out
	end
	local count = if width > SECTION * 1.6 then math.floor(width / SECTION) else 1
	local step = width / count
	for i = 1, count do
		table.insert(out, { -width / 2 + (i - 0.5) * step, if count > 1 then step * 0.86 else width * 0.92 })
	end
	return out
end

local function readParts(model: Instance): { Window }
	local glass: { BasePart } = {}
	local piers: { BasePart } = {}
	local sum = Vector3.zero
	for _, d in model:GetDescendants() do
		if d:IsA("Part") and d.Name == "Pier" then
			table.insert(piers, d)
		elseif d:IsA("Part") and d.Material == Enum.Material.Glass and d.Transparency < 0.3 and d.Name ~= "Door" then
			table.insert(glass, d)
			sum += d.Position
		end
	end
	local list: { Window } = {}
	if #glass == 0 then
		return list
	end
	local middle = sum / #glass
	for _, part in glass do
		local size = worldSize(part)
		local band = math.min(size.X, size.Z) > 2
		for _, face in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
			local alongX = face.X == 0
			local depth = if alongX then size.Z else size.X
			if not band and (depth > 1 or face:Dot(part.Position - middle) <= 0) then
				continue -- a flat pane only shows its outward side
			end
			local tall = size.Y * 0.92
			for _, open in openings(part, size, face, if band then piers else {}) do
				local pos = part.Position + face * (depth / 2 + 0.08) + (if alongX then Vector3.new(open[1], 0, 0) else Vector3.new(0, 0, open[1]))
				addPane(list, pos, if alongX then Vector3.new(open[2], tall, 0.1) else Vector3.new(0.1, tall, open[2]), part.Name == "Storefront")
			end
		end
	end
	-- the panes of one window (side by side, or upper and lower sash) light together
	for i, w in list do
		for j = 1, i - 1 do
			local other = list[j]
			local gap = other.pos - w.pos
			if other.size.X < 4 and other.size.Z < 4 and w.size.X < 4 and w.size.Z < 4 and math.abs(gap.Y) < 5.5 and gap.X * gap.X + gap.Z * gap.Z < 3.6 * 3.6 then
				w.rank, w.color = other.rank, other.color
				break
			end
		end
	end
	return list
end

local function rebuildFromParts(model: Instance)
	local list = readParts(model)
	if #list == 0 then
		return
	end
	local center = Vector3.zero
	for _, w in list do
		center += w.pos
	end
	center /= #list
	local radius = 0
	for _, w in list do
		radius = math.max(radius, (w.pos - center).Magnitude)
	end
	local district = Districts.districtAt(center)
	local entry = buildingByName[model.Name]
	if entry then
		entry.windows, entry.center, entry.radius = list, center, radius
		return
	end
	local made: Building = {
		name = model.Name,
		center = center,
		radius = radius,
		windows = list,
		occupancy = STAFFED,
		districtId = if district then district.id else nil,
		backup = false,
		model = model,
	}
	table.insert(buildings, made)
	buildingByName[model.Name] = made
end

task.spawn(function()
	local map = workspace:WaitForChild("Map", 60)
	local folder = if map then map:WaitForChild("Buildings", 30) else nil
	if not folder then
		return
	end
	local function mark(item: Instance)
		if item:IsA("Part") and item.Material == Enum.Material.Glass then
			local model: Instance? = item
			while model and model.Parent ~= folder do
				model = model.Parent
			end
			if model and not WindowData[model.Name] and model.Name ~= "Town Square" then
				dirty[model] = true
			end
		end
	end
	for _, item in folder:GetDescendants() do
		mark(item)
	end
	folder.DescendantAdded:Connect(mark)
end)

-- Which windows are lit -------------------------------------------------------------------------------------------------

-- Share of windows in use at this hour (0..1): fills in with the dusk, thins after midnight, nearly gone by 5.
local function lit(hour: number, dark: number, lampWant: number): number
	local base = math.clamp((dark - 0.45) / 0.35, 0, 1)
	local night: number
	if hour >= 18 then
		night = 1 - (hour - 18) / 6 * 0.35 -- 1.0 at 18:00, 0.65 at midnight
	elseif hour < 5 then
		night = 0.65 - hour / 5 * 0.5 -- 0.65 at midnight, 0.15 at 5
	else
		night = 0.15 + math.clamp(hour - 5, 0, 1) * 0.1
	end
	-- a storm-dark afternoon puts some lights on too
	return math.max(base * night, lampWant * 0.35 * (if dark < 0.5 then 1 else 0))
end

-- Shops stay lit until they close at 22:00, then keep a few lights on
local function shopLit(hour: number, base: number): number
	if hour >= 22 or hour < 6 then
		return base * 0.25
	end
	return math.min(1, base * 1.5)
end

-- Pool of glow slabs ----------------------------------------------------------------------------------------------------

type Slot = { part: Part, window: Window? }
local pool: { Slot } = {}
local poolFolder = Instance.new("Folder")
poolFolder.Name = "LitWindows"
poolFolder.Parent = workspace

local function growPool(size: number)
	while #pool < size do
		local p = Instance.new("Part")
		p.Name = "LitWindow"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Transparency = 1
		p.Size = Vector3.new(1, 1, 0.1)
		p.CFrame = CFrame.new(0, -500, 0)
		p.Parent = poolFolder
		table.insert(pool, { part = p, window = nil })
	end
end

local function park(slot: Slot)
	slot.window = nil
	slot.part.Transparency = 1
	slot.part.CFrame = CFrame.new(0, -500, 0)
end

local chosen: { Window } = {}
local chosenDistance: { [Window]: number } = {}
local isChosen: { [Window]: boolean } = {}
local usedBy: { [Window]: Slot } = {}

-- Signs ---------------------------------------------------------------------------------------------------------------------

type SignEntry = { gui: SurfaceGui, pos: Vector3, districtId: string?, powered: boolean }
local signs: { SignEntry } = {}
local signSeen: { [SurfaceGui]: boolean } = {}

-- Shops with a FOR LEASE sign are empty: their shop windows stay dark. The sign sits over the shopfront, so shop windows of the
-- same building within a few studs sideways and below it belong to that unit.
local function markVacant(gui: SurfaceGui, part: BasePart)
	local label = gui:FindFirstChildWhichIsA("TextLabel", true)
	if not label or not string.find(string.upper(label.Text), "FOR LEASE", 1, true) then
		return
	end
	local model = part:FindFirstAncestorOfClass("Model")
	local b = if model then buildingByName[model.Name] else nil
	if not b then
		return
	end
	for _, w in b.windows do
		if w.shop and not w.vacant and w.pos.Y < part.Position.Y + 2 then
			local dx, dz = w.pos.X - part.Position.X, w.pos.Z - part.Position.Z
			if dx * dx + dz * dz < 13 * 13 then
				w.vacant = true
			end
		end
	end
end

local function addSign(item: Instance)
	if not item:IsA("SurfaceGui") or signSeen[item] or item.LightInfluence ~= 0 then
		return
	end
	local part = item.Adornee or item.Parent
	if not part or not part:IsA("BasePart") then
		return
	end
	signSeen[item] = true
	markVacant(item, part)
	local district = Districts.districtAt(part.Position)
	table.insert(signs, { gui = item, pos = part.Position, districtId = if district then district.id else nil, powered = true })
end

task.spawn(function()
	local map = workspace:WaitForChild("Map", 60)
	if not map then
		return
	end
	local waited = 0
	while #buildings == 0 and waited < 30 do
		task.wait(0.5) -- vacancy needs the building list
		waited += 0.5
	end
	for _, item in map:GetDescendants() do
		addSign(item)
	end
	map.DescendantAdded:Connect(addSign)
end)

local function updateSigns()
	for i = #signs, 1, -1 do
		local e = signs[i]
		if not e.gui.Parent then
			signSeen[e.gui] = nil
			table.remove(signs, i)
		else
			local out = if e.districtId then LightState.powerOut[e.districtId] else nil
			local powered = not out or isBackup(e.pos)
			if powered ~= e.powered or (not powered and e.gui.LightInfluence ~= 1) then
				e.powered = powered
				e.gui.LightInfluence = if powered then 0 else 1
			end
		end
	end
end

-- A small pooled spill of light from the nearest few lit shop windows onto the sidewalk (real lights, so a few only)
local spillParts: { Part } = {}
local spillFolder = Instance.new("Folder")
spillFolder.Name = "WindowSpill"
spillFolder.Parent = workspace
local SPILL_RANGE = 45 -- only shop windows this close to the camera get a spill

local function updateSpill(count: number, camera: Vector3)
	while #spillParts < count do
		local p = Instance.new("Part")
		p.Name = "Spill"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Transparency = 1
		p.Size = Vector3.one
		local light = Instance.new("PointLight")
		light.Range = 15
		light.Brightness = 0.7
		light.Color = Color3.fromRGB(255, 200, 140)
		light.Shadows = false
		light.Enabled = false
		light.Parent = p
		p.Parent = spillFolder
		table.insert(spillParts, p)
	end
	local used = 0
	for _, w in chosen do -- chosen is sorted nearest first
		if used >= count then
			break
		end
		if w.shop and chosenDistance[w] < SPILL_RANGE then
			used += 1
			local normal = if w.size.X < w.size.Z then Vector3.xAxis else Vector3.zAxis
			if normal:Dot(camera - w.pos) < 0 then
				normal = -normal
			end
			local p = spillParts[used]
			p.Position = w.pos + normal * 2.5 - Vector3.new(0, w.size.Y * 0.25, 0)
			local spill = p:FindFirstChildOfClass("PointLight")
			if spill then
				spill.Enabled = true
			end
		end
	end
	for i = used + 1, #spillParts do
		local spill = spillParts[i]:FindFirstChildOfClass("PointLight")
		if spill then
			spill.Enabled = false
		end
	end
end

local function update()
	local tier = LightState.tier
	local look = LightState.look
	if not look then
		return
	end
	local camera = LightState.cameraPos
	local radius = tier.windowRadius
	local hour = LightState.hour
	local fraction = lit(hour, look.dark, look.lampWant)
	local shop = shopLit(hour, fraction)

	updateSigns()
	local changed = next(dirty)
	if changed then
		dirty[changed] = nil
		rebuildFromParts(changed)
	end

	-- power per building (cheap: a table lookup)
	local list: { Building } = {}
	for _, b in buildings do
		local near = (b.center - camera).Magnitude <= radius + b.radius + 20
		if near then
			b.backup = isBackup(b.center)
			local out = if b.districtId then LightState.powerOut[b.districtId] else nil
			local powered = not out or b.backup
			if powered then
				table.insert(list, b)
			end
		end
	end

	if tier.litWindows <= 0 then
		for _, slot in pool do
			if slot.window then
				park(slot)
			end
		end
		updateSpill(0, camera)
		return
	end
	growPool(tier.litWindows)
	for i = tier.litWindows + 1, #pool do
		if pool[i].window then
			park(pool[i])
		end
	end

	table.clear(chosen)
	table.clear(chosenDistance)
	if fraction > 0.01 then
		for _, b in list do
			local limit = fraction * b.occupancy
			local shopLimit = shop * (0.5 + 0.5 * b.occupancy)
			for _, w in b.windows do
				if not w.vacant and w.rank < (if w.shop then shopLimit else limit) then
					local d = (w.pos - camera).Magnitude
					if d < radius then
						table.insert(chosen, w)
						chosenDistance[w] = d
					end
				end
			end
		end
		table.sort(chosen, function(a, b)
			return chosenDistance[a] < chosenDistance[b]
		end)
	end

	-- keep windows that already hold a slot, hand the rest free slots
	table.clear(usedBy)
	table.clear(isChosen)
	local count = math.min(#chosen, tier.litWindows)
	for i = 1, count do
		isChosen[chosen[i]] = true
	end
	for i = 1, tier.litWindows do
		local slot = pool[i]
		local w = slot.window
		if w then
			if isChosen[w] then
				usedBy[w] = slot
			else
				park(slot)
			end
		end
	end
	local free = 1
	for i = 1, count do
		local w = chosen[i]
		if not usedBy[w] then
			while free <= tier.litWindows and pool[free].window do
				free += 1
			end
			if free > tier.litWindows then
				break
			end
			local slot = pool[free]
			slot.window = w
			slot.part.Size = w.size
			slot.part.CFrame = CFrame.new(w.pos)
			slot.part.Color = w.color
			slot.part.Transparency = if w.shop then 0.5 else 0.4
			usedBy[w] = slot
		end
	end
	updateSpill(if tier.litWindows >= 150 then 3 elseif tier.litWindows >= 70 then 2 else 0, camera)
end

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc >= STEP then
		acc = 0
		update()
	end
end)
