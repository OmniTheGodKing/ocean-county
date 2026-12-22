--!strict
-- Wet roads. Roads darken and pick up a smoother surface while it rains, then dry slowly. Purely a look on this client:
-- the server's RoadWet attribute (grip) is untouched, and roads are put back to exactly their original color and
-- reflectance when dry. Wetness comes from LightState.wetness (a function of replicated weather state and server time, so
-- a late joiner sees the same roads, mid-dry included).
--
--   * Roads (about 180 parts) change together, a few per step, only when wetness has moved a visible amount.
--   * Sidewalks get half the effect and only within the tier's wet radius of the camera.
--   * No mirror: a small reflectance and a darker color. Nothing else on the map is touched.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))
local LightState = require(script.Parent:WaitForChild("LightState"))

local ROAD_DARKEN = 0.67 -- color multiplier at full wet (wet asphalt is darker, not black)
local ROAD_SHEEN = 0.05 -- added Reflectance at full wet (higher mirrors the blue skybox even under rain clouds)
local SMOOTH_ON = 0.45 -- wetness at which a road swaps to a smooth material (engine specular: lamps and headlights get a highlight)
local SMOOTH_OFF = 0.3
local WALK_DARKEN = 0.78
local WALK_SHEEN = 0.04
local COOL = Color3.new(1, 1, 1) -- neutral: a cool tint turned wet roads blue
local STEP_BATCH = 24 -- road parts restyled per look step
local QUANT = 0.04 -- wetness is applied in steps this big

local ASPHALT_MAP = Color3.fromRGB(52, 54, 58) -- what the map builder paints roads
local ASPHALT_LIT = Color3.fromRGB(92, 94, 98)

type Original = { color: Color3, reflectance: number, material: Enum.Material }
type Piece = { part: BasePart, original: Original, applied: number, sidewalk: boolean }

local roads: { Piece } = {}
local walks: { Piece } = {}
local pieces: { [BasePart]: Piece } = InstanceMap()

local function register(part: Instance, sidewalk: boolean)
	if not part:IsA("BasePart") or pieces[part] then
		return
	end
	if not sidewalk and part.Material == Enum.Material.Asphalt and part.Color == ASPHALT_MAP then
		part.Color = ASPHALT_LIT -- material audit: new asphalt is mid gray, not black, so dusk skylight can still read it
	end
	if not sidewalk and part.Reflectance > 0.03 then
		part.Reflectance = 0.03 -- material audit: dry asphalt is not glossy (it was 0.1 and flashed the low sun)
	end
	local piece: Piece = { part = part, original = { color = part.Color, reflectance = part.Reflectance, material = part.Material }, applied = 0, sidewalk = sidewalk }
	pieces[part] = piece
	table.insert(if sidewalk then walks else roads, piece)
end

local function applyTo(piece: Piece, wet: number)
	local part = piece.part
	if not part.Parent then
		return
	end
	if wet == 0 then
		if piece.applied ~= 0 then
			part.Color = piece.original.color
			part.Reflectance = piece.original.reflectance
			if not piece.sidewalk and part.Material ~= piece.original.material then
				part.Material = piece.original.material -- also when wetness jumps straight to dry
			end
		end
	else
		local darken = if piece.sidewalk then WALK_DARKEN else ROAD_DARKEN
		local sheen = if piece.sidewalk then WALK_SHEEN else ROAD_SHEEN
		local o = piece.original.color
		local wetColor = Color3.new(o.R * darken * COOL.R, o.G * darken * COOL.G, o.B * darken * COOL.B)
		part.Color = o:Lerp(wetColor, wet)
		part.Reflectance = piece.original.reflectance + sheen * wet
		if not piece.sidewalk then
			if wet >= SMOOTH_ON then
				if part.Material ~= Enum.Material.SmoothPlastic then
					part.Material = Enum.Material.SmoothPlastic
				end
			elseif wet <= SMOOTH_OFF and part.Material ~= piece.original.material then
				part.Material = piece.original.material
			end
		end
	end
	piece.applied = wet
end

-- Find the parts: roads are tagged RoadSegment; sidewalks live in Map.Sidewalks
for _, part in CollectionService:GetTagged("RoadSegment") do
	register(part, false)
end
CollectionService:GetInstanceAddedSignal("RoadSegment"):Connect(function(part)
	register(part, false)
end)
task.spawn(function()
	local map = workspace:WaitForChild("Map", 60)
	local folder = if map then map:WaitForChild("Sidewalks", 30) else nil
	if folder then
		for _, part in folder:GetChildren() do
			register(part, true)
		end
	end
end)

local lastStep = -1
local roadCursor = 0
local walkCursor = 0
local target = 0

RunService.Heartbeat:Connect(function()
	if LightState.step == lastStep or not LightState.look then
		return
	end
	lastStep = LightState.step
	local tier = LightState.tier
	local wet = math.floor(LightState.wetness / QUANT + 0.5) * QUANT
	if wet < QUANT then
		wet = 0
	end
	target = wet

	-- Roads: walk the list a slice at a time until every road shows the target
	local count = #roads
	for _ = 1, math.min(STEP_BATCH, count) do
		roadCursor = roadCursor % count + 1
		local piece = roads[roadCursor]
		if math.abs(piece.applied - target) > 0.0001 then
			applyTo(piece, target)
		end
	end

	-- Sidewalks near the camera only; leaving the radius puts them back
	local walkCount = #walks
	if walkCount > 0 then
		local camera = LightState.cameraPos
		local radius = tier.wetRadius
		for _ = 1, math.min(STEP_BATCH * 3, walkCount) do
			walkCursor = walkCursor % walkCount + 1
			local piece = walks[walkCursor]
			local want = if target > 0 and (piece.part.Position - camera).Magnitude < radius + piece.part.Size.Magnitude * 0.5 then target else 0
			if math.abs(piece.applied - want) > 0.0001 then
				applyTo(piece, want)
			end
		end
	end
end)
