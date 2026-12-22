--!strict
-- District power (addendum s4, Phase 4). An abstract grid: each district (shared/Districts) is either up or out.
--
--   Cause:    a heavy-rain roll (Weather.consequences.heavy_rain.outageChance), or admin :outage. At most
--             Weather.MAX_OUTAGES districts are out at once.
--   Effect:   while a district is out, every Streetlight / BuildingLight part inside it goes dark and every
--             TrafficCamera inside it gets Powered = false (TrafficService skips unpowered cameras).
--             Essential facilities keep backup power: lights within ESSENTIAL_RADIUS of a Hospital or
--             EssentialFacility part, a non-civilian team SpawnLocation (police, fire, EMS, SBI, CSHP, OCSO) or a
--             jail BookingZone are left alone. (There are no traffic signals in the county yet.)
--   Repair:   2-3 "UtilityFault" transformers appear in the district. A Public Works worker holds F for FAULT_HOLD
--             seconds at each one (server validated, see PublicWorksService.makePrompt); fixing the last one restores
--             the district. Each fault pays once (Economy.PUBLICWORKS_PAY.fault).
--   Board:    one incident per outage for the "publicworks" audience (origin "automated", source "environment").
--   Fallback: no worker on duty, or nobody accepts or makes progress within ACCEPT_TIMEOUT / WORKER_IDLE seconds:
--             the county crew restores power at a random 6-10 minutes after the outage began. Nothing lasts longer
--             than HARD_MAX. A worker who is making progress holds the county crew off.
--
-- Not a model of real electrical work: the repair is a fictional hold-to-fix.
--
--   Replicated for the look (lit windows, sky glow, streetlights): workspace attribute PowerOut = "id,id" of the districts
--   that are out ("" when none) and PowerBackup = "x,z;x,z" of the backup-power anchors (set with the first outage).
--
--   PowerService.triggerOutage(districtId?) -> ok, message
--   PowerService.restoreAll()                -- admin :clearweather
--   PowerService.openCount() / isOut(districtId) / isOutAt(position)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IncidentService = require(script.Parent.IncidentService)
local PublicWorksService = require(script.Parent.PublicWorksService)
local WeatherService = require(script.Parent.WeatherService)
local Districts = require(ReplicatedStorage.Shared.Districts)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Places = require(ReplicatedStorage.Shared.Places)
local Util = require(ReplicatedStorage.Shared.Util)
local Weather = require(ReplicatedStorage.Shared.Weather)

local FAULT_HOLD = 8
local FAULTS_MIN, FAULTS_MAX = 2, 3
local FAULT_SPACING = 70 -- faults are at least this far apart when the district has the room
local ACCEPT_TIMEOUT = 240 -- nobody took the call in this long: the county crew is on its way
local WORKER_IDLE = 240 -- an accepted outage with no progress for this long counts as unattended
local RESTORE_MIN, RESTORE_MAX = 360, 600 -- county crew restores this long after the outage began
local HARD_MAX = 900
local ESSENTIAL_RADIUS = 70
local INCIDENT_LIFETIME = 1200
local TICK = 2

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

type Fault = { part: Part, fixed: boolean }
type LightState = { part: BasePart, lights: { Light }, material: Enum.Material, color: Color3 }
type Outage = {
	district: Districts.District,
	faults: { Fault },
	incidentId: number,
	startedAt: number,
	total: number, -- county crew restore time, seconds after startedAt
	lastProgress: number?, -- last time a worker accepted or fixed something
	lamps: { LightState },
	cameras: { [BasePart]: unknown },
}

local PowerService = {}

-- Non-crime radio line, once per outage. RadioService is required when needed (not at load) so load order can't loop.
local function announceOutage(d: Districts.District, position: Vector3)
	local ok, RadioService = pcall(function()
		return require(script.Parent.RadioService)
	end)
	if ok then
		RadioService.broadcast("Primary", `Requesting Public Works units for a power outage on {Places.streetLabel(position)} in {d.name}.`, nil)
	end
end

local rng = Random.new()
local outages: { [string]: Outage } = {}
local anchors: { Vector3 }? = nil

local now = Util.now

-- Backup-power anchors (built once: spawn pads and booking zones don't move)
local function essentialAnchors(): { Vector3 }
	local list = anchors
	if list then
		return list
	end
	local built: { Vector3 } = {}
	for _, tagName in { "Hospital", "EssentialFacility" } do
		for _, instance in CollectionService:GetTagged(tagName) do
			if instance:IsA("BasePart") then
				table.insert(built, instance.Position)
			end
		end
	end
	for _, instance in workspace:GetDescendants() do
		local station = instance:IsA("SpawnLocation") and instance.Name ~= "CivilianSpawn"
		local booking = instance:IsA("BasePart") and instance.Name == "BookingZone"
		if (station or booking) and instance:IsA("BasePart") then
			table.insert(built, instance.Position)
		end
	end
	anchors = built
	return built
end

local function hasBackup(position: Vector3): boolean
	for _, anchor in essentialAnchors() do
		if Vector3.new(position.X - anchor.X, 0, position.Z - anchor.Z).Magnitude <= ESSENTIAL_RADIUS then
			return true
		end
	end
	return false
end

-- Tell clients which districts are out and where backup power is, so lit windows and sky glow agree with the lamps
local function publish()
	local ids: { string } = {}
	for id in outages do
		table.insert(ids, id)
	end
	table.sort(ids)
	workspace:SetAttribute("PowerOut", table.concat(ids, ","))
	if workspace:GetAttribute("PowerBackup") == nil then
		local parts: { string } = {}
		for _, anchor in essentialAnchors() do
			table.insert(parts, `{math.floor(anchor.X)},{math.floor(anchor.Z)}`)
		end
		workspace:SetAttribute("PowerBackup", table.concat(parts, ";"))
	end
end

local function lampsIn(district: Districts.District): { LightState }
	local found: { LightState } = {}
	for _, tagName in { "Streetlight", "BuildingLight" } do
		for _, instance in CollectionService:GetTagged(tagName) do
			if not instance:IsA("BasePart") or not instance:IsDescendantOf(workspace) then
				continue
			end
			if not Districts.contains(district, instance.Position) or hasBackup(instance.Position) then
				continue
			end
			local lights: { Light } = {}
			for _, child in instance:GetChildren() do
				if child:IsA("Light") and child.Enabled then -- already off (a routine lamp task): leave it alone
					table.insert(lights, child)
				end
			end
			if #lights > 0 then
				table.insert(found, { part = instance, lights = lights, material = instance.Material, color = instance.Color })
			end
		end
	end
	return found
end

local function setLamps(lamps: { LightState }, on: boolean)
	for _, lamp in lamps do
		if not lamp.part.Parent then
			continue
		end
		for _, light in lamp.lights do
			light.Enabled = on
		end
		if lamp.material == Enum.Material.Neon then
			lamp.part.Material = if on then lamp.material else Enum.Material.SmoothPlastic
			lamp.part.Color = if on then lamp.color else Color3.fromRGB(70, 70, 70)
		end
	end
end

-- Where faults go: next to a street lamp pole when the district has them, else a spot off the district center
local function pickFaultPositions(district: Districts.District, count: number): { Vector3 }
	local candidates: { Vector3 } = {}
	for _, lamp in CollectionService:GetTagged("Streetlight") do
		if lamp:IsA("BasePart") and Districts.contains(district, lamp.Position) then
			table.insert(candidates, Vector3.new(lamp.Position.X + 3, 0, lamp.Position.Z))
		end
	end
	local chosen: { Vector3 } = {}
	for _ = 1, count do
		local best: Vector3? = nil
		for _ = 1, 12 do
			local candidate: Vector3
			if #candidates > 0 then
				candidate = candidates[rng:NextInteger(1, #candidates)]
			else
				local angle = rng:NextNumber(0, math.pi * 2)
				local radius = district.radius * rng:NextNumber(0.2, 0.7)
				candidate = district.center + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			end
			local spaced = true
			for _, other in chosen do
				if (candidate - other).Magnitude < FAULT_SPACING then
					spaced = false
				end
			end
			best = candidate
			if spaced then
				break
			end
		end
		if best then
			table.insert(chosen, best)
		end
	end
	return chosen
end

local function buildFaultPart(position: Vector3, district: Districts.District): Part
	local part = Instance.new("Part")
	part.Name = "UtilityFault"
	part.Anchored = true
	part.Size = Vector3.new(3, 5, 3)
	part.Position = position + Vector3.new(0, 2.5, 0)
	part.Color = Color3.fromRGB(95, 100, 105)
	part.Material = Enum.Material.Metal
	CollectionService:AddTag(part, "UtilityFault")
	part:SetAttribute("DistrictId", district.id)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 190, 70))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.25)
	sparks.Lifetime = NumberRange.new(0.3, 0.6)
	sparks.Speed = NumberRange.new(6, 12)
	sparks.SpreadAngle = Vector2.new(60, 60)
	sparks.Rate = 14
	sparks.Parent = part
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(160, 30)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	gui.MaxDistance = 250
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "Power fault"
	label.TextColor3 = Color3.fromRGB(255, 200, 80)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = part
	part.Parent = workspace
	return part
end

local function remaining(outage: Outage): number
	local n = 0
	for _, fault in outage.faults do
		if not fault.fixed then
			n += 1
		end
	end
	return n
end

local function describe(outage: Outage): string
	return `Power outage in {outage.district.name}: {remaining(outage)} of {#outage.faults} faults left. Fix the transformers.`
end

local function restore(outage: Outage, resolution: string)
	if outages[outage.district.id] ~= outage then
		return
	end
	outages[outage.district.id] = nil
	publish()
	setLamps(outage.lamps, true)
	for camera, previous in outage.cameras do
		if camera.Parent then
			camera:SetAttribute("Powered", if previous == nil then true else previous :: any)
		end
	end
	for _, fault in outage.faults do
		fault.part:Destroy()
	end
	IncidentService.resolve(outage.incidentId, resolution)
	notify:FireAllClients(`Power is back on in {outage.district.name}.`, 5)
end

local function onFault(player: Player, outage: Outage, index: number)
	local fault = outage.faults[index]
	if fault.fixed or outages[outage.district.id] ~= outage then
		return
	end
	local incident = IncidentService.get(outage.incidentId)
	if not incident or (incident.status ~= "pending" and incident.status ~= "active") then
		return
	end
	if not incident.units[player] and not IncidentService.assign(player, outage.incidentId) then
		return
	end
	fault.fixed = true
	outage.lastProgress = now()
	PublicWorksService.payTask(player, outage.incidentId, `fault{index}`, Economy.PUBLICWORKS_PAY.fault)
	fault.part:Destroy()
	if remaining(outage) == 0 then
		restore(outage, `Power restored by {player.DisplayName}`)
	else
		IncidentService.touch(outage.incidentId, describe(outage))
	end
end

function PowerService.openCount(): number
	local n = 0
	for _ in outages do
		n += 1
	end
	return n
end

function PowerService.isOut(districtId: string): boolean
	return outages[districtId] ~= nil
end

function PowerService.isOutAt(position: Vector3): boolean
	local district = Districts.districtAt(position)
	return district ~= nil and outages[district.id] ~= nil
end

function PowerService.triggerOutage(districtId: string?): (boolean, string)
	if PowerService.openCount() >= Weather.MAX_OUTAGES then
		return false, `Already {Weather.MAX_OUTAGES} districts out (cap).`
	end
	local district: Districts.District? = nil
	if districtId then
		district = Districts.byId[districtId]
		if not district then
			return false, "Unknown district."
		end
		if outages[districtId] then
			return false, `{district.name} is already out.`
		end
	else
		local options: { Districts.District } = {}
		for _, candidate in Districts.list do
			if not outages[candidate.id] then
				table.insert(options, candidate)
			end
		end
		if #options == 0 then
			return false, "Every district is already out."
		end
		district = options[rng:NextInteger(1, #options)]
	end
	local d = district :: Districts.District

	local positions = pickFaultPositions(d, rng:NextInteger(FAULTS_MIN, FAULTS_MAX))
	local outage: Outage = {
		district = d,
		faults = {},
		incidentId = 0,
		startedAt = now(),
		total = rng:NextNumber(RESTORE_MIN, RESTORE_MAX),
		lastProgress = nil,
		lamps = lampsIn(d),
		cameras = {},
	}
	for _, position in positions do
		table.insert(outage.faults, { part = buildFaultPart(position, d), fixed = false })
	end
	for i, fault in outage.faults do
		PublicWorksService.makePrompt(fault.part, "Repair", "Power fault", FAULT_HOLD, function(player)
			onFault(player, outage, i)
		end)
	end
	outages[d.id] = outage
	publish()

	setLamps(outage.lamps, false)
	for _, camera in CollectionService:GetTagged("TrafficCamera") do
		if camera:IsA("BasePart") and Districts.contains(d, camera.Position) then
			outage.cameras[camera] = camera:GetAttribute("Powered")
			camera:SetAttribute("Powered", false)
		end
	end

	local incident = IncidentService.create({
		audience = "publicworks",
		category = "power_outage",
		priority = 2,
		text = describe(outage),
		position = outage.faults[1].part.Position,
		caller = "Grid monitor",
		source = "environment",
		origin = "automated",
		lifetime = INCIDENT_LIFETIME,
	})
	outage.incidentId = incident.id
	announceOutage(d, outage.faults[1].part.Position)
	notify:FireAllClients(`Power outage in {d.name}.`, 5)
	return true, `Power out in {d.name} ({#outage.faults} faults).`
end

function PowerService.restoreAll()
	for _, outage in outages do
		restore(outage, "Restored")
	end
end

function PowerService.start()
	workspace:SetAttribute("PowerOut", "")
	WeatherService.onChanged(function(kind, rolled)
		if not rolled then
			return
		end
		local consequence = Weather.consequences[kind]
		if consequence and consequence.outageChance > 0 and rng:NextNumber() < consequence.outageChance then
			PowerService.triggerOutage(nil) -- the cap decides if it happens
		end
	end)

	PublicWorksService.addTargetProvider(function(player, incident)
		if incident.category ~= "power_outage" then
			return nil, nil
		end
		local root = Util.rootOf(player)
		for _, outage in outages do
			if outage.incidentId == incident.id and root then
				local best: Vector3? = nil
				local bestDistance = math.huge
				for _, fault in outage.faults do
					local d = (fault.part.Position - root.Position).Magnitude
					if not fault.fixed and d < bestDistance then
						best, bestDistance = fault.part.Position, d
					end
				end
				return best, "Power fault"
			end
		end
		return nil, nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			local t = now()
			for _, outage in outages do
				local incident = IncidentService.get(outage.incidentId)
				if incident and next(incident.units) ~= nil and outage.lastProgress == nil then
					outage.lastProgress = t -- someone accepted the call
				end
				local last = outage.lastProgress
				local attended = last ~= nil and t - last < WORKER_IDLE
				local elapsed = t - outage.startedAt
				local countyComing = not attended and (PublicWorksService.onDutyCount() == 0 or elapsed >= ACCEPT_TIMEOUT)
				if (countyComing and elapsed >= outage.total) or elapsed >= HARD_MAX then
					restore(outage, "County crew restored power")
				end
			end
		end
	end)
end

return PowerService
