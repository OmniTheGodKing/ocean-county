--!strict
-- Vehicle records (Addendum v1 s8, Phase 1 for traffic cameras). The record (id, permanent plate, mods,
-- registration, citations) lives in the OWNER'S profile; a car only exists while its owner is in the
-- server, so citations are written straight into the live profile. No offline queue.
--
--   recordOf(model)                  -> record?, ownerPlayer?     (spawned personal cars only)
--   recordByPlate(plate)             -> record?, ownerPlayer?     (searches online owners)
--   addCitation(model, info)         -> boolean                   (mailed = camera fine mailed to the owner)
--   pay(player, vehicleId, index)    -> boolean, amount           (one mailed citation, takes cash)
--   payAll(player)                   -> boolean, amount           (all-or-nothing)
--   registrationStatus(record)       -> "valid" | "flagged" | "suspended"
--   isWantedVehicle(model)           -> boolean                   (suspended registration; server-only flag)
--   onRegistrationChanged(fn)        fn(owner, record, oldStatus, newStatus)
-- Registration comes from OUTSTANDING mailed citations (thresholds in Shared.Registration), so paying clears it.
-- Owners see their own cars through PrivateStatus "vehicles" and pay through the PayFines remote.
-- Nobody earns anything from fines: they just leave the owner's cash.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local MailService = require(script.Parent.MailService)
local PrivateStatus = require(script.Parent.PrivateStatus)
local RateLimit = require(script.Parent.RateLimit)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Registration = require(ReplicatedStorage.Shared.Registration)
local VehicleService = require(script.Parent.VehicleService)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent
local payFinesRemote = ReplicatedStorage.Remotes.PayFines :: RemoteEvent

export type CitationInfo = { kind: string, fine: number, mailed: boolean, at: number, officer: string? }

local VehicleRecords = {}

local changeListeners: { (Player, DataService.VehicleRecord, string, string) -> () } = {}

function VehicleRecords.onRegistrationChanged(fn: (Player, DataService.VehicleRecord, string, string) -> ())
	table.insert(changeListeners, fn)
end

function VehicleRecords.registrationStatus(record: DataService.VehicleRecord): string
	return Registration.status(record.unpaidCamera)
end

-- Vehicle-based wanted flag (suspended registration). Server-only, never replicated; police learn it
-- through MDT plate lookups and the ALPR ping. Separate from personal warrants.
function VehicleRecords.isWantedVehicle(model: Model): boolean
	local record = VehicleRecords.recordOf(model)
	return record ~= nil and record.registration == "suspended"
end

-- Citations the owner still has to pay: mailed camera fines, and tow / repair bills (kinds "tow_bill" and
-- "repair_bill", never mailed, so they don't count toward registration)
local function payable(c: DataService.Citation): boolean
	return not c.paid and (c.mailed or c.kind == "tow_bill" or c.kind == "repair_bill")
end

local function owedOn(record: DataService.VehicleRecord): number
	local total = 0
	for _, c in record.citations do
		if payable(c) then
			total += c.fine
		end
	end
	return total
end

local function vehicleName(record: DataService.VehicleRecord): string
	local config = Vehicles.byId[record.type]
	return if config then config.name else record.type
end

-- Sends the owner their own cars (plate, registration, unpaid camera fines). Private on purpose.
local function publish(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local list = {}
	for _, record in profile.vehicleRecords do
		table.insert(list, {
			id = record.id,
			type = record.type, -- Shared.Vehicles id, what the spawn action takes
			name = vehicleName(record),
			plate = record.plate,
			registration = record.registration,
			unpaid = record.unpaidCamera,
			owed = owedOn(record),
			impounded = record.impounded == true,
			towedTo = record.towedTo,
		})
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	PrivateStatus.set(player, { vehicles = list })
end

-- Recounts outstanding camera citations and re-derives the registration. Call after any change.
local function recompute(player: Player, record: DataService.VehicleRecord)
	local list = record.citations
	-- Keep the history bounded: oldest paid entries go first
	while #list > Registration.MAX_CITATIONS do
		local drop = 1
		for i, c in list do
			if c.paid then
				drop = i
				break
			end
		end
		table.remove(list, drop)
	end
	local unpaid = 0
	for _, c in list do
		if c.mailed and not c.paid then
			unpaid += 1
		end
	end
	record.unpaidCamera = unpaid
	local old = record.registration
	local new = Registration.status(unpaid)
	record.registration = new
	if old ~= new then
		for _, fn in changeListeners do
			task.spawn(fn, player, record, old, new)
		end
	end
end

function VehicleRecords.recordOf(model: Model): (DataService.VehicleRecord?, Player?)
	local id = VehicleService.recordIdOf(model)
	local owner = VehicleService.ownerOf(model)
	if not id or not owner then
		return nil, nil
	end
	local profile = DataService.get(owner)
	local record = profile and profile.vehicleRecords[id]
	return record, owner
end

function VehicleRecords.recordByPlate(plate: string): (DataService.VehicleRecord?, Player?)
	local wanted = string.upper(plate)
	for _, player in Players:GetPlayers() do
		local profile = DataService.get(player)
		if profile then
			for _, record in profile.vehicleRecords do
				if record.plate == wanted then
					return record, player
				end
			end
		end
	end
	return nil, nil
end

-- Appends a citation to the spawned car's record. Mailed (camera) fines count toward registration.
function VehicleRecords.addCitation(model: Model, info: CitationInfo): boolean
	local record, owner = VehicleRecords.recordOf(model)
	if not record or not owner then
		return false
	end
	local fine = math.floor(info.fine)
	if fine ~= fine or fine <= 0 or fine > 100000 then
		return false
	end
	table.insert(record.citations, {
		id = HttpService:GenerateGUID(false),
		kind = string.sub(info.kind, 1, 40),
		fine = fine,
		mailed = info.mailed,
		at = info.at,
		paid = not info.mailed, -- officer citations are settled at the stop
		officer = info.officer,
	})
	recompute(owner, record)
	publish(owner)
	if info.mailed then
		notify:FireClient(owner, `Mail: traffic camera notice, ${fine} ({info.kind}) for plate {record.plate}. Pay it in the V menu.`, 8)
		MailService.send(
			owner,
			"Traffic Camera Unit",
			`Camera notice: ${fine}`,
			`{info.kind} caught on camera for your {vehicleName(record)}, plate {record.plate}. Fine: ${fine}. Pay it in the phone Fines app or the V menu. Unpaid notices can flag or suspend the registration.`
		)
	end
	return true
end

-- Tow states (TowService, VehicleService). Each republishes the owner's private view.
function VehicleRecords.setImpounded(player: Player, record: DataService.VehicleRecord, impounded: boolean)
	record.impounded = impounded
	if impounded then
		record.towedTo = nil
		MailService.send(
			player,
			"County Impound",
			"Vehicle impounded",
			`Your {vehicleName(record)} ({record.plate}) was impounded. Pay the ${Economy.IMPOUND_FEE} release fee at the Impound Lot to get it back.`
		)
	end
	publish(player)
end

function VehicleRecords.setTowedTo(player: Player, record: DataService.VehicleRecord, place: string?)
	record.towedTo = place
	if place == "repair" then
		MailService.send(
			player,
			"Greenville Auto Repair",
			"Vehicle at the repair shop",
			`Your {vehicleName(record)} ({record.plate}) is at Greenville Auto Repair. Take it back from the Repair Bay in the Vehicles app, free.`
		)
	end
	publish(player)
end

-- An unpaid tow bill on this car's record (the requester couldn't pay at completion). Not mailed, so it never
-- touches registration; it is paid with the other fines in the V menu.
function VehicleRecords.addTowBill(player: Player, record: DataService.VehicleRecord, fine: number, at: number)
	table.insert(record.citations, {
		id = HttpService:GenerateGUID(false),
		kind = "tow_bill",
		fine = math.floor(fine),
		mailed = false,
		at = at,
		paid = false,
		officer = nil,
	})
	recompute(player, record)
	publish(player)
	MailService.send(
		player,
		"County Tow",
		`Tow bill: ${math.floor(fine)}`,
		`An unpaid tow bill of ${math.floor(fine)} was added to your {vehicleName(record)} ({record.plate}). Pay it in the phone Fines app or the V menu.`
	)
end

-- An unpaid repair bill (MechanicService: the owner couldn't pay at completion). Same rules as a tow bill.
function VehicleRecords.addRepairBill(player: Player, record: DataService.VehicleRecord, fine: number, at: number)
	table.insert(record.citations, {
		id = HttpService:GenerateGUID(false),
		kind = "repair_bill",
		fine = math.floor(fine),
		mailed = false,
		at = at,
		paid = false,
		officer = nil,
	})
	recompute(player, record)
	publish(player)
	MailService.send(
		player,
		"Greenville Auto Repair",
		`Repair bill: ${math.floor(fine)}`,
		`An unpaid repair bill of ${math.floor(fine)} was added to your {vehicleName(record)} ({record.plate}). Pay it in the phone Fines app or the V menu.`
	)
end

-- Pays one mailed citation by its position in the record's list. Idempotent: a paid one can't be paid twice.
function VehicleRecords.pay(player: Player, vehicleId: string, index: number): (boolean, number)
	local profile = DataService.get(player)
	local record = profile and profile.vehicleRecords[vehicleId]
	local citation = record and record.citations[index]
	if not record or not citation or not payable(citation) then
		return false, 0
	end
	if not DataService.takeCash(player, citation.fine, "fine") then
		return false, citation.fine
	end
	citation.paid = true
	recompute(player, record)
	publish(player)
	return true, citation.fine
end

-- Pays every unpaid camera fine on every car, all or nothing. Returns (paid, total owed).
function VehicleRecords.payAll(player: Player): (boolean, number)
	local profile = DataService.get(player)
	if not profile then
		return false, 0
	end
	local total = 0
	for _, record in profile.vehicleRecords do
		total += owedOn(record)
	end
	if total <= 0 then
		return false, 0
	end
	if not DataService.takeCash(player, total, "fine") then
		return false, total
	end
	for _, record in profile.vehicleRecords do
		for _, c in record.citations do
			if payable(c) then
				c.paid = true
			end
		end
		recompute(player, record)
	end
	publish(player)
	return true, total
end

function VehicleRecords.start()
	DataService.onLoaded(function(player)
		publish(player)
	end)
	DataService.onRecordsChanged(publish) -- purchases and plate changes

	VehicleRecords.onRegistrationChanged(function(owner, record, old, new)
		local name = vehicleName(record)
		if new == "suspended" then
			notify:FireClient(owner, `Your {name} ({record.plate}) registration is SUSPENDED. Pay your camera fines.`, 8)
		elseif new == "flagged" then
			notify:FireClient(owner, `Your {name} ({record.plate}) registration is flagged. Too many unpaid camera fines.`, 8)
		else
			notify:FireClient(owner, `Your {name} ({record.plate}) registration is valid again.`, 6)
		end
		MailService.send(
			owner,
			"Registration Office",
			`Registration {new}: {record.plate}`,
			`The registration on your {name} ({record.plate}) changed from {old} to {new}.`
		)
	end)

	payFinesRemote.OnServerEvent:Connect(function(player: Player)
		if not RateLimit.allow(player, "PayFines", 2) then
			return
		end
		local ok, total = VehicleRecords.payAll(player)
		if ok then
			notify:FireClient(player, `Paid ${total} in fines and tow bills.`)
		elseif total > 0 then
			notify:FireClient(player, `You need ${total} to pay your fines and tow bills.`)
		else
			notify:FireClient(player, "You have no fines or tow bills to pay.")
		end
	end)
end

return VehicleRecords
