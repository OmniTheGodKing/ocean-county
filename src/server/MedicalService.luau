--!strict
-- NPC medical calls for EMS (blueprint 10.7), so medics have work even when no players are hurt.
-- The event director (generator "medical_npc") calls spawnCall while EMS is on duty and no
-- generated call is open, at most once per INTERVAL seconds.
--
-- Lifecycle: call -> respond -> Assess (hold F) -> Treat (hold F) -> stabilized
--   -> Load into an OCEMS ambulance nearby -> drive to a Hospital zone -> handoff -> resolved.
-- If the map has no Hospital zone, the call resolves once the patient is stabilized.
--
-- Map hooks (CollectionService tags): MedicalSpot (where patients can appear; falls back to
-- DropPoint / BusStop / FireSpot), Hospital (handoff zone part).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local INTERVAL = 300 -- seconds between generated calls (event director cooldown)
local UNATTENDED_LIMIT = 480 -- patient leaves (call cancelled) if nobody treats them
local LOAD_RANGE = 30 * Vehicles.SCALE -- ambulance middle must be this close to load (the ambulance is bigger)
local HANDOFF_RANGE = 40
local MAX_CASES = 3 -- open at once: one generated call plus one per scene (collision, fire), never more than this

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local MedicalService = {}

type Case = {
	incidentId: number,
	model: Model?,
	stage: "waiting" | "assessed" | "stabilized" | "transport",
	ambulance: Model?, -- set once loaded
	medics: { [Player]: boolean },
	created: number,
	sceneId: string?, -- the composite scene this patient belongs to (nil = a standalone generated call)
}

local CONDITIONS = {
	"Fall injury, can't stand",
	"Chest pain",
	"Diabetic emergency",
	"Heat exhaustion",
	"Allergic reaction",
	"Minor crash, neck pain",
	"Unconscious person",
	"Broken arm",
}

-- Open cases. A standalone generated call and each scene's patient can be open together, so a call that is
-- already open (or sitting unattended) never starves a collision or a fire rescue of its patient.
local cases: { Case } = {}

local function isOpen(case: Case): boolean
	return table.find(cases, case) ~= nil
end

local function standaloneOpen(): boolean
	for _, case in cases do
		if case.sceneId == nil then
			return true
		end
	end
	return false
end

local function sceneOpen(sceneId: string): boolean
	for _, case in cases do
		if case.sceneId == sceneId then
			return true
		end
	end
	return false
end

local isMedic = Util.isMedic

-- Patients appear at MedicalSpot parts. Until the map has them, they use the police call and fire spots (open
-- ground away from job stops) before falling back to freight drop points and bus stops, which they would block.
local function spawnSpots(): { BasePart }
	for _, tagNames in { { "MedicalSpot" }, { "PoliceCallSpot", "FireSpot" }, { "DropPoint" }, { "BusStop" } } do
		local found = {}
		for _, tagName in tagNames do
			for _, item in CollectionService:GetTagged(tagName) do
				if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
					table.insert(found, item)
				end
			end
		end
		if #found > 0 then
			return found
		end
	end
	return {}
end

local function hospitalZones(): { BasePart }
	local found = {}
	for _, item in CollectionService:GetTagged("Hospital") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			table.insert(found, item)
		end
	end
	return found
end

local function makePatient(position: Vector3): Model?
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		return nil
	end
	model.Name = "Patient"
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.PlatformStand = true
		humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
	end
	-- Lying on the ground
	model:PivotTo(CFrame.new(position + Vector3.new(0, 1, 0)) * CFrame.Angles(math.rad(-90), math.rad(math.random(0, 359)), 0))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
		end
	end
	model.Parent = workspace
	return model
end

MedicalService.makePatient = makePatient

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function payMedics(case: Case, label: string)
	local incident = IncidentService.get(case.incidentId)
	for medic in case.medics do
		if medic.Parent == Players then
			-- Count them on the incident so it shows as attended (service stat on resolve)
			IncidentService.assign(medic, case.incidentId)
			IncidentService.setStatus(medic, "onscene")
			if incident then
				notify:FireClient(medic, `{label}.`, 4)
			end
		end
	end
end

local function finish(case: Case, resolution: string, cancelled: boolean)
	local index = table.find(cases, case)
	if not index then
		return
	end
	table.remove(cases, index)
	if case.model then
		case.model:Destroy()
	end
	if case.ambulance then
		case.ambulance:SetAttribute("Patient", nil)
	end
	if not cancelled then
		payMedics(case, resolution)
	end
	IncidentService.resolve(case.incidentId, resolution, cancelled)
end

local function addPrompt(case: Case, root: BasePart, actionText: string, hold: number, onDone: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = "Patient"
	prompt.HoldDuration = hold
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt:SetAttribute("MedicOnly", true)
	prompt.Parent = root
	prompt.Triggered:Connect(function(player)
		if not isOpen(case) then
			return
		end
		if not isMedic(player) then
			notify:FireClient(player, "Leave it to EMS. Call 911 (; or the phone) if nobody's coming.")
			return
		end
		case.medics[player] = true
		prompt:Destroy()
		DataService.noteDutyAction(player) -- assess, treat, load: a validated duty action
		-- Working the patient puts you on the call (and keeps it from expiring)
		if IncidentService.assignedTo(player) ~= IncidentService.get(case.incidentId) then
			IncidentService.assign(player, case.incidentId)
		end
		IncidentService.setStatus(player, "onscene")
		onDone(player)
	end)
end

local function nearbyAmbulance(position: Vector3): Model?
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if model:IsA("Model") and model:GetAttribute("VehicleId") == "OCEMS_Ambulance" and model.PrimaryPart then
			if (model.PrimaryPart.Position - position).Magnitude <= LOAD_RANGE and not model:GetAttribute("Patient") then
				return model
			end
		end
	end
	return nil
end

-- "Load into ambulance" prompt; puts itself back if no ambulance is close enough
local function offerTransport(case: Case, root: BasePart)
	addPrompt(case, root, "Load into ambulance", 2, function(loader)
		local ambulance = nearbyAmbulance(root.Position)
		if not ambulance then
			notify:FireClient(loader, `No free ambulance within {math.floor(LOAD_RANGE)} studs. Pull one up closer.`)
			offerTransport(case, root)
			return
		end
		case.stage = "transport"
		case.ambulance = ambulance
		ambulance:SetAttribute("Patient", case.incidentId)
		if case.model then
			case.model:Destroy()
			case.model = nil
		end
		IncidentService.setStatus(loader, "transporting")
		notify:FireClient(loader, "Patient loaded. Drive to the hospital.", 5)
	end)
end

export type SpawnOpts = {
	generatorId: string?,
	sceneId: string?,
	lifetime: number?,
}

-- Opens an NPC patient call at an exact position (used by composite scenes). Nil if this scene (or, with no
-- sceneId, a standalone call) already has a case open, the case cap is reached, or the patient can't be built.
function MedicalService.spawnAt(position: Vector3, text: string?, opts: SpawnOpts?): number?
	local options: SpawnOpts = opts or {}
	if #cases >= MAX_CASES then
		return nil
	end
	local alreadyOpen = if options.sceneId then sceneOpen(options.sceneId) else standaloneOpen()
	if alreadyOpen then
		return nil
	end
	local condition = CONDITIONS[math.random(1, #CONDITIONS)]
	local model = makePatient(position)
	local root = rootOf(model)
	if not model or not root then
		if model then
			model:Destroy()
		end
		return nil
	end

	local incident = DispatchService.open({
		audience = "medical",
		category = "medical",
		priority = 2,
		text = text or `Medical: {condition}`,
		position = position,
		caller = "Bystander",
		source = "npc",
		generatorId = options.generatorId or "medical_npc",
		origin = "automated",
		lifetime = options.lifetime,
		sceneId = options.sceneId,
	})
	local case: Case = {
		incidentId = incident.id,
		model = model,
		stage = "waiting",
		medics = {},
		created = os.clock(),
		sceneId = options.sceneId,
	}
	table.insert(cases, case)

	addPrompt(case, root, "Assess", 2, function(medic)
		case.stage = "assessed"
		notify:FireClient(medic, `Assessment: {condition}. Treat the patient.`, 4)
		addPrompt(case, root, "Treat", 5, function(treater)
			case.stage = "stabilized"
			ProgressionService.recordStat(treater, nil, "treatments") -- service stat only
			if #hospitalZones() == 0 then
				finish(case, "Patient treated on scene", false)
				return
			end
			notify:FireClient(treater, `Stable. Pull an ambulance within {math.floor(LOAD_RANGE)} studs and load them, or release on scene.`, 6)
			offerTransport(case, root)
			addPrompt(case, root, "Release on scene", 3, function()
				finish(case, "Patient treated and released on scene", false)
			end)
		end)
	end)
	return incident.id
end

function MedicalService.spawnCall(): number?
	if standaloneOpen() then
		return nil
	end
	local spots = spawnSpots()
	if #spots == 0 then
		return nil
	end
	local spot = spots[math.random(1, #spots)]
	local offset = Vector3.new(math.random(-6, 6), 0, math.random(-6, 6))
	return MedicalService.spawnAt(spot.Position + offset, nil)
end

-- Closes the open case if it is this incident (props removed, incident resolved or cancelled)
function MedicalService.closeCase(incidentId: number, resolution: string, cancelled: boolean): boolean
	for _, case in cases do
		if case.incidentId == incidentId then
			finish(case, resolution, cancelled)
			return true
		end
	end
	return false
end

function MedicalService.start()
	EventDirector.register({
		id = "medical_npc",
		role = "ems",
		cooldown = INTERVAL,
		maxConcurrent = 1,
		perDutyPlayer = 1,
		idleBeforeSpawn = 0,
		canSpawn = function()
			return not standaloneOpen() and #cases < MAX_CASES
		end,
		spawn = MedicalService.spawnCall,
	})

	-- Handoffs, abandoned patients, and calls the board expired
	task.spawn(function()
		while true do
			task.wait(2)
			for _, case in table.clone(cases) do
				local incident = IncidentService.get(case.incidentId)
				if not incident or incident.status == "resolved" or incident.status == "cancelled" then
					finish(case, "Call closed", true)
					continue
				end
				if case.stage == "waiting" and os.clock() - case.created > UNATTENDED_LIMIT then
					finish(case, "Patient left before EMS arrived", true)
				elseif case.stage == "transport" then
					local ambulance = case.ambulance
					local primary = ambulance and ambulance.PrimaryPart
					if not ambulance or not ambulance.Parent or not primary then
						finish(case, "Ambulance lost", true)
						continue
					end
					for _, zone in hospitalZones() do
						if (zone.Position - primary.Position).Magnitude <= HANDOFF_RANGE then
							finish(case, "Patient handed off at the hospital", false)
							break
						end
					end
				end
			end
		end
	end)
end

return MedicalService
