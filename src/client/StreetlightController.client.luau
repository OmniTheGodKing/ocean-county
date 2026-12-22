--!strict
-- Streetlights. The server owns each lamp's PointLight (Enabled is the power truth: outages and burnt-out bulbs turn it
-- off) and the head's Material and Color. This script restyles its own copy on this client only:
--   * The head part looks off by day (plain grey) and lit at night (neon in the lamp color of the place it stands in).
--   * The old flat PointLight wash is silenced (Brightness 0, Enabled untouched). A small fixed pool of downward
--     SpotLights moves to the nearest lit, powered lamps and makes the pools of light on the road.
--   * Switch-on is staggered per lamp (a stable hash of its position) and follows LightState.look.lampWant, so lamps come
--     on around dusk, a little earlier under a storm-dark sky, and stay off in the daytime.
--   * Each tick looks at a slice of the lamps, never all of them. Power is read from Light.Enabled, never from Material.
-- Also runs a light mist over the fountain (tag "Fountain"): near only, less on phones, off on low graphics.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InstanceMap = require(Shared:WaitForChild("InstanceMap"))
local LightingProfiles = require(Shared:WaitForChild("LightingProfiles"))
local LightState = require(script.Parent:WaitForChild("LightState"))
local UI = require(script.Parent:WaitForChild("UI"))

local FOUNTAIN_RATE = 20 -- particles per second (8 when reduced)
local FOUNTAIN_RANGE = 120 -- studs
local SOFT_TEXTURE = "rbxasset://textures/particles/smoke_main.dds" -- ships with the engine
local SLICES = 5 -- every lamp is looked at once per SLICES steps
local POOL_EVERY = 0.4 -- seconds between pool re-assignments
local SPOT = { angle = 130, range = 68, brightness = 3.2 }
local OFF_COLOR = Color3.fromRGB(86, 90, 96)

-- Fountain mist -------------------------------------------------------------------

local mistAttachment = Instance.new("Attachment")
mistAttachment.Name = "FountainMist"
mistAttachment.Parent = workspace.Terrain
local mist = Instance.new("ParticleEmitter")
mist.Name = "Mist"
mist.Texture = SOFT_TEXTURE
mist.Color = ColorSequence.new(Color3.fromRGB(225, 238, 250))
mist.LightEmission = 0.1
mist.LightInfluence = 1
mist.Lifetime = NumberRange.new(2, 3)
mist.Speed = NumberRange.new(1.5, 3)
mist.SpreadAngle = Vector2.new(35, 35)
mist.Acceleration = Vector3.new(0, -1, 0)
mist.Rotation = NumberRange.new(0, 360)
mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) })
mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(1, 1) })
mist.Rate = FOUNTAIN_RATE
mist.Enabled = false
mist.Parent = mistAttachment

local fountain: BasePart? = nil
local function findFountain()
	fountain = nil
	for _, item in CollectionService:GetTagged("Fountain") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			fountain = item
			-- World height of the top of the part, whatever its rotation
			local cf = item.CFrame
			local half = (math.abs(cf.RightVector.Y) * item.Size.X + math.abs(cf.UpVector.Y) * item.Size.Y + math.abs(cf.LookVector.Y) * item.Size.Z) / 2
			mistAttachment.WorldPosition = cf.Position + Vector3.new(0, half, 0)
			break
		end
	end
end
findFountain()
CollectionService:GetInstanceAddedSignal("Fountain"):Connect(findFountain)
CollectionService:GetInstanceRemovedSignal("Fountain"):Connect(findFountain)

local function updateMist(from: Vector3)
	local f = fountain
	local tier = if f and f.Parent and (f.Position - from).Magnitude < FOUNTAIN_RANGE then UI.effectsTier() else 0
	mist.Rate = if tier == 1 then FOUNTAIN_RATE * 0.4 else FOUNTAIN_RATE
	mist.Enabled = tier > 0
end


-- Lamps -----------------------------------------------------------------------------------------------------

type Lamp = {
	part: BasePart,
	light: Light?, -- the server's PointLight (power truth)
	threshold: number, -- lamp comes on when look.lampWant passes this
	color: Color3, -- lamp color of the place it stands in
	head: Color3, -- the lit head: the same hue, held down so Neon does not bloom to white over an amber pool
	brightness: number, -- spot brightness multiplier of the place
	lit: boolean, -- what this client last wrote
	slot: number?, -- pool index while it holds a SpotLight
	dist: number,
}

local lamps: { Lamp } = {}
local byPart: { [BasePart]: Lamp } = InstanceMap()
local envScratch: LightingProfiles.EnvMix = { urban = 0, suburban = 0, industrial = 0, rural = 1, coastal = 0, power = 1 }
local ENV_NAMES = { "urban", "suburban", "industrial", "rural", "coastal" }

local function hash01(x: number, z: number): number
	local v = math.sin(x * 12.9898 + z * 78.233) * 43758.5453
	return v - math.floor(v)
end

local function headColor(c: Color3): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(h, math.min(1, s * 1.15), v * 0.72)
end

local function lampFor(part: BasePart): Lamp?
	local existing = byPart[part]
	if existing then
		return existing
	end
	local light = part:FindFirstChildWhichIsA("Light")
	local pos = part.Position
	LightingProfiles.environmentAt(pos.X, pos.Z, envScratch)
	local r, g, b, brightness = 0, 0, 0, 0
	for _, name in ENV_NAMES do
		local w = envScratch[name] :: number
		local e = LightingProfiles.environments[name]
		r += e.lamp.R * w
		g += e.lamp.G * w
		b += e.lamp.B * w
		brightness += e.lampBrightness * w
	end
	-- Denser places switch on in a tighter window; the hash spreads switch-on across the dusk ramp
	local lamp: Lamp = {
		part = part,
		light = light,
		threshold = 0.1 + 0.4 * hash01(pos.X, pos.Z),
		color = Color3.new(r, g, b),
		head = headColor(Color3.new(r, g, b)),
		brightness = brightness,
		lit = false,
		slot = nil,
		dist = math.huge,
	}
	table.insert(lamps, lamp)
	byPart[part] = lamp
	return lamp
end

local function removeLamp(part: Instance)
	local lamp = byPart[part :: BasePart]
	if lamp then
		local index = table.find(lamps, lamp)
		if index then
			table.remove(lamps, index)
		end
		lamp.light = nil
		lamp.part = nil :: any
	end
end

for _, item in CollectionService:GetTagged("Streetlight") do
	if item:IsA("BasePart") then
		lampFor(item)
	end
end
CollectionService:GetInstanceAddedSignal("Streetlight"):Connect(function(item)
	if item:IsA("BasePart") then
		lampFor(item)
	end
end)
CollectionService:GetInstanceRemovedSignal("Streetlight"):Connect(removeLamp)

-- Spot pool ---------------------------------------------------------------------------------------------------

type Slot = { holder: Part, spot: SpotLight, lamp: Lamp? }
local pool: { Slot } = {}
local poolFolder = Instance.new("Folder")
poolFolder.Name = "StreetlightPool"
poolFolder.Parent = workspace

local function growPool(size: number)
	while #pool < size do
		local holder = Instance.new("Part")
		holder.Name = "LampSpot"
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.CanTouch = false
		holder.CastShadow = false
		holder.Transparency = 1
		holder.Size = Vector3.new(0.2, 0.2, 0.2)
		holder.CFrame = CFrame.new(0, -500, 0)
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Angle = SPOT.angle
		spot.Range = SPOT.range
		spot.Brightness = 0
		spot.Shadows = false
		spot.Enabled = false
		spot.Parent = holder
		holder.Parent = poolFolder
		table.insert(pool, { holder = holder, spot = spot, lamp = nil })
	end
end

local function releaseSlot(index: number)
	local slot = pool[index]
	if slot.lamp then
		slot.lamp.slot = nil
		slot.lamp = nil
	end
	slot.spot.Enabled = false
	slot.spot.Brightness = 0
end

-- Which lamps hold the pool: the nearest lit ones, keeping a lamp's slot while it stays in range
local candidates: { Lamp } = {}
local function assignPool(camera: Vector3, tier: LightingProfiles.Tier)
	growPool(tier.spotPool)
	for i = tier.spotPool + 1, #pool do
		releaseSlot(i)
	end
	table.clear(candidates)
	local radius = tier.lampRadius
	for _, lamp in lamps do
		local part = lamp.part
		if lamp.lit and part.Parent then
			local d = (part.Position - camera).Magnitude
			lamp.dist = d
			if d < radius then
				table.insert(candidates, lamp)
			end
		elseif lamp.slot then
			releaseSlot(lamp.slot)
		end
	end
	table.sort(candidates, function(a, b)
		return a.dist < b.dist
	end)
	local wanted: { [Lamp]: boolean } = {}
	for i = 1, math.min(#candidates, tier.spotPool) do
		wanted[candidates[i]] = true
	end
	-- free slots whose lamp fell out of the nearest set
	for i = 1, tier.spotPool do
		local slot = pool[i]
		if slot.lamp and not wanted[slot.lamp] then
			releaseSlot(i)
		end
	end
	local free = 1
	for i = 1, math.min(#candidates, tier.spotPool) do
		local lamp = candidates[i]
		if not lamp.slot then
			while free <= tier.spotPool and pool[free].lamp do
				free += 1
			end
			if free > tier.spotPool then
				break
			end
			local slot = pool[free]
			slot.lamp = lamp
			lamp.slot = free
			slot.holder.CFrame = CFrame.new(lamp.part.Position - Vector3.new(0, 0.5, 0))
			slot.spot.Color = lamp.color
			slot.spot.Enabled = true
		end
	end
	-- brightness fades with distance, so a swap at the edge of the pool is never a pop
	local look = LightState.look
	local power = if look then look.lampBrightness else 1
	for i = 1, tier.spotPool do
		local slot = pool[i]
		local lamp = slot.lamp
		if lamp then
			local fade = math.clamp((radius - lamp.dist) / (radius * 0.35), 0, 1)
			slot.spot.Brightness = SPOT.brightness * lamp.brightness * fade * (if power > 0 then 1 else 0)
		end
	end
end

-- Per-lamp state -----------------------------------------------------------------------------------------------

local function styleLamp(lamp: Lamp, want: number)
	local part = lamp.part
	local light = lamp.light
	if not part.Parent then
		return
	end
	if not light or not light.Parent then
		light = part:FindFirstChildWhichIsA("Light")
		lamp.light = light
	end
	local powered = light ~= nil and light.Enabled
	local on = powered and want > lamp.threshold
	-- silence the old wide wash once; the spot pool replaces it
	if light and light.Brightness ~= 0 then
		light.Brightness = 0
	end
	if on ~= lamp.lit or (on and part.Material ~= Enum.Material.Neon) or (not on and part.Material == Enum.Material.Neon) then
		lamp.lit = on
		if on then
			part.Material = Enum.Material.Neon
			part.Color = lamp.head
		else
			part.Material = Enum.Material.SmoothPlastic
			part.Color = OFF_COLOR
		end
	end
end

local cursor = 0
local lastPool = 0
local lastStep = -1

RunService.Heartbeat:Connect(function()
	local look = LightState.look
	if not look or LightState.step == lastStep then
		return
	end
	lastStep = LightState.step
	local count = #lamps
	if count == 0 then
		return
	end
	local want = look.lampWant
	-- One slice of the lamps per look step
	local per = math.max(1, math.ceil(count / SLICES))
	for _ = 1, per do
		cursor = cursor % count + 1
		local lamp = lamps[cursor]
		if lamp and lamp.part then
			styleLamp(lamp, want)
		end
	end
	local clock = os.clock()
	if clock - lastPool >= POOL_EVERY then
		lastPool = clock
		assignPool(LightState.cameraPos, LightState.tier)
	end
end)


-- Fountain mist is the only thing here that runs on a plain timer
task.spawn(function()
	while true do
		local camera = workspace.CurrentCamera
		if camera then
			updateMist(camera.CFrame.Position)
		end
		task.wait(0.5)
	end
end)
