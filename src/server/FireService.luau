--!strict
-- Fires for OCFD (blueprint 10.8). The event director (generator "fire_random") starts a fire at a random
-- FireSpot every Fire.INTERVAL seconds while a firefighter is on duty, as long as the previous generated fire is gone.
--
-- Each fire rolls a category (see shared/Fire.luau): brush, vehicle, structure, dumpster.
-- Hold F on a flame to put it out. Structure fires have Large flames that need an OCFD_Engine
-- within Fire.ENGINE_RANGE, and may have a trapped victim to rescue (hold E, OCFD only).
-- Fires that spread add a flame every Fire.SPREAD_INTERVAL seconds if nobody is fighting them.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local EventDirector = require(script.Parent.EventDirector)
local Fire = require(ReplicatedStorage.Shared.Fire)
local Roles = require(ReplicatedStorage.Shared.Roles)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local MedicalService = require(script.Parent.MedicalService)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local BURN_OUT = 600 -- a fire nobody finishes burns out (call cancelled)
local RESCUE_GRACE = 45 -- seconds to still pull the victim out after the last flame is out
local FIRE_REST = 90 -- the director waits this long after a fire ENDS before the next generated one (a long fire never leads straight into another)

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local FireService = {}
local fireActive = false -- one generated fire at a time
local lastFireEnd = -math.huge -- os.clock() when the last fire ended
-- The running fire, so a composite scene can close it early (FireService.closeFire)
local runningFire: { incidentId: number?, finish: ("out" | "burned") -> () }? = nil
local foughtAt: { [number]: number } = {} -- incident id -> os.clock() of the last flame hit or fight (CollisionService reads this)

export type StartOpts = {
	sceneId: string?, -- composite scene the fire belongs to (CollisionService)
	generatorId: string?, -- incident generator id (default fire_random)
	offset: Vector3?, -- shift the fire's centre from the spot, so it doesn't sit on top of the scene's wreck
	forceVictim: boolean?, -- Studio test aid (:fire structure victim): a trapped victim on a structure fire, whatever the roll
}


-- Server-side check: is an OCFD engine close enough to this position?
local function engineNear(position: Vector3): boolean
	for _, model in CollectionService:GetTagged("OCVehicle") do
		if model:IsA("Model") and model:GetAttribute("VehicleId") == Fire.ENGINE_VEHICLE_ID then
			if (model:GetPivot().Position - position).Magnitude <= Fire.ENGINE_RANGE * Vehicles.SCALE then -- from the engine's middle; the engine is bigger
				return true
			end
		end
	end
	return false
end

local function darkPart(folder: Folder, name: string, size: Vector3, position: Vector3, color: Color3)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = Enum.Material.Metal
	p.Parent = folder
end

-- A burnt-out car: a few dark anchored parts. Removed with the fire's folder.
local function buildBurntCar(folder: Folder, center: Vector3)
	local K = Vehicles.SCALE -- a car-shaped prop, same size as the real cars
	local dark = Color3.fromRGB(25, 25, 25)
	darkPart(folder, "CarBody", Vector3.new(6, 1.6, 12) * K, center + Vector3.new(0, 1.4, 0) * K, dark)
	darkPart(folder, "CarCabin", Vector3.new(5, 1.4, 6) * K, center + Vector3.new(0, 2.9, -0.5) * K, Color3.fromRGB(35, 30, 28))
	for _, sx in { -3, 3 } do
		for _, sz in { -4, 4 } do
			darkPart(folder, "Wheel", Vector3.new(1, 1.6, 1.6) * K, center + Vector3.new(sx, 0.8, sz) * K, Color3.fromRGB(10, 10, 10))
		end
	end
end

-- True if a flame of this fire incident was hit or fought within the last `seconds`
function FireService.recentlyFought(incidentId: number, seconds: number): boolean
	local at = foughtAt[incidentId]
	return at ~= nil and os.clock() - at <= seconds
end

function FireService.startFire(spot: BasePart?, categoryId: string?, opts: StartOpts?): number?
	if fireActive then
		return nil
	end
	if not spot then
		local options = {}
		for _, s in CollectionService:GetTagged("FireSpot") do
			if s:IsA("BasePart") then
				table.insert(options, s)
			end
		end
		if #options == 0 then
			return nil
		end
		spot = options[math.random(1, #options)]
	end
	local origin = spot :: BasePart
	local category = if categoryId then Fire.byId[string.lower(categoryId)] else nil
	local cat: Fire.Category = category or Fire.roll()
	fireActive = true

	local startOpts: StartOpts = opts or {}
	local center = origin.Position + (startOpts.offset or Vector3.zero)
	local groundY = center.Y - 0.5
	local folder = Instance.new("Folder")
	folder.Name = "ActiveFire"
	folder:SetAttribute("Category", cat.id)
	folder.Parent = workspace

	local helpers: { [Player]: boolean } = {}
	local liveFlames: { [BasePart]: boolean } = {}
	local alive = 0
	local spawned = 0
	local ended = false
	local lastFought = 0.0
	local incidentId: number? = nil
	local function markFought()
		lastFought = os.clock()
		if incidentId then
			foughtAt[incidentId] = lastFought
		end
	end

	-- Rescue state
	local victim: Model? = nil
	local rescued = false

	local finish: (outcome: "out" | "burned") -> ()

	local function addFlame(position: Vector3, large: boolean)
		local flame = Instance.new("Part")
		flame.Name = "Flame"
		flame.Anchored = true
		flame.CanCollide = false
		flame.Transparency = 1
		flame.Size = Vector3.new(4, 4, 4)
		flame.Position = position
		flame:SetAttribute("Large", large)
		flame.Parent = folder
		liveFlames[flame] = true
		alive += 1
		spawned += 1

		local fire = Instance.new("Fire")
		fire.Size = if large then cat.flameSize * 1.5 else cat.flameSize
		fire.Heat = 15
		fire.Parent = flame
		local smoke = Instance.new("Smoke")
		smoke.RiseVelocity = 8
		smoke.Size = if large then 10 else 6
		smoke.Color = cat.smokeColor
		smoke.Opacity = cat.smokeOpacity
		smoke.Parent = flame
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 140, 40)
		light.Range = if large then 28 else 20
		light.Brightness = 3
		light.Parent = flame

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Extinguish"
		prompt.ObjectText = if large then "Large fire" else "Fire"
		prompt.HoldDuration = 3
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 14
		prompt.Parent = flame
		prompt.PromptButtonHoldBegan:Connect(function()
			markFought()
		end)
		prompt.Triggered:Connect(function(player)
			if ended or not liveFlames[flame] then
				return
			end
			if Util.teamIdOf(player) ~= "OCFD" then
				notify:FireClient(player, "Call 911 (; or the phone). Leave it to the fire department.")
				return
			end
			markFought()
			if large and not engineNear(flame.Position) then
				notify:FireClient(player, "Bring the engine closer to knock this one down.", 4)
				return
			end
			if incidentId and not IncidentService.assignedTo(player) then
				IncidentService.assign(player, incidentId) -- first flame hit puts you on the call, so it isn't "unclaimed"
				IncidentService.setStatus(player, "onscene")
			end
			DataService.noteDutyAction(player)
			helpers[player] = true
			liveFlames[flame] = nil
			flame:Destroy()
			alive -= 1
			if alive <= 0 then
				if victim and not rescued then
					-- Give the crew a moment to get the victim out before it counts as a loss
					task.delay(RESCUE_GRACE, function()
						finish("out")
					end)
				else
					finish("out")
				end
			end
		end)
	end

	finish = function(outcome)
		if ended then
			return
		end
		ended = true
		fireActive = false
		lastFireEnd = os.clock()
		if incidentId then
			foughtAt[incidentId] = nil
		end
		runningFire = nil
		local victimLost = victim ~= nil and not rescued
		folder:Destroy() -- flames, car prop and the victim all live in here
		victim = nil

		local id = incidentId
		if not id then
			return
		end
		local put_out = outcome == "out"
		local label = `{cat.name} fire`
		local resolution = "Burned out"
		if put_out then
			resolution = `{label} out`
			if rescued then
				resolution ..= ", 1 rescued"
			elseif victimLost then
				resolution = "Fire out, victim not rescued"
			end
			-- Everyone who put out a flame (or carried the victim) worked the call, board or not
			for p in helpers do
				if p.Parent == Players then
					IncidentService.assign(p, id)
					IncidentService.setStatus(p, "onscene")
				end
			end
		end
		IncidentService.resolve(id, resolution, not put_out)
		-- No cash or XP for outcomes: emergency pay is duty time only. Fires are a service stat.
		if put_out then
			for p in helpers do
				if p.Parent == Players then
					ProgressionService.recordStat(p, "OCFD", "fires") -- once per fire per firefighter
					notify:FireClient(p, `{resolution}.`, 5)
				end
			end
		end
	end

	-- Initial flames
	local count = math.random(cat.flamesMin, cat.flamesMax)
	if cat.prop == "car" then
		buildBurntCar(folder, Vector3.new(center.X, groundY, center.Z))
	end
	local offset = math.random() * math.pi * 2
	for i = 1, count do
		local angle = offset + (i / count) * math.pi * 2
		local position = Vector3.new(center.X + math.cos(angle) * cat.radius, groundY + 2, center.Z + math.sin(angle) * cat.radius)
		-- About half the flames of an engine-category fire are Large
		addFlame(position, cat.needsEngine and i % 2 == 1)
	end

	-- Trapped victim
	if (cat.rescueChance > 0 and math.random() < cat.rescueChance) or (startOpts.forceVictim == true and cat.id == "structure") then
		local model = MedicalService.makePatient(center)
		local root = model and model:FindFirstChild("HumanoidRootPart")
		if model and root and root:IsA("BasePart") then
			model.Name = "TrappedVictim"
			model:PivotTo(CFrame.new(center.X, groundY + 3, center.Z))
			model.Parent = folder
			victim = model

			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Rescue"
			prompt.ObjectText = "Trapped victim"
			prompt.HoldDuration = Fire.RESCUE_HOLD
			prompt.KeyboardKeyCode = Enum.KeyCode.E -- extinguish prompts around it stay on F
			prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
			prompt.RequiresLineOfSight = false
			prompt.MaxActivationDistance = 10
			prompt.Parent = root
			prompt.Triggered:Connect(function(player)
				if ended or rescued then
					return
				end
				if Util.teamIdOf(player) ~= "OCFD" then
					notify:FireClient(player, "Leave it to the fire department.")
					return
				end
				rescued = true
				DataService.noteDutyAction(player)
				ProgressionService.recordStat(player, nil, "rescues") -- service stat only
				helpers[player] = true
				prompt:Destroy()
				-- Carry them out: Fire.RESCUE_DISTANCE studs clear of the outer flames
				local away = Vector3.new(root.Position.X - center.X, 0, root.Position.Z - center.Z)
				if away.Magnitude < 0.5 then
					local a = math.random() * math.pi * 2
					away = Vector3.new(math.cos(a), 0, math.sin(a))
				end
				local target = center + away.Unit * (cat.radius + Fire.RESCUE_DISTANCE)
				model:PivotTo(CFrame.lookAt(Vector3.new(target.X, groundY + 3, target.Z), Vector3.new(center.X, groundY + 3, center.Z)))
				if incidentId then
					IncidentService.assign(player, incidentId)
					IncidentService.setStatus(player, "onscene")
				end
				-- Hand the rescued victim to EMS: a medical case opens where they were carried (their own scene, so a
				-- call that is already open elsewhere doesn't swallow it). With nobody on EMS duty the victim just
				-- stays out of the flames and leaves with the fire, as before.
				local handedToEms = false
				if incidentId and #Roles.onDuty("ems") > 0 then
					local medicalId = MedicalService.spawnAt(Vector3.new(target.X, center.Y, target.Z), `Medical: {cat.name} fire rescue, smoke inhalation`, {
						generatorId = "fire_rescue",
						sceneId = startOpts.sceneId or `fire-{incidentId}`,
					})
					if medicalId then
						handedToEms = true
						model:Destroy() -- the medical case has its own patient now
					end
				end
				notify:FireClient(player, if handedToEms then "Victim is out and EMS has been called. Finish the fire." else "Victim is out. Finish the fire.", 4)
				if alive <= 0 then
					finish("out")
				end
			end)
		else
			if model then
				model:Destroy()
			end
		end
	end

	local near = origin:GetAttribute("DisplayName")
	local nearText = if typeof(near) == "string" then near else string.format("%d, %d", center.X, center.Z)
	incidentId = DispatchService.open({
		audience = "fire",
		category = "fire",
		title = `{cat.name} Fire`,
		initiator = "Passerby",
		priority = cat.priority,
		text = `Fire: {cat.name} near {nearText}`,
		position = center,
		source = "environment",
		generatorId = startOpts.generatorId or "fire_random",
		origin = "automated",
		sceneId = startOpts.sceneId,
	}).id
	runningFire = { incidentId = incidentId, finish = finish }

	-- Spreading: a flame appears near an existing one if the crew isn't on it
	if cat.spread then
		task.spawn(function()
			while not ended do
				task.wait(Fire.SPREAD_INTERVAL)
				if ended then
					break
				end
				if alive > 0 and alive < cat.flamesMax and spawned < cat.flamesMax + Fire.SPREAD_EXTRA and os.clock() - lastFought > Fire.SPREAD_INTERVAL then
					local bases = {}
					for f in liveFlames do
						table.insert(bases, f)
					end
					local base = bases[math.random(1, #bases)]
					local angle = math.random() * math.pi * 2
					local dist = math.random(6, Fire.SPREAD_RADIUS)
					local position = base.Position + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
					addFlame(position, cat.needsEngine and math.random() < 0.5)
				end
			end
		end)
	end

	task.delay(BURN_OUT, function()
		finish("burned")
	end)
	return incidentId
end

-- Ends the running fire early if it is this incident (a collision scene closing). Resolves it cancelled.
function FireService.closeFire(incidentId: number): boolean
	local running = runningFire
	if running and running.incidentId == incidentId then
		running.finish("burned")
		return true
	end
	return false
end

function FireService.start()
	EventDirector.register({
		id = "fire_random",
		role = "fire",
		cooldown = Fire.INTERVAL,
		maxConcurrent = 1,
		perDutyPlayer = 1,
		idleBeforeSpawn = 0,
		canSpawn = function()
			return not fireActive and os.clock() - lastFireEnd >= FIRE_REST
		end,
		spawn = function()
			return FireService.startFire(nil, nil)
		end,
	})
end

return FireService
