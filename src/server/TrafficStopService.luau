--!strict
-- Traffic stops (blueprint 10.1). An officer pulls over a civilian driver, writes tickets with
-- the normal ticket tool (T), then closes the stop as a warning, citation, assistance or closure.
-- Active stops live in memory only; finished stops are saved to the driver's profile.
--
--   Client -> server:  TrafficStop:FireServer("start") / ("resolve", "warning"|"citation"|"assist"|"close")
--   Server -> client:  TrafficStop:FireClient(p, "state", { ref, role, other, plate, reason }) or ("state", nil)
-- K only SIGNALS a pull-over, always, at the officer's discretion (nearest civilian driver). Whether the stop is
-- GROUNDED is decided here on the server: an observed-violation grant ("traffic_stop", 120s) or a suspended /
-- wanted vehicle. Ungrounded stops are voluntary contact: warn/assist/close only, no compulsory ID, no citation
-- ("No grounds for enforcement on this stop."), and driving off is not a crime. The driver never sees the grounds.
-- Tickets written during a stop go on the driver's personal record (CrimeService), never on the car (cameras
-- are separate, see TrafficService).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authorization = require(script.Parent.Authorization)
local CrimeService = require(script.Parent.CrimeService)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local Grounds = require(script.Parent.Grounds)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local TowService = require(script.Parent.TowService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)
local VehicleRecords = require(script.Parent.VehicleRecords)
local VehicleService = require(script.Parent.VehicleService)

local START_RANGE = 80 -- vehicle must be this close to the officer
local FLEE_DISTANCE = 300
local FLEE_SECONDS = 20
local MAX_STOP_SECONDS = 600
local START_COOLDOWN = 10
local DEFAULT_REASON = "Traffic violation"

local remotes = ReplicatedStorage.Remotes
local trafficStop = remotes.TrafficStop :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local TrafficStopService = {}

type Stop = {
	officer: Player,
	driver: Player,
	vehicle: Model,
	plate: string,
	incidentId: number,
	ref: string,
	reason: string,
	grounded: boolean, -- server-side only; enforcement (citation, compulsory ID, flee penalty) needs it
	groundsReason: string, -- shown to the officer only
	started: number,
	citations: { string },
	farSince: number?, -- when the driver first got beyond FLEE_DISTANCE (continuous)
}

local stops: { [Player]: Stop } = {} -- keyed by officer
local byDriver: { [Player]: Stop } = {}
local fled: { [Player]: { [Player]: boolean } } = {} -- officer -> drivers who fled that officer's grounded stop

local now = Util.now

local KINDS: { [string]: { label: string, resolution: string } } = {
	warning = { label = "Warning", resolution = "Warning" },
	citation = { label = "Citation", resolution = "Citation" },
	assist = { label = "Assistance", resolution = "Assistance" },
	close = { label = "Closed", resolution = "Closure" },
	impound = { label = "Impound ordered", resolution = "Impound" }, -- grounded stops only
}

local function sendState(stop: Stop, clear: boolean)
	for _, p in { stop.officer, stop.driver } do
		if p.Parent == Players then
			if clear then
				trafficStop:FireClient(p, "state", nil)
			else
				trafficStop:FireClient(p, "state", {
					grounds = if p == stop.officer then stop.groundsReason else nil, -- officer's own view only
					ref = stop.ref,
					role = if p == stop.officer then "officer" else "driver",
					other = if p == stop.officer then stop.driver.DisplayName else stop.officer.DisplayName,
					plate = stop.plate,
					reason = stop.reason,
				})
			end
		end
	end
end

local function driverOf(vehicle: Model): Player?
	local seat = vehicle:FindFirstChildWhichIsA("VehicleSeat", true)
	local occupant = seat and seat.Occupant
	local character = occupant and occupant.Parent
	return if character then Players:GetPlayerFromCharacter(character) else nil
end

-- Why this stop is legally grounded (Addendum v1 s7), or nil for a voluntary contact. Server-side only;
-- the text goes to the officer, never the driver.
local function groundsFor(officer: Player, vehicle: Model, driver: Player): string?
	if Authorization.has(officer, driver, "traffic_stop") then
		return "observed speeding"
	end
	if VehicleRecords.isWantedVehicle(vehicle) then
		return "suspended registration"
	end
	return nil
end

-- Nearest civilian driver in range. Signaling a pull-over is always at the officer's discretion.
local function findTarget(officer: Player): (Model?, Player?)
	local root = Util.rootOf(officer)
	if not root then
		return nil, nil
	end
	local bestVehicle: Model? = nil
	local bestDriver: Player? = nil
	local bestDistance = START_RANGE
	for _, item in CollectionService:GetTagged("OCVehicle") do
		if item:IsA("Model") and item:IsDescendantOf(workspace) then
			local driver = driverOf(item)
			if driver and driver ~= officer and not Util.isLaw(driver) and not driver:GetAttribute("Cuffed") and not byDriver[driver] then
				local distance = (item:GetPivot().Position - root.Position).Magnitude
				if distance <= bestDistance then
					bestDistance = distance
					bestVehicle = item
					bestDriver = driver
				end
			end
		end
	end
	return bestVehicle, bestDriver
end

-- Ends a stop. `how` is what the record and incident say; cancelled stops are not counted.
local function finish(stop: Stop, resolution: string, cancelled: boolean, save: boolean)
	if stops[stop.officer] ~= stop then
		return -- already finished
	end
	stops[stop.officer] = nil
	byDriver[stop.driver] = nil
	Authorization.revoke(stop.officer, stop.driver, "identity", "traffic_stop")
	if save and stop.driver.Parent == Players then
		DataService.addStop(stop.driver, {
			t = os.time(),
			ref = stop.ref,
			officer = stop.officer.Name,
			reason = stop.reason,
			resolution = resolution,
			citations = stop.citations,
		})
	end
	IncidentService.resolve(stop.incidentId, `{resolution}: {stop.reason}`, cancelled)
	sendState(stop, true)
end

local function onStart(officer: Player)
	if not Util.isLaw(officer) or stops[officer] then
		return
	end
	local ok, left = RateLimit.cooldown(officer, "TrafficStopStart", START_COOLDOWN)
	if not ok then
		notify:FireClient(officer, `Wait {math.ceil(left)}s before another stop.`)
		return
	end
	-- Fixed text: the driver sees it and it is saved on their record, so client text is never used here
	local reason = DEFAULT_REASON

	local vehicle, driver = findTarget(officer)
	if not vehicle or not driver then
		notify:FireClient(officer, "No driver to stop nearby. Get behind a civilian car.")
		return
	end
	local groundsReason = groundsFor(officer, vehicle, driver)
	local grounded = groundsReason ~= nil
	local plate = vehicle:GetAttribute("Plate")
	local plateText = if typeof(plate) == "string" and plate ~= "" then plate else "NO PLATE"

	local incident = DispatchService.open({
		audience = "police",
		category = "traffic_stop",
		priority = 3,
		text = `Traffic stop: {plateText}`,
		position = vehicle:GetPivot().Position,
		caller = officer.Name,
		subject = driver,
		origin = "officer",
	})
	DataService.noteDutyAction(officer)
	IncidentService.assign(officer, incident.id)
	IncidentService.setStatus(officer, "onscene")

	local stop: Stop = {
		officer = officer,
		driver = driver,
		vehicle = vehicle,
		plate = plateText,
		incidentId = incident.id,
		ref = incident.ref,
		reason = reason,
		grounded = grounded,
		groundsReason = groundsReason or "voluntary contact",
		started = now(),
		citations = {},
		farSince = nil,
	}
	stops[officer] = stop
	byDriver[driver] = stop
	if grounded then
		Authorization.grant(officer, driver, "identity", "traffic_stop", nil) -- until the stop ends
		Authorization.revoke(officer, driver, "traffic_stop", "observed_speeding") -- the stop now holds the grounds
		Authorization.revoke(officer, driver, "traffic_stop", "observed_red_light")
	end
	notify:FireClient(driver, `Officer {officer.DisplayName} is signaling you to pull over.`, 5)
	if grounded then
		notify:FireClient(officer, `Stopped {driver.DisplayName} ({plateText}). Grounds: {stop.groundsReason}. Write a ticket with T, then pick a resolution.`, 5)
	else
		notify:FireClient(officer, `Signaled {driver.DisplayName} ({plateText}). No grounds: voluntary contact. Warn, assist or close only.`, 5)
	end
	sendState(stop, false)
end

local function onResolve(officer: Player, kind: unknown)
	local stop = stops[officer]
	if not stop or typeof(kind) ~= "string" then
		return
	end
	local info = KINDS[kind]
	if not info then
		return
	end
	if kind == "citation" and not stop.grounded then
		notify:FireClient(officer, "No grounds for enforcement on this stop.")
		return
	end
	if kind == "citation" and #stop.citations == 0 then
		notify:FireClient(officer, "Write a ticket first (T).")
		return
	end
	if kind == "impound" then
		-- Only a grounded stop can end in an impound; the tow contract itself is validated by TowService
		if not stop.grounded then
			notify:FireClient(officer, "No grounds to impound this vehicle.")
			return
		end
		local ok, text = TowService.orderImpound(officer, stop.vehicle, true)
		if not ok then
			notify:FireClient(officer, text)
			return
		end
	end
	local driver = stop.driver
	finish(stop, info.resolution, false, stop.grounded) -- voluntary contacts leave no record on the driver
	ProgressionService.recordStat(officer, nil, "traffic_stops") -- service stat only
	notify:FireClient(officer, `Stop {stop.ref} closed: {info.label}.`)
	if driver.Parent == Players then
		notify:FireClient(driver, `Traffic stop {stop.ref} ended: {info.label}.`)
	end
end

local function checkStop(stop: Stop)
	local officer, driver = stop.officer, stop.driver
	-- Either side leaving, the car going away, or a team switch (officer off duty, driver joins law) ends it
	if officer.Parent ~= Players or driver.Parent ~= Players or not stop.vehicle:IsDescendantOf(workspace)
		or not Util.isLaw(officer) or Util.isLaw(driver) then
		finish(stop, "Closure", true, false)
		return
	end
	if now() - stop.started > MAX_STOP_SECONDS then
		finish(stop, "Closure", false, stop.grounded)
		notify:FireClient(officer, `Stop {stop.ref} timed out.`)
		notify:FireClient(driver, `Traffic stop {stop.ref} ended.`)
		return
	end
	local a, b = Util.rootOf(officer), Util.rootOf(driver)
	if a and b and (a.Position - b.Position).Magnitude > FLEE_DISTANCE then
		local since = stop.farSince
		if not since then
			stop.farSince = now()
		elseif now() - since >= FLEE_SECONDS then
			if stop.grounded then
				CrimeService.makeWanted(driver, "Failure to stop", 1)
				local list = fled[officer] or {}
				fled[officer] = list
				list[driver] = true
				finish(stop, "Fled", false, true)
				notify:FireClient(officer, `{driver.DisplayName} fled the stop.`)
				notify:FireClient(driver, "You fled a traffic stop. You're wanted.")
			else
				-- Voluntary contact: leaving is allowed, no wanted level, no charge, no record
				finish(stop, "Voluntary contact ended", true, false)
				notify:FireClient(officer, "Driver left (voluntary contact).")
			end
		end
	else
		stop.farSince = nil
	end
end

-- True while this driver, who fled this officer's grounded stop, is still wanted for it (server only, grounds for a pursuit tag)
function TrafficStopService.fledGroundedStop(officer: Player, driver: Player): boolean
	local list = fled[officer]
	return list ~= nil and list[driver] == true and CrimeService.isWanted(driver)
end

function TrafficStopService.start()
	trafficStop.OnServerEvent:Connect(function(player: Player, action: unknown, arg: unknown)
		if not RateLimit.allow(player, "TrafficStop", 4) then
			return
		end
		if action == "start" then
			onStart(player)
		elseif action == "resolve" then
			onResolve(player, arg)
		end
	end)

	-- The stopped driver can't swap the car away, and neither can its owner if it was lent out
	VehicleService.heldByStop = function(player: Player): boolean
		if byDriver[player] then
			return true
		end
		local car = VehicleService.ownedBy(player)
		for _, stop in stops do
			if car and stop.vehicle == car then
				return true
			end
		end
		return false
	end

	CrimeService.setCiteGate(function(officer, target)
		-- Tickets need grounds: a grounded stop with that driver, a live observed-violation grant, or detention grounds
		local stop = stops[officer]
		if stop and stop.driver == target and stop.grounded then
			return true
		end
		return Authorization.has(officer, target, "traffic_stop") or (Grounds.forDetention(officer, target))
	end)

	CrimeService.onCited(function(officer, target, citationId, _violation)
		DataService.noteDutyAction(officer) -- a citation written is a validated duty action
		local stop = stops[officer]
		if stop and stop.driver == target then
			table.insert(stop.citations, citationId)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(2)
			for _, stop in stops do
				checkStop(stop)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		fled[player] = nil
		for _, list in fled do
			list[player] = nil
		end
		local stop = stops[player] or byDriver[player]
		if stop then
			finish(stop, "Closure", true, false)
		end
	end)
end

return TrafficStopService
