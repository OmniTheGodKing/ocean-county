--!strict
-- Road segments and the work on them (addendum s4, Phase 4).
--
-- Segments: every part tagged "RoadSegment" (MapBuilder tags its roads; a real map tags its own, or names road
-- parts "Road" under Workspace.Map) is cut into pieces of at most MAX_CHUNK studs along its long axis. A segment
-- is always in one state:
--   clear   nothing wrong
--   closed  fallen debris across the whole road (every piece still there)
--   debris  some pieces cleared, some left
--   snow    a white layer, made of BUCKET-stud slices (clearing slices is what the plow does visually)
--
-- Debris: DEBRIS_PIECES anchored branch props across the road (collidable). A Public Works worker holds F for
--   DEBRIS_HOLD s at each piece (pays Economy.PUBLICWORKS_PAY.debris each). Last piece clears the segment.
--   Fallback: DEBRIS_COUNTY_DELAY s after it fell, the county crew clears it unless a worker is making progress
--   (progress in the last COUNTY_IDLE s).
-- Snow: cars on a snowy slice get SpeedScale = SNOW_SPEED_SCALE (a model attribute, VehicleController scales its
--   max speed; plow trucks are exempt). The Plow Truck (job vehicle, spawn at the depot) clears a segment by driving
--   along it: the server samples the truck's position (driver must be a Public Works worker) and marks BUCKET
--   slices; at PLOW_COVERAGE of the slices the segment is plowed (pays Economy.PUBLICWORKS_PAY.plow to the driver).
--   Fallback: SNOW_MELT_DELAY after the weather stops being snow, and never later than SNOW_MAX_LIFE.
-- Board: one incident per segment (dedupe by segment) for the "publicworks" audience.
--
-- Routine upkeep (event director generator "publicworks_maintenance"): when the weather is calm and no outage, debris
--   or snow work is open, an on-duty worker gets a pothole (marker on a road segment, hold POTHOLE_HOLD s) or a
--   streetlight out (hold LAMP_HOLD s at the pole). Unanswered tasks are fixed by the county after
--   ROUTINE_COUNTY_DELAY s. Weather work bypasses the director cooldown but obeys Weather.MAX_DEBRIS / MAX_SNOW.
--
--   RoadService.spawnDebris() / applySnow(count) / clearAll()    -- also used by admin commands
--   RoadService.weatherWorkOpen() -> number

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local PowerService = require(script.Parent.PowerService)
local PublicWorksService = require(script.Parent.PublicWorksService)
local WeatherService = require(script.Parent.WeatherService)
local Districts = require(ReplicatedStorage.Shared.Districts)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Util = require(ReplicatedStorage.Shared.Util)
local Weather = require(ReplicatedStorage.Shared.Weather)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)

local MAX_CHUNK = 300
local BUCKET = 20
local DEBRIS_PIECES = 3
local DEBRIS_HOLD = 6
local DEBRIS_COUNTY_DELAY = 480
local COUNTY_IDLE = 120
local PLOW_COVERAGE = 0.8
local PLOW_TICK = 0.5
local PLOW_MAX_GAP = 80 -- consecutive samples further apart than this don't fill the slices between
local SNOW_SPEED_SCALE = 0.6
local SNOW_MAX_LIFE = 1200
local POTHOLE_HOLD = 8
local LAMP_HOLD = 6
local ROUTINE_COUNTY_DELAY = 420 -- unanswered
local ROUTINE_MAX = 900 -- even when accepted
local ROUTINE_LIFETIME = 600
local INCIDENT_LIFETIME = 1500
local ROUTINE_COOLDOWN = 20
local ROUTINE_CAP = 3
local TICK = 1

type State = "clear" | "closed" | "debris" | "snow"

type Piece = { part: Part, cleared: boolean }

type Segment = {
	id: number,
	name: string,
	a: Vector3,
	dir: Vector3, -- flat unit vector from a to b
	perp: Vector3,
	length: number,
	width: number,
	mid: Vector3,
	state: State,
	incidentId: number?,
	createdAt: number,
	lastProgress: number?,
	pieces: { Piece },
	slices: { Part? }, -- snow, one per BUCKET studs
	covered: { boolean },
	coveredCount: number,
	lastT: { [Model]: number },
	meltAt: number?,
	routineOn: boolean, -- a pothole task is on this segment
}

type Routine = {
	kind: "pothole" | "streetlight",
	incidentId: number,
	anchor: Part, -- pothole marker, or the service marker at the pole's foot
	segment: Segment?,
	lamp: { part: BasePart, lights: { Light }, material: Enum.Material, color: Color3 }?,
	createdAt: number,
	done: boolean,
}

local RoadService = {}

local rng = Random.new()
local segments: { Segment } = {}
local byIncident: { [number]: Segment } = {}
local routines: { Routine } = {}
local slowed: { [Model]: boolean } = InstanceMap() :: any
local folder: Folder

local now = Util.now

-- Segments ------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function buildSegments()
	local parts: { BasePart } = {}
	for _, instance in CollectionService:GetTagged("RoadSegment") do
		if instance:IsA("BasePart") then
			table.insert(parts, instance)
		end
	end
	if #parts == 0 then
		local map = workspace:FindFirstChild("Map")
		if map then
			for _, instance in map:GetDescendants() do
				if instance:IsA("BasePart") and instance.Name == "Road" then
					table.insert(parts, instance)
				end
			end
		end
	end
	for _, road in parts do
		local alongX = road.Size.X >= road.Size.Z
		local long = if alongX then road.Size.X else road.Size.Z
		local width = if alongX then road.Size.Z else road.Size.X
		local axis = if alongX then road.CFrame.RightVector else road.CFrame.LookVector
		local dir = flat(axis)
		if dir.Magnitude < 0.5 or long < 40 then
			continue
		end
		dir = dir.Unit
		local top = road.Position.Y + road.Size.Y / 2
		local center = Vector3.new(road.Position.X, top, road.Position.Z)
		local chunks = math.max(1, math.ceil(long / MAX_CHUNK))
		local chunkLength = long / chunks
		for k = 0, chunks - 1 do
			local a = center + dir * (-long / 2 + k * chunkLength)
			local mid = a + dir * (chunkLength / 2)
			local district = Districts.districtAt(mid)
			local segment: Segment = {
				id = #segments + 1,
				name = `{if district then district.name else "County"} road at {math.floor(mid.X + 0.5)}, {math.floor(mid.Z + 0.5)}`,
				a = a,
				dir = dir,
				perp = Vector3.new(-dir.Z, 0, dir.X),
				length = chunkLength,
				width = width,
				mid = mid,
				state = "clear",
				incidentId = nil,
				createdAt = 0,
				lastProgress = nil,
				pieces = {},
				slices = {},
				covered = {},
				coveredCount = 0,
				lastT = {},
				meltAt = nil,
				routineOn = false,
			}
			table.insert(segments, segment)
		end
	end
end

local function pointOn(segment: Segment, fraction: number, lateral: number): Vector3
	return segment.a + segment.dir * (segment.length * fraction) + segment.perp * lateral
end

local function countState(...: State): number
	local wanted = { ... }
	local n = 0
	for _, segment in segments do
		if table.find(wanted, segment.state) then
			n += 1
		end
	end
	return n
end

local function randomClear(): Segment?
	local options: { Segment } = {}
	for _, segment in segments do
		if segment.state == "clear" and not segment.routineOn then
			table.insert(options, segment)
		end
	end
	return if #options > 0 then options[rng:NextInteger(1, #options)] else nil
end

local function label(parent: BasePart, text: string, color: Color3, offset: number)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(170, 28)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offset, 0)
	gui.MaxDistance = 220
	local text_ = Instance.new("TextLabel")
	text_.Size = UDim2.fromScale(1, 1)
	text_.BackgroundTransparency = 1
	text_.Text = text
	text_.TextColor3 = color
	text_.TextStrokeTransparency = 0.3
	text_.Font = Enum.Font.GothamBold
	text_.TextScaled = true
	text_.Parent = gui
	gui.Parent = parent
end

local function clearSegment(segment: Segment, resolution: string)
	for _, piece in segment.pieces do
		if piece.part.Parent then
			piece.part:Destroy()
		end
	end
	for _, slice in segment.slices do
		if slice and slice.Parent then
			slice:Destroy()
		end
	end
	segment.pieces = {}
	segment.slices = {}
	segment.covered = {}
	segment.coveredCount = 0
	segment.lastT = {}
	segment.meltAt = nil
	segment.state = "clear"
	segment.lastProgress = nil
	local incidentId = segment.incidentId
	segment.incidentId = nil
	if incidentId then
		byIncident[incidentId] = nil
		IncidentService.resolve(incidentId, resolution)
	end
end

local function openIncident(segment: Segment, category: string, text: string)
	local incident = IncidentService.create({
		audience = "publicworks",
		category = category,
		priority = 3,
		text = text,
		position = segment.mid,
		caller = "Road monitor",
		source = "environment",
		origin = "automated",
		lifetime = INCIDENT_LIFETIME,
	})
	segment.incidentId = incident.id
	byIncident[incident.id] = segment
end

local function assignWorker(player: Player, incidentId: number): boolean
	local incident = IncidentService.get(incidentId)
	if not incident or (incident.status ~= "pending" and incident.status ~= "active") then
		return false
	end
	return incident.units[player] ~= nil or IncidentService.assign(player, incidentId)
end

-- Debris --------------------------------------------------------------------

local function debrisText(segment: Segment): string
	local left = 0
	for _, piece in segment.pieces do
		if not piece.cleared then
			left += 1
		end
	end
	return `Fallen branches on {segment.name}: {left} of {#segment.pieces} pieces left.`
end

local function onPiece(player: Player, segment: Segment, index: number)
	local piece = segment.pieces[index]
	if not piece or piece.cleared or (segment.state ~= "closed" and segment.state ~= "debris") then
		return
	end
	local incidentId = segment.incidentId
	if not incidentId or not assignWorker(player, incidentId) then
		return
	end
	piece.cleared = true
	segment.lastProgress = now()
	PublicWorksService.payTask(player, incidentId, `debris{index}`, Economy.PUBLICWORKS_PAY.debris)
	piece.part:Destroy()
	local left = 0
	for _, p in segment.pieces do
		if not p.cleared then
			left += 1
		end
	end
	if left == 0 then
		clearSegment(segment, `Cleared by {player.DisplayName}`)
	else
		segment.state = "debris"
		IncidentService.touch(incidentId, debrisText(segment))
	end
end

local function dropDebris(segment: Segment): boolean
	if segment.state ~= "clear" then
		return false
	end
	segment.state = "closed"
	segment.createdAt = now()
	segment.lastProgress = nil
	for i = 1, DEBRIS_PIECES do
		local fraction = (i - 0.5) / DEBRIS_PIECES + rng:NextNumber(-0.08, 0.08)
		local position = pointOn(segment, fraction, rng:NextNumber(-1, 1))
		local branch = Instance.new("Part")
		branch.Name = "Debris"
		branch.Anchored = true
		branch.Size = Vector3.new(1.6, 1.6, math.max(8, segment.width * 0.8))
		branch.CFrame = CFrame.lookAt(position + Vector3.new(0, 1, 0), position + Vector3.new(0, 1, 0) + segment.perp) * CFrame.Angles(0, rng:NextNumber(-0.3, 0.3), 0)
		branch.Color = Color3.fromRGB(95, 65, 40)
		branch.Material = Enum.Material.Wood
		CollectionService:AddTag(branch, "RoadDebris")
		local leaves = Instance.new("Part")
		leaves.Name = "Leaves"
		leaves.Shape = Enum.PartType.Ball
		leaves.Anchored = true
		leaves.CanCollide = false
		leaves.Size = Vector3.new(6, 5, 6)
		leaves.Position = position + Vector3.new(0, 2.5, 0)
		leaves.Color = Color3.fromRGB(55, 105, 45)
		leaves.Material = Enum.Material.Grass
		leaves.Parent = branch
		if i == 2 then
			label(branch, "Debris", Color3.fromRGB(255, 200, 80), 5)
		end
		branch.Parent = folder
		local index = i
		PublicWorksService.makePrompt(branch, "Clear", "Fallen branches", DEBRIS_HOLD, function(player)
			onPiece(player, segment, index)
		end)
		table.insert(segment.pieces, { part = branch, cleared = false })
	end
	openIncident(segment, "road_debris", debrisText(segment))
	return true
end

function RoadService.spawnDebris(): (boolean, string)
	if countState("closed", "debris") >= Weather.MAX_DEBRIS then
		return false, `Already {Weather.MAX_DEBRIS} segments with debris (cap).`
	end
	local segment = randomClear()
	if not segment or not dropDebris(segment) then
		return false, "No free road segment."
	end
	return true, `Debris on {segment.name}.`
end

-- Snow ----------------------------------------------------------------------

local function snowText(segment: Segment): string
	return `Snow on {segment.name}: plow it with the Plow Truck ({segment.coveredCount} of {#segment.covered} slices done).`
end

local function dropSnow(segment: Segment): boolean
	if segment.state ~= "clear" then
		return false
	end
	segment.state = "snow"
	segment.createdAt = now()
	segment.meltAt = nil
	local buckets = math.max(1, math.ceil(segment.length / BUCKET))
	local size = segment.length / buckets
	for i = 1, buckets do
		local center = segment.a + segment.dir * ((i - 0.5) * size) + Vector3.new(0, 0.1, 0)
		local slice = Instance.new("Part")
		slice.Name = "Snow"
		slice.Anchored = true
		slice.CanCollide = false
		slice.CanQuery = false
		slice.CanTouch = false
		slice.Size = Vector3.new(segment.width, 0.2, size)
		slice.CFrame = CFrame.lookAt(center, center + segment.dir)
		slice.Color = Color3.fromRGB(245, 248, 255)
		slice.Material = Enum.Material.Snow
		slice.Parent = folder
		table.insert(segment.slices, slice)
		table.insert(segment.covered, false)
	end
	segment.coveredCount = 0
	openIncident(segment, "road_snow", snowText(segment))
	return true
end

function RoadService.applySnow(count: number): (boolean, string)
	local made = 0
	for _ = 1, count do
		if countState("snow") >= Weather.MAX_SNOW then
			break
		end
		local segment = randomClear()
		if segment and dropSnow(segment) then
			made += 1
		end
	end
	if made == 0 then
		return false, `No snow added (cap {Weather.MAX_SNOW} or no free segment).`
	end
	return true, `Snow on {made} road segment(s).`
end

local function plowedBy(segment: Segment, player: Player)
	local incidentId = segment.incidentId
	if incidentId then
		PublicWorksService.payTask(player, incidentId, "plow", Economy.PUBLICWORKS_PAY.plow)
	end
	clearSegment(segment, `Plowed by {player.DisplayName}`)
end

local function plowTick()
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if not model:IsA("Model") or model:GetAttribute("VehicleId") ~= "PlowTruck" or not model.PrimaryPart then
			continue
		end
		local seat = model:FindFirstChild("DriverSeat")
		local occupant = if seat and seat:IsA("VehicleSeat") then seat.Occupant else nil
		local driver = if occupant then Players:GetPlayerFromCharacter(occupant.Parent) else nil
		if not driver or not PublicWorksService.isWorker(driver) then
			continue
		end
		local position = model.PrimaryPart.Position
		for _, segment in segments do
			if segment.state ~= "snow" then
				continue
			end
			local rel = flat(position - segment.a)
			local t = rel:Dot(segment.dir)
			local lateral = (rel - segment.dir * t).Magnitude
			if t < -10 or t > segment.length + 10 or lateral > segment.width / 2 + 6 then
				segment.lastT[model] = nil
				continue
			end
			local last = segment.lastT[model]
			local from = if last and math.abs(t - last) <= PLOW_MAX_GAP then math.min(last, t) else t
			local to = if last and math.abs(t - last) <= PLOW_MAX_GAP then math.max(last, t) else t
			segment.lastT[model] = t
			local buckets = #segment.covered
			local first = math.clamp(math.floor(from / (segment.length / buckets)) + 1, 1, buckets)
			local last_ = math.clamp(math.floor(to / (segment.length / buckets)) + 1, 1, buckets)
			for i = first, last_ do
				if not segment.covered[i] then
					segment.covered[i] = true
					segment.coveredCount += 1
					local slice = segment.slices[i]
					if slice then
						slice:Destroy()
						segment.slices[i] = nil
					end
				end
			end
			segment.lastProgress = now()
			if segment.coveredCount >= math.ceil(buckets * PLOW_COVERAGE) then
				plowedBy(segment, driver)
			elseif segment.incidentId and assignWorker(driver, segment.incidentId) then
				IncidentService.touch(segment.incidentId, snowText(segment))
			end
		end
	end
end

-- Snowy slices slow cars down (SpeedScale model attribute, read by VehicleController)
local function slowTick()
	local snowy: { Segment } = {}
	for _, segment in segments do
		if segment.state == "snow" then
			table.insert(snowy, segment)
		end
	end
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if not model:IsA("Model") or not model.PrimaryPart then
			continue
		end
		local onSnow = false
		if model:GetAttribute("VehicleId") ~= "PlowTruck" then
			local position = model.PrimaryPart.Position
			for _, segment in snowy do
				local rel = flat(position - segment.a)
				local t = rel:Dot(segment.dir)
				if t >= 0 and t <= segment.length and (rel - segment.dir * t).Magnitude <= segment.width / 2 then
					local i = math.clamp(math.floor(t / (segment.length / #segment.covered)) + 1, 1, #segment.covered)
					if not segment.covered[i] then
						onSnow = true
						break
					end
				end
			end
		end
		if onSnow then
			slowed[model] = true
			model:SetAttribute("SpeedScale", SNOW_SPEED_SCALE)
		elseif slowed[model] then
			slowed[model] = nil
			model:SetAttribute("SpeedScale", nil)
		end
	end
end

-- Routine upkeep ---------------------------------------------------------------

local function closeRoutine(routine: Routine)
	routine.done = true
	if routine.anchor.Parent then
		routine.anchor:Destroy()
	end
	if routine.segment then
		routine.segment.routineOn = false
	end
	local lamp = routine.lamp
	if lamp and lamp.part.Parent then
		for _, light in lamp.lights do
			light.Enabled = true
		end
		lamp.part.Material = lamp.material
		lamp.part.Color = lamp.color
	end
	local i = table.find(routines, routine)
	if i then
		table.remove(routines, i)
	end
end

local function onRoutineDone(player: Player, routine: Routine)
	if routine.done then
		return
	end
	if not assignWorker(player, routine.incidentId) then
		return
	end
	local kind = routine.kind
	PublicWorksService.payTask(player, routine.incidentId, "task", Economy.PUBLICWORKS_PAY[kind])
	closeRoutine(routine)
	IncidentService.resolve(routine.incidentId, `Fixed by {player.DisplayName}`)
end

local function spawnPothole(): number?
	local segment = randomClear()
	if not segment then
		return nil
	end
	local position = pointOn(segment, rng:NextNumber(0.15, 0.85), rng:NextNumber(-segment.width / 3, segment.width / 3))
	local marker = Instance.new("Part")
	marker.Name = "Pothole"
	marker.Shape = Enum.PartType.Cylinder
	marker.Anchored = true
	marker.CanCollide = false
	marker.Size = Vector3.new(0.2, 5, 5)
	marker.CFrame = CFrame.new(position + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	marker.Color = Color3.fromRGB(18, 18, 20)
	marker.Material = Enum.Material.Asphalt
	CollectionService:AddTag(marker, "Pothole")
	label(marker, "Pothole", Color3.fromRGB(255, 200, 80), 4)
	marker.Parent = folder
	segment.routineOn = true
	local incident = IncidentService.create({
		audience = "publicworks",
		category = "pothole",
		priority = 3,
		text = `Pothole on {segment.name}.`,
		position = position,
		caller = "Road inspection",
		source = "environment",
		origin = "automated",
		lifetime = ROUTINE_LIFETIME,
	})
	local routine: Routine = { kind = "pothole", incidentId = incident.id, anchor = marker, segment = segment, lamp = nil, createdAt = now(), done = false }
	table.insert(routines, routine)
	PublicWorksService.makePrompt(marker, "Fill", "Pothole", POTHOLE_HOLD, function(player)
		onRoutineDone(player, routine)
	end)
	return incident.id
end

local function spawnLamp(): number?
	local options: { BasePart } = {}
	for _, lamp in CollectionService:GetTagged("Streetlight") do
		if lamp:IsA("BasePart") and lamp:IsDescendantOf(workspace) and not PowerService.isOutAt(lamp.Position) then
			local lit = false
			for _, child in lamp:GetChildren() do
				if child:IsA("Light") and child.Enabled then
					lit = true
				end
			end
			if lit and not lamp:GetAttribute("OutForRepair") then
				table.insert(options, lamp)
			end
		end
	end
	if #options == 0 then
		return nil
	end
	local lampPart = options[rng:NextInteger(1, #options)]
	local lights: { Light } = {}
	for _, child in lampPart:GetChildren() do
		if child:IsA("Light") and child.Enabled then
			table.insert(lights, child)
			child.Enabled = false
		end
	end
	local state = { part = lampPart, lights = lights, material = lampPart.Material, color = lampPart.Color }
	if lampPart.Material == Enum.Material.Neon then
		lampPart.Material = Enum.Material.SmoothPlastic
		lampPart.Color = Color3.fromRGB(70, 70, 70)
	end
	lampPart:SetAttribute("OutForRepair", true)
	-- The lamp head is 16 studs up: the worker's prompt sits on a marker at the pole's foot
	local marker = Instance.new("Part")
	marker.Name = "LampService"
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.Transparency = 1
	marker.Size = Vector3.new(2, 2, 2)
	marker.Position = Vector3.new(lampPart.Position.X, 1.5, lampPart.Position.Z)
	label(marker, "Streetlight out", Color3.fromRGB(255, 200, 80), 5)
	marker.Parent = folder
	local district = Districts.districtAt(lampPart.Position)
	local incident = IncidentService.create({
		audience = "publicworks",
		category = "streetlight",
		priority = 3,
		text = `Streetlight out in {if district then district.name else "the county"}.`,
		position = marker.Position,
		caller = "Streetlight monitor",
		source = "environment",
		origin = "automated",
		lifetime = ROUTINE_LIFETIME,
	})
	local routine: Routine = { kind = "streetlight", incidentId = incident.id, anchor = marker, segment = nil, lamp = state, createdAt = now(), done = false }
	table.insert(routines, routine)
	PublicWorksService.makePrompt(marker, "Replace bulb", "Streetlight", LAMP_HOLD, function(player)
		onRoutineDone(player, routine)
	end)
	return incident.id
end

local function spawnRoutine(): number?
	if #routines >= ROUTINE_CAP then
		return nil
	end
	if rng:NextNumber() < 0.4 then
		local id = spawnLamp()
		if id then
			return id
		end
	end
	return spawnPothole() or spawnLamp()
end

-- Public --------------------------------------------------------------------

-- Opens one routine Public Works task (pothole or streetlight) now, ignoring the director cooldown (admin test command)
function RoadService.spawnRoutine(): number?
	return spawnRoutine()
end

function RoadService.weatherWorkOpen(): number
	return countState("closed", "debris", "snow")
end

function RoadService.clearAll()
	for _, segment in segments do
		if segment.state ~= "clear" then
			clearSegment(segment, "Cleared")
		end
	end
end

local function onWeather(kind: Weather.Kind, rolled: boolean)
	local t = now()
	if kind == "snow" then
		for _, segment in segments do
			segment.meltAt = nil
		end
	else
		for _, segment in segments do
			if segment.state == "snow" and not segment.meltAt then
				segment.meltAt = t + Weather.SNOW_MELT_DELAY
			end
		end
	end
	if not rolled then
		return
	end
	local consequence = Weather.consequences[kind]
	if not consequence then
		return
	end
	if consequence.debrisChance > 0 and rng:NextNumber() < consequence.debrisChance then
		RoadService.spawnDebris()
	end
	if consequence.snowSegments > 0 then
		RoadService.applySnow(consequence.snowSegments)
	end
end

local function tick()
	local t = now()
	for _, segment in segments do
		local state = segment.state
		if state == "snow" then
			local melt = segment.meltAt
			if (melt and t >= melt) or t - segment.createdAt >= SNOW_MAX_LIFE then
				clearSegment(segment, if melt and t >= melt then "Snow melted" else "County crews cleared the snow")
			end
		elseif state == "closed" or state == "debris" then
			local last = segment.lastProgress
			if t - segment.createdAt >= DEBRIS_COUNTY_DELAY and (last == nil or t - last >= COUNTY_IDLE) then
				clearSegment(segment, "County crew cleared the debris")
			end
		end
	end
	for i = #routines, 1, -1 do
		local routine = routines[i]
		local incident = IncidentService.get(routine.incidentId)
		if not incident or (incident.status ~= "pending" and incident.status ~= "active") then
			closeRoutine(routine) -- expired or cancelled: the county handled it
		else
			local limit = if next(incident.units) ~= nil then ROUTINE_MAX else ROUTINE_COUNTY_DELAY
			if t - routine.createdAt >= limit then
				closeRoutine(routine)
				IncidentService.resolve(routine.incidentId, "County crew fixed it")
			end
		end
	end
end

function RoadService.start()
	folder = Instance.new("Folder")
	folder.Name = "PublicWorksProps"
	folder.Parent = workspace
	buildSegments()

	WeatherService.onChanged(onWeather)

	PublicWorksService.addTargetProvider(function(player, incident)
		local root = Util.rootOf(player)
		if not root then
			return nil, nil
		end
		local segment = byIncident[incident.id]
		if segment then
			if segment.state == "snow" then
				for i, done in segment.covered do
					if not done then
						return segment.a + segment.dir * ((i - 0.5) * segment.length / #segment.covered), "Snow"
					end
				end
				return segment.mid, "Snow"
			end
			local best: Vector3? = nil
			local bestDistance = math.huge
			for _, piece in segment.pieces do
				local d = (piece.part.Position - root.Position).Magnitude
				if not piece.cleared and d < bestDistance then
					best, bestDistance = piece.part.Position, d
				end
			end
			return best, "Debris"
		end
		for _, routine in routines do
			if routine.incidentId == incident.id then
				return routine.anchor.Position, if routine.kind == "pothole" then "Pothole" else "Streetlight"
			end
		end
		return nil, nil
	end)

	EventDirector.register({
		id = "publicworks_maintenance",
		role = "publicworks",
		cooldown = ROUTINE_COOLDOWN,
		maxConcurrent = ROUTINE_CAP,
		perDutyPlayer = 1,
		idleBeforeSpawn = 0,
		canSpawn = function()
			return #segments > 0 and WeatherService.isCalm() and PowerService.openCount() == 0 and RoadService.weatherWorkOpen() == 0
		end,
		spawn = spawnRoutine,
	})

	task.spawn(function()
		local sinceSlow = 0
		while true do
			task.wait(PLOW_TICK)
			plowTick()
			sinceSlow += PLOW_TICK
			if sinceSlow >= TICK then
				sinceSlow = 0
				tick()
				slowTick()
			end
		end
	end)
end

return RoadService
