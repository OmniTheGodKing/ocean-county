--!strict
-- Traffic enforcement (Addendum v1 s7-8). Server-side only, nothing here replicates.
-- A sampler measures every occupied car's horizontal speed (position delta) a couple of times a second
-- and feeds three independent systems:
--   1. Officer observation: an on-duty law player within OBSERVE_RANGE with a clear sight line to a
--      speeding non-law driver gets an Authorization grant (scope "traffic_stop", source "observed_speeding",
--      OBSERVE_WINDOW seconds) on that driver, plus a private toast. TrafficStopService reads the grant.
--      Red lights work the same way (source "observed_red_light"): a non-law car that crosses a "SignalStopLine"
--      zone at more than RED_LIGHT_MIN_SPEED while SignalService says that approach is solid red (flashing during an
--      outage never counts; cars with lights or siren on are exempt). No red-light cameras.
--   2. Traffic cameras (parts tagged "TrafficCamera", optional attributes Limit, Radius, Powered): a personal
--      car with a record that speeds past one gets a mailed camera citation on the CAR (owner is notified,
--      the driver is not charged). Agency/job cars have no record and are skipped; so is any car with lights
--      or siren on.
--   3. Suspended registration: law players in their own patrol car get a private "ALPR" toast for suspended
--      cars within ALPR_RANGE, and we remember who last drove a suspended car (for the booking charge).
-- Limits: Traffic.DEFAULT_LIMIT, or a part tagged "SpeedZone" with a numeric "Limit" attribute (studs/s).
--
--   TrafficService.droveSuspendedRecently(player) -> boolean   (JailService: validates the booking charge)
--   TrafficService.toggleDebug(admin)            -> boolean   (admin ":speed": speed vs limit toast every 2s)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authorization = require(script.Parent.Authorization)
local BoloService = require(script.Parent.BoloService)
local SignalService = require(script.Parent.SignalService)
local Roles = require(ReplicatedStorage.Shared.Roles)
local Traffic = require(ReplicatedStorage.Shared.Traffic)
local Util = require(ReplicatedStorage.Shared.Util)
local InstanceMap = require(ReplicatedStorage.Shared.InstanceMap)
local VehicleRecords = require(script.Parent.VehicleRecords)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local DEBUG_TOAST_SECONDS = 2
local MAX_PLAUSIBLE_SPEED = 400 -- a bigger jump than this is a teleport/respawn, not driving
local MAX_OBSERVATIONS = 100

type Observation = { officer: string, plate: string, kind: string, speed: number, at: number }

local TrafficService = {}

local lastSample: { [Model]: { position: Vector3, clock: number } } = {}
local observations: { Observation } = {} -- audit trail, bounded
local observeToast: { [Player]: { [Model]: number } } = {}
local redLightToast: { [Player]: { [Model]: number } } = {}
local alprToast:{ [Player]: { [Model]: number } } = {}
local boloToast: { [Player]: { [Model]: number } } = {}
local cameraHits: { [Model]: { [BasePart]: number } } = InstanceMap() :: any
local lastSuspendedDrive: { [Player]: number } = {}
local debugUntil: { [Player]: number } = {} -- admin id -> next toast time (presence = enabled)

local now = Util.now

local function driverOf(vehicle: Model): Player?
	local seat = vehicle:FindFirstChildWhichIsA("VehicleSeat", true)
	local occupant = seat and seat.Occupant
	local character = occupant and occupant.Parent
	return if character then Players:GetPlayerFromCharacter(character) else nil
end

local function plateOf(vehicle: Model): string
	local plate = vehicle:GetAttribute("Plate")
	return if typeof(plate) == "string" and plate ~= "" then plate else "NO PLATE"
end

local function limitAt(position: Vector3): number
	local best: number? = nil
	for _, zone in CollectionService:GetTagged("SpeedZone") do
		local limit = zone:GetAttribute("Limit")
		if zone:IsA("BasePart") and typeof(limit) == "number" then
			local local3 = zone.CFrame:PointToObjectSpace(position)
			if math.abs(local3.X) <= zone.Size.X / 2 and math.abs(local3.Z) <= zone.Size.Z / 2 then
				if not best or limit < best then
					best = limit
				end
			end
		end
	end
	return best or Traffic.DEFAULT_LIMIT
end

local function rememberToast(map: { [Player]: { [Model]: number } }, officer: Player, vehicle: Model, cooldown: number): boolean
	local t = now()
	local byVehicle = map[officer]
	if not byVehicle then
		byVehicle = {}
		map[officer] = byVehicle
	end
	local last = byVehicle[vehicle]
	if last and t - last < cooldown then
		return false
	end
	byVehicle[vehicle] = t
	return true
end

-- Officer observation ---------------------------------------------------------------

local function sightParams(): RaycastParams
	local ignore: { Instance } = {}
	for _, vehicle in CollectionService:GetTagged("OCVehicle") do
		table.insert(ignore, vehicle)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

local function canSee(officer: Player, target: Vector3, params: RaycastParams): boolean
	local character = officer.Character
	local head = character and character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return false
	end
	local origin = head.Position
	if (target - origin).Magnitude > Traffic.OBSERVE_RANGE then
		return false
	end
	return workspace:Raycast(origin, target - origin, params) == nil
end

-- Shared by every observed violation. kind: "speeding" | "red_light"; source: the Authorization source; message: the officer's toast.
local function observe(vehicle: Model, driver: Player, kind: string, source: string, speed: number, message: string, officers: { Player }, params: RaycastParams)
	local target = vehicle:GetPivot().Position + Vector3.new(0, 2, 0)
	for _, officer in officers do
		if officer == driver or officer:GetAttribute("Cuffed") then
			continue
		end
		if not canSee(officer, target, params) then
			continue
		end
		-- Refreshes the window while the violation continues; a new driver gets their own grant
		Authorization.grant(officer, driver, "traffic_stop", source, now() + Traffic.OBSERVE_WINDOW)
		local toasts = if kind == "red_light" then redLightToast else observeToast
		if rememberToast(toasts, officer, vehicle, Traffic.OBSERVE_TOAST_COOLDOWN) then
			table.insert(observations, { officer = officer.Name, plate = plateOf(vehicle), kind = kind, speed = speed, at = now() })
			if #observations > MAX_OBSERVATIONS then
				table.remove(observations, 1)
			end
			notify:FireClient(officer, message, 5)
		end
	end
end

-- Red lights --------------------------------------------------------------------------------

-- True if the car's path since the last sample crossed a stop line (part tagged "SignalStopLine", LookVector = travel
-- direction, X = lateral width) in the travel direction while that approach had been solid red for RED_GRACE seconds.
-- Flashing (power out) never counts. The crossing point is interpolated between the two samples.
local function ranRedLight(from: Vector3, to: Vector3): boolean
	for _, zone in CollectionService:GetTagged("SignalStopLine") do
		if not zone:IsA("BasePart") or (zone.Position - to).Magnitude > 250 or not zone:IsDescendantOf(workspace) then
			continue -- distance prefilter: one sample step is at most ~200 studs
		end
		local id, axis = zone:GetAttribute("IntersectionId"), zone:GetAttribute("Axis")
		if typeof(id) ~= "string" or typeof(axis) ~= "string" or SignalService.redFor(id, axis) < Traffic.RED_GRACE then
			continue
		end
		local a = zone.CFrame:PointToObjectSpace(from)
		local b = zone.CFrame:PointToObjectSpace(to)
		-- Local -Z is the travel direction: the car must go from the approach side (z > 0) to past the line (z <= 0)
		if a.Z > 0 and b.Z <= 0 then
			local t = a.Z / (a.Z - b.Z)
			local crossing = a:Lerp(b, t)
			if math.abs(crossing.X) <= zone.Size.X / 2 and math.abs(crossing.Y) <= zone.Size.Y then
				return true
			end
		end
	end
	return false
end

-- Cameras -------------------------------------------------------------------------------

local function checkCameras(vehicle: Model, speed: number, position: Vector3)
	if vehicle:GetAttribute("Police") == true or vehicle:GetAttribute("Lights") == true or vehicle:GetAttribute("Siren") == true then
		return
	end
	local record = VehicleRecords.recordOf(vehicle)
	if not record then
		return -- agency and job cars have no record
	end
	for _, camera in CollectionService:GetTagged("TrafficCamera") do
		if not camera:IsA("BasePart") or camera:GetAttribute("Powered") == false or not camera:IsDescendantOf(workspace) then
			continue
		end
		local radius = camera:GetAttribute("Radius")
		local range = if typeof(radius) == "number" then radius else Traffic.CAMERA_RADIUS
		local delta = camera.Position - position
		if Vector3.new(delta.X, 0, delta.Z).Magnitude > range then
			continue
		end
		local override = camera:GetAttribute("Limit")
		local limit = if typeof(override) == "number" then override else limitAt(camera.Position)
		if not Traffic.speeding(speed, limit) then
			continue
		end
		local hits = cameraHits[vehicle]
		if not hits then
			hits = {}
			cameraHits[vehicle] = hits
		end
		local last = hits[camera]
		if last and now() - last < Traffic.CAMERA_COOLDOWN then
			continue
		end
		hits[camera] = now()
		VehicleRecords.addCitation(vehicle, { kind = "camera_speeding", fine = Traffic.CAMERA_FINE, mailed = true, at = os.time() })
	end
end

-- Suspended registration ------------------------------------------------------------------

-- Private pings for law players sitting in their own patrol car. Nothing is replicated.
local function alprPass(officers: { Player })
	for _, officer in officers do
		local character = officer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local seat = humanoid and humanoid.SeatPart
		local own = seat and seat.Parent
		if not own or not own:IsA("Model") or own:GetAttribute("Police") ~= true then
			continue
		end
		local origin = own:GetPivot().Position
		for _, vehicle in CollectionService:GetTagged("OCVehicle") do
			if vehicle ~= own and vehicle:IsA("Model") and vehicle:IsDescendantOf(workspace)
				and (vehicle:GetPivot().Position - origin).Magnitude <= Traffic.ALPR_RANGE
				and VehicleRecords.isWantedVehicle(vehicle)
				and rememberToast(alprToast, officer, vehicle, Traffic.ALPR_COOLDOWN) then
				notify:FireClient(officer, `Plate {plateOf(vehicle)}: registration suspended`, 6)
			end
			-- Plate BOLO: about the vehicle only, says nothing about whoever is driving it
			if vehicle ~= own and vehicle:IsA("Model") and vehicle:IsDescendantOf(workspace)
				and (vehicle:GetPivot().Position - origin).Magnitude <= Traffic.ALPR_RANGE then
				local plate = vehicle:GetAttribute("Plate")
				if typeof(plate) == "string" and BoloService.forPlate(string.upper(plate)) ~= nil
					and rememberToast(boloToast, officer, vehicle, Traffic.ALPR_COOLDOWN) then
					notify:FireClient(officer, `Plate {plate}: BOLO on this vehicle. Check the MDT.`, 6)
				end
			end
		end
	end
end

-- True if this player drove a suspended-registration car in the last SUSPENDED_DRIVE_WINDOW seconds
function TrafficService.droveSuspendedRecently(player: Player): boolean
	local at = lastSuspendedDrive[player]
	return at ~= nil and now() - at <= Traffic.SUSPENDED_DRIVE_WINDOW
end

function TrafficService.toggleDebug(admin: Player): boolean
	if debugUntil[admin] then
		debugUntil[admin] = nil
		return false
	end
	debugUntil[admin] = 0
	return true
end

-- Sampler ---------------------------------------------------------------------------------

local function sample()
	local clock = os.clock()
	local officers = Roles.onDuty("police")
	local params = if #officers > 0 then sightParams() else nil
	local seen: { [Model]: boolean } = {}

	for _, item in CollectionService:GetTagged("OCVehicle") do
		if not item:IsA("Model") or not item:IsDescendantOf(workspace) then
			continue
		end
		local vehicle = item
		local driver = driverOf(vehicle)
		if not driver then
			lastSample[vehicle] = nil
			continue
		end
		seen[vehicle] = true
		local position = vehicle:GetPivot().Position
		local previous = lastSample[vehicle]
		lastSample[vehicle] = { position = position, clock = clock }
		if not previous or clock <= previous.clock then
			continue
		end
		local delta = position - previous.position
		local speed = Vector3.new(delta.X, 0, delta.Z).Magnitude / (clock - previous.clock)
		if speed > MAX_PLAUSIBLE_SPEED then
			continue
		end
		local limit = limitAt(position)

		if debugUntil[driver] and now() >= (debugUntil[driver] :: number) then
			debugUntil[driver] = now() + DEBUG_TOAST_SECONDS
			notify:FireClient(driver, `Speed {math.floor(Traffic.toMph(speed) + 0.5)} mph / limit {Traffic.limitMph(limit)} mph`, 2)
		end

		if vehicle:GetAttribute("Police") == true then
			continue -- agency cars: no observation, no cameras
		end
		if VehicleRecords.isWantedVehicle(vehicle) then
			lastSuspendedDrive[driver] = now()
		end
		-- Red light: officer-observed only (no red-light cameras yet). Cars with lights or siren on are exempt.
		if params and speed > Traffic.RED_LIGHT_MIN_SPEED and not Util.isLaw(driver)
			and vehicle:GetAttribute("Lights") ~= true and vehicle:GetAttribute("Siren") ~= true
			and ranRedLight(previous.position, position) then
			observe(vehicle, driver, "red_light", "observed_red_light", speed, `Observed: {plateOf(vehicle)} ran a red light`, officers, params)
		end
		if Traffic.speeding(speed, limit) then
			if params and not Util.isLaw(driver) then
				observe(vehicle, driver, "speeding", "observed_speeding", speed, `Observed: {plateOf(vehicle)} {math.floor(Traffic.toMph(speed) + 0.5)} mph in a {Traffic.limitMph(limit)}`, officers, params)
			end
			checkCameras(vehicle, speed, position)
		end
	end

	for vehicle in lastSample do
		if not seen[vehicle] then
			lastSample[vehicle] = nil
		end
	end
	alprPass(officers)
end

function TrafficService.start()
	task.spawn(function()
		while true do
			task.wait(Traffic.SAMPLE_SECONDS)
			local ok, err = pcall(function()
				sample()
			end)
			if not ok then
				warn(`[TrafficService] sample failed: {err}`)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		observeToast[player] = nil
		alprToast[player] = nil
		redLightToast[player] = nil
		boloToast[player] = nil
		lastSuspendedDrive[player] = nil
		debugUntil[player] = nil
	end)
end

return TrafficService
