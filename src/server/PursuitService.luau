--!strict
-- Dart-tag pursuit (blueprint 10.2). Fictional tracking dart: no projectile, no physics. An officer
-- driving a patrol car tags the nearest civilian car ahead of them. The car gets a marker that law
-- players can see for a while, so a chase can be followed without a continuous high-speed pursuit.
-- Tags live in memory only; nothing is saved.
--
--   Client -> server:  VehicleTag:FireServer("tag")
--   Server -> law clients only:  TagUpdate:FireClient(player, { { vehicle = Model, expires = number } })
--   Tags are server-side state only. Nothing is stored on the vehicle (attributes replicate to everyone,
--   so a suspect would see they're tagged). The server never sends positions: law clients read the
--   tagged vehicle's position themselves.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DispatchService = require(script.Parent.DispatchService)
local Grounds = require(script.Parent.Grounds)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local TrafficStopService = require(script.Parent.TrafficStopService)
local Util = require(ReplicatedStorage.Shared.Util)

local TAG_SECONDS = 90
local TAG_COOLDOWN = 180
local TAG_RANGE = 120 -- studs from the officer's vehicle
local TAG_AHEAD = 0.5 -- dot(look vector, direction to target) must beat this

local remotes = ReplicatedStorage.Remotes
local vehicleTag = remotes.VehicleTag :: RemoteEvent
local tagUpdate = remotes.TagUpdate :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local PursuitService = {}

type Tag = {
	officer: Player,
	vehicle: Model,
	incidentId: number,
	expires: number,
}

local tags: { [Player]: Tag } = {} -- keyed by officer, one each

local now = Util.now

type TagInfo = { vehicle: Model, expires: number }

local function isTagged(vehicle: Model): boolean
	for _, tag in tags do
		if tag.vehicle == vehicle then
			return true
		end
	end
	return false
end

-- Active tags as law clients see them. Only vehicle + expiry: no officer, incident or position.
local function snapshot(): { TagInfo }
	local list: { TagInfo } = {}
	for _, tag in tags do
		if tag.vehicle.Parent then
			table.insert(list, { vehicle = tag.vehicle, expires = tag.expires })
		end
	end
	return list
end

-- Law players get the list; everyone else gets an empty one (so nothing stale stays on a client
-- that just left law)
local function sendTo(player: Player, list: { TagInfo }?)
	local payload: { TagInfo } = if Util.isLaw(player) then (list or snapshot()) else {}
	tagUpdate:FireClient(player, payload)
end

local function broadcast()
	local list = snapshot()
	for _, player in Players:GetPlayers() do
		if Util.isLaw(player) then
			sendTo(player, list)
		end
	end
end

local function seatOf(vehicle: Model): VehicleSeat?
	return vehicle:FindFirstChildWhichIsA("VehicleSeat", true)
end

local function driverOf(vehicle: Model): Player?
	local seat = seatOf(vehicle)
	local occupant = seat and seat.Occupant
	local character = occupant and occupant.Parent
	return if character then Players:GetPlayerFromCharacter(character) else nil
end

-- The patrol car the officer is driving right now
local function patrolCarOf(officer: Player): Model?
	local character = officer.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if not seat or not seat:IsA("VehicleSeat") or seat.Occupant ~= humanoid then
		return nil
	end
	local model = seat:FindFirstAncestorWhichIsA("Model")
	while model and not CollectionService:HasTag(model, "OCVehicle") do
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	if model and model:GetAttribute("Police") == true then
		return model
	end
	return nil
end

local function findTarget(officer: Player, ownCar: Model): (Model?, Player?)
	local origin = ownCar:GetPivot()
	local look = origin.LookVector
	local bestVehicle: Model? = nil
	local bestDriver: Player? = nil
	local bestDistance = TAG_RANGE
	for _, item in CollectionService:GetTagged("OCVehicle") do
		if item:IsA("Model") and item ~= ownCar and item:IsDescendantOf(workspace) and not isTagged(item) then
			local driver = driverOf(item)
			if driver and driver ~= officer and not Util.isLaw(driver) then
				local offset = item:GetPivot().Position - origin.Position
				local distance = offset.Magnitude
				if distance <= bestDistance and distance > 0 and look:Dot(offset.Unit) > TAG_AHEAD then
					bestDistance = distance
					bestVehicle = item
					bestDriver = driver
				end
			end
		end
	end
	return bestVehicle, bestDriver
end

local function clearTag(tag: Tag)
	if tags[tag.officer] ~= tag then
		return -- already cleared
	end
	tags[tag.officer] = nil
	broadcast()
	if tag.officer.Parent == Players then
		notify:FireClient(tag.officer, "Tag expired.")
	end
end

-- Robbery call about this driver, else the officer's own call, else a fresh pursuit call
local function incidentFor(officer: Player, driver: Player, plate: string, position: Vector3, grounded: boolean): IncidentService.Incident
	local found = IncidentService.findBySubject(driver, "robbery") or IncidentService.assignedTo(officer)
	if found and grounded and found.category == "pursuit" and found.subject == driver then
		found.grounded = true -- a reused pursuit call for this driver, now with real grounds
	end
	local incident: IncidentService.Incident = found or DispatchService.open({
		audience = "police",
		category = "pursuit",
		priority = 2,
		text = `Pursuit: {plate}`,
		position = position,
		caller = officer.Name,
		subject = driver,
		grounded = grounded, -- server only: Grounds counts a pursuit only if the officer had grounds when it opened
		origin = "officer",
	})
	IncidentService.assign(officer, incident.id)
	return incident
end

-- Real grounds on this driver before the tag: detention grounds (stop, observed violation, incident, wanted + known identity),
-- a grounded stop they fled, or a live robbery call naming them
local function hadGrounds(officer: Player, driver: Player): boolean
	if Grounds.forDetention(officer, driver) or TrafficStopService.fledGroundedStop(officer, driver) then
		return true
	end
	return IncidentService.findBySubject(driver, "robbery") ~= nil
end

local function onTag(officer: Player)
	if not Util.isLaw(officer) or tags[officer] then
		return
	end
	local car = patrolCarOf(officer)
	if not car then
		notify:FireClient(officer, "Get in the driver seat of a patrol car to tag.")
		return
	end
	local vehicle, driver = findTarget(officer, car)
	if not vehicle or not driver then
		notify:FireClient(officer, "No car to tag. Line up a civilian car ahead of you.")
		return
	end
	local ok, left = RateLimit.cooldown(officer, "VehicleTag", TAG_COOLDOWN)
	if not ok then
		notify:FireClient(officer, `Tag recharging. {math.ceil(left)}s left.`)
		return
	end

	local plate = vehicle:GetAttribute("Plate")
	local plateText = if typeof(plate) == "string" and plate ~= "" then plate else "NO PLATE"
	-- Tagging is free, but the call only counts as grounds if the officer already had them. Same feedback either way.
	local grounded = hadGrounds(officer, driver)
	local incident = incidentFor(officer, driver, plateText, vehicle:GetPivot().Position, grounded)

	local tag: Tag = {
		officer = officer,
		vehicle = vehicle,
		incidentId = incident.id,
		expires = now() + TAG_SECONDS,
	}
	tags[officer] = tag
	broadcast()
	notify:FireClient(officer, `Tag placed on {plateText}. Tracking {TAG_SECONDS}s.`, 5)
end

function PursuitService.start()
	vehicleTag.OnServerEvent:Connect(function(player: Player, action: unknown)
		if not RateLimit.allow(player, "VehicleTag", 2) then
			return
		end
		if action == "tag" then
			onTag(player)
		end
	end)

	-- A player who becomes law gets the current tags; one who leaves law gets an empty list
	local function watchTeam(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			sendTo(player)
		end)
	end
	Players.PlayerAdded:Connect(watchTeam)
	for _, player in Players:GetPlayers() do
		watchTeam(player)
	end

	IncidentService.onResolved(function(incident)
		for _, tag in tags do
			if tag.incidentId == incident.id then
				clearTag(tag)
			end
		end
	end)

	-- Expiry, destroyed vehicles, cancelled incidents (cancel doesn't fire onResolved), team switches
	task.spawn(function()
		local sinceResend = 0
		while true do
			task.wait(1)
			-- Resend now and then: a tagged car that wasn't streamed in arrives as nil the first time
			sinceResend += 1
			if sinceResend >= 5 and next(tags) ~= nil then
				sinceResend = 0
				broadcast()
			end
			local t = now()
			for _, tag in tags do
				local incident = IncidentService.get(tag.incidentId)
				local incidentOpen = incident ~= nil and incident.status ~= "resolved" and incident.status ~= "cancelled"
				if t >= tag.expires or not tag.vehicle:IsDescendantOf(workspace) or not incidentOpen
					or not Util.isLaw(tag.officer) then
					clearTag(tag)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		local tag = tags[player]
		if tag then
			clearTag(tag)
		end
	end)
end

return PursuitService
