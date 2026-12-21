--!strict
-- Civilian jobs: taking / quitting a job, work spot prompts, and delivery-style routes.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local HoldCheck = require(script.Parent.HoldCheck)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local Economy = require(ReplicatedStorage.Shared.Economy)
local JobList = require(ReplicatedStorage.Shared.JobList)
local Jobs = require(ReplicatedStorage.Shared.Jobs)
local Util = require(ReplicatedStorage.Shared.Util)
local Vehicles = require(ReplicatedStorage.Shared.Vehicles)

local remotes = ReplicatedStorage.Remotes
local jobAction = remotes.JobAction :: RemoteEvent
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local JobService = {}

local lastWork: { [Player]: { [Instance]: number } } = {}
local routeTarget: { [Player]: BasePart } = {}
local routeIndex: { [Player]: number } = {}
local routeFrom: { [Player]: Vector3 } = {} -- where the current leg started (previous stop, or where the job was taken)
local routeDwell: { [Player]: number } = {} -- seconds stopped inside the current stop
local routeLegAt: { [Player]: number } = {} -- os.clock() when the current leg started (anti-teleport minimum time)
local routeVoid: { [Player]: boolean } = {} -- the current leg had a position jump: its stop pays nothing
local routeLastPos: { [Player]: Vector3 } = {} -- last 0.5 s position sample while on a route
local SAMPLE_INTERVAL = 0.5
local JUMP_FLOOR = 60 -- studs: never flag a jump smaller than this

-- A leg can't be driven faster than the vehicle's top speed. The margin is generous (physics overshoot,
-- downhill, rubber banding) so an honest driver never trips it; only a teleporting client does.
local ROUTE_SPEED_MARGIN = 1.5
-- Bus stops closer than this to where you are (or just were) don't count as the next stop
local BUS_SKIP_RADIUS = 40

local teamIdOf = Util.teamIdOf

local function vehicleNameOf(vehicleId: string?): string
	local config = if vehicleId then Vehicles.byId[vehicleId] else nil
	return if config then config.name else (vehicleId or "vehicle")
end

local function jobOf(player: Player): Jobs.Job?
	local id = player:GetAttribute("Job")
	return if typeof(id) == "string" then Jobs.byId[id] else nil
end

local function stopsFor(job: Jobs.Job): { BasePart }
	local found = {}
	for _, stop in CollectionService:GetTagged(job.stops or "") do
		if stop:IsA("BasePart") and stop:IsDescendantOf(workspace) then
			table.insert(found, stop)
		end
	end
	-- Stable order so bus routes go the same way every lap: an optional numeric Order attribute on the stop
	-- first, then position (west to east, then north to south). Every stop is named the same on the map, so
	-- the name can't be the sort key.
	local function orderOf(stop: BasePart): number
		local order = stop:GetAttribute("Order")
		return if typeof(order) == "number" then order else math.huge
	end
	table.sort(found, function(a, b)
		local oa, ob = orderOf(a), orderOf(b)
		if oa ~= ob then
			return oa < ob
		end
		if a.Position.X ~= b.Position.X then
			return a.Position.X < b.Position.X
		end
		if a.Position.Z ~= b.Position.Z then
			return a.Position.Z < b.Position.Z
		end
		return a:GetFullName() < b:GetFullName()
	end)
	return found
end

local function nextStop(player: Player, job: Jobs.Job)
	local stops = stopsFor(job)
	if #stops == 0 then
		notify:FireClient(player, "This map has no stops for that job yet.")
		return
	end
	local stop: BasePart
	if job.id == "Bus" then
		local from = routeFrom[player]
		local i: number
		if routeIndex[player] == nil and from then
			-- First stop of the route: the nearest one that isn't the stop you're standing at
			i = 1
			local best = math.huge
			for index, candidate in stops do
				local d = (candidate.Position - from).Magnitude
				if d > BUS_SKIP_RADIUS and d < best then
					best = d
					i = index
				end
			end
		else
			i = ((routeIndex[player] or 0) % #stops) + 1
		end
		-- Never hand out the stop you're already at (a one-stop map just keeps its only stop)
		for _ = 1, #stops - 1 do
			if from and (stops[i].Position - from).Magnitude <= BUS_SKIP_RADIUS then
				i = (i % #stops) + 1
			else
				break
			end
		end
		routeIndex[player] = i
		stop = stops[i]
	else
		-- Random stop: not the same one twice in a row, and at least ROUTE_MIN_LEG from where the leg starts
		-- (stops this close would pay almost nothing and invite hopping between neighbours)
		local from = routeFrom[player]
		local candidates: { BasePart } = {}
		for _, candidate in stops do
			if candidate ~= routeTarget[player] and (not from or (candidate.Position - from).Magnitude >= Economy.ROUTE_MIN_LEG) then
				table.insert(candidates, candidate)
			end
		end
		if #candidates == 0 then
			-- Nothing far enough (tiny map): take any stop that isn't the last one
			for _, candidate in stops do
				if candidate ~= routeTarget[player] and (not from or (candidate.Position - from).Magnitude > Jobs.STOP_RADIUS) then
					table.insert(candidates, candidate)
				end
			end
		end
		stop = if #candidates > 0 then candidates[math.random(1, #candidates)] else stops[1]
	end
	routeTarget[player] = stop
	routeDwell[player] = nil
	routeLegAt[player] = os.clock()
	routeVoid[player] = nil
	player:SetAttribute("JobTarget", stop.Position)
	player:SetAttribute("JobTargetName", (stop:GetAttribute("DisplayName") :: string?) or stop.Name)
end

local function clearJob(player: Player)
	player:SetAttribute("Job", nil)
	player:SetAttribute("JobTarget", nil)
	player:SetAttribute("JobTargetName", nil)
	routeTarget[player] = nil
	routeIndex[player] = nil
	routeFrom[player] = nil
	routeDwell[player] = nil
	routeLegAt[player] = nil
	routeVoid[player] = nil
	routeLastPos[player] = nil
end

-- A server-initiated move (vehicle recovery, respawn) isn't a teleport: forget the last sample so the next one starts fresh.
function JobService.resetRouteSampler(player: Player)
	routeLastPos[player] = nil
end

-- Spot jobs: point the player's marker at the nearest spot of their job that is off their cooldown
-- (if every spot is cooling down, the nearest one, so the marker never vanishes).
local function refreshSpotTarget(player: Player)
	local job = jobOf(player)
	if not job or job.kind ~= "spot" then
		return
	end
	local root = Util.rootOf(player)
	local times = lastWork[player]
	local now = os.clock()
	local best: BasePart? = nil
	local bestScore = math.huge
	for _, spot in CollectionService:GetTagged("WorkSpot") do
		if spot:IsA("BasePart") and spot:IsDescendantOf(workspace) and spot:GetAttribute("Job") == job.id then
			local cooling = times ~= nil and (times[spot] or 0) > now - Jobs.SPOT_COOLDOWN
			local distance = if root then (spot.Position - root.Position).Magnitude else 0
			-- Off-cooldown spots always beat cooling ones; then nearest wins
			local score = distance + (if cooling then 1e6 else 0)
			if score < bestScore then
				bestScore = score
				best = spot
			end
		end
	end
	if best then
		player:SetAttribute("JobTarget", best.Position)
		local name = best:GetAttribute("DisplayName")
		player:SetAttribute("JobTargetName", if typeof(name) == "string" then name else job.name)
	else
		player:SetAttribute("JobTarget", nil)
		player:SetAttribute("JobTargetName", nil)
	end
end

-- Takes a civilian job for someone already on the Civilian team. Returns false and why if they can't.
function JobService.take(player: Player, jobId: string): (boolean, string?)
	local job = Jobs.byId[jobId]
	if not job or teamIdOf(player) ~= "Civilian" then
		return false, "Jobs are for civilians."
	end
	if CustodyState.isJailed(player) then
		return false, "You can't work while you're in jail."
	end
	if player:GetAttribute("Job") == job.id then
		return false, "You already have that job."
	end
	if JobList.isFull(JobList.byId[job.id]) then
		return false, `{job.name} is full right now.`
	end
	clearJob(player)
	player:SetAttribute("Job", job.id)
	if job.kind == "route" then
		local root = Util.rootOf(player)
		if root then
			routeFrom[player] = root.Position
		end
		nextStop(player, job)
		notify:FireClient(player, `You're a {job.name}. Spawn the {vehicleNameOf(job.vehicle)} at a civilian vehicle pad (V), follow the marker and stop at each stop for a few seconds.`, 7)
	elseif job.kind == "publicworks" then
		notify:FireClient(player, `You're {job.name}. Work shows on the calls board (C): power faults, road debris, snow and upkeep. The Plow Truck is at the Public Works depot (V).`, 7)
	elseif job.kind == "mechanic" then
		notify:FireClient(player, `You're a {job.name}. Repair orders show on the calls board (C). Work them at Greenville Auto Repair.`, 6)
	elseif job.kind == "tow" then
		notify:FireClient(player, `You're a {job.name}. Spawn the {vehicleNameOf(job.vehicle)} (V). Tow calls show on the calls board (C).`, 6)
	else
		refreshSpotTarget(player)
		notify:FireClient(player, `You're a {job.name}. Follow the marker to the nearest work spot and hold F.`, 5)
	end
	return true, nil
end

JobService.quit = clearJob

local function setupSpot(spot: BasePart)
	local jobId = spot:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	if not job or job.kind ~= "spot" then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Work"
	prompt.ObjectText = job.name
	prompt.HoldDuration = job.hold or 3
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt:SetAttribute("Job", job.id) -- the client hides prompts for other jobs
	local tracker = HoldCheck.track(prompt)
	prompt.Parent = spot
	prompt.Triggered:Connect(function(player)
		if player:GetAttribute("Job") ~= job.id then
			notify:FireClient(player, `Take the {job.name} job first (M or the Job Center).`)
			return
		end
		if CustodyState.isJailed(player) then
			notify:FireClient(player, "You can't work while you're in jail.")
			return
		end
		-- Real hold, still at the spot (prompt range plus a little margin)
		if not tracker.check(player, (job.hold or 3) * HoldCheck.SLACK_FRACTION, spot, prompt.MaxActivationDistance + 4) then
			return
		end
		local times = lastWork[player]
		if not times then
			times = {}
			lastWork[player] = times
		end
		local t = os.clock()
		if (times[spot] or 0) > t - Jobs.SPOT_COOLDOWN then
			notify:FireClient(player, "Already done here. Try another spot.")
			return
		end
		times[spot] = t
		DataService.addCash(player, job.pay, "job")
		notify:FireClient(player, `+${job.pay}`)
		refreshSpotTarget(player)
	end)
end

-- Is this player driving the right vehicle for their route job?
local function drivingJobVehicle(player: Player, job: Jobs.Job): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if seat and seat:IsA("VehicleSeat") and seat.Parent and seat.Parent:GetAttribute("VehicleId") == job.vehicle then
		return seat
	end
	return nil
end

function JobService.start()
	for _, board in CollectionService:GetTagged("JobBoard") do
		if board:IsA("BasePart") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Find a job"
			prompt.ObjectText = "Job Center"
			prompt.KeyboardKeyCode = Enum.KeyCode.F
			prompt.RequiresLineOfSight = false
			prompt.Parent = board
			prompt.Triggered:Connect(function(player)
				if teamIdOf(player) == "Civilian" then
					openMenu:FireClient(player, "Jobs")
				else
					notify:FireClient(player, "Jobs are for civilians. You already have one.")
				end
			end)
		end
	end
	for _, spot in CollectionService:GetTagged("WorkSpot") do
		if spot:IsA("BasePart") then
			setupSpot(spot)
		end
	end

	jobAction.OnServerEvent:Connect(function(player, action: unknown, arg: unknown)
		if not RateLimit.allow(player, "JobAction", 3) then
			return
		end
		if action == "take" and typeof(arg) == "string" then
			local ok, problem = JobService.take(player, arg)
			if not ok and problem then
				notify:FireClient(player, problem)
			end
		elseif action == "quit" then
			clearJob(player)
			notify:FireClient(player, "You quit your job.")
		end
	end)

	local function onPlayerAdded(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			-- Not on the way into Civilian: the Jobs menu sets the job right after the team
			if teamIdOf(player) ~= "Civilian" then
				clearJob(player)
			end
		end)
		player.CharacterAdded:Connect(function(character)
			routeLastPos[player] = nil -- a respawn is a server move
			-- Job picked from the menu before they had a body: the first leg starts where they spawn
			if routeTarget[player] and not routeFrom[player] then
				local root = character:WaitForChild("HumanoidRootPart", 10)
				if root and root:IsA("BasePart") and routeTarget[player] and not routeFrom[player] then
					routeFrom[player] = root.Position
				end
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastWork[player] = nil
		routeTarget[player] = nil
		routeIndex[player] = nil
		routeFrom[player] = nil
		routeDwell[player] = nil
		routeLegAt[player] = nil
		routeVoid[player] = nil
		routeLastPos[player] = nil
	end)

	-- Position sampler: while a player has a route target, a jump bigger than the vehicle could cover in 2 sample
	-- intervals (or JUMP_FLOOR) voids the current leg. MaxSpeed is studs/s (the client drives wheels at MaxSpeed/radius).
	-- Server moves (recovery, flip) set GraceUntil on the vehicle, which restarts the sampler.
	task.spawn(function()
		while true do
			task.wait(SAMPLE_INTERVAL)
			for player in routeTarget do
				local job = jobOf(player)
				local root = Util.rootOf(player)
				if not job or job.kind ~= "route" or not root then
					routeLastPos[player] = nil
					continue
				end
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				local seat = humanoid and humanoid.SeatPart
				local car = seat and seat.Parent
				local grace = if car then car:GetAttribute("GraceUntil") else nil
				local last = routeLastPos[player]
				routeLastPos[player] = root.Position
				if typeof(grace) == "number" and grace > os.clock() then
					continue
				end
				if last and not routeVoid[player] then
					local config = Vehicles.byId[job.vehicle or ""]
					local limit = math.max((if config then config.maxSpeed else 0) * SAMPLE_INTERVAL * 2, JUMP_FLOOR)
					local jump = (root.Position - last).Magnitude
					if jump > limit then
						routeVoid[player] = true
						ModerationService.logInteraction(player, `Route leg voided (position jump): {math.floor(jump)} studs in {SAMPLE_INTERVAL}s, limit {math.floor(limit)}`, nil)
					end
				end
			end
		end
	end)

	-- Check route arrivals
	task.spawn(function()
		local ticks = 0
		while true do
			task.wait(1)
			ticks += 1
			if ticks % 5 == 0 then
				-- Spot jobs: keep the marker on the nearest open spot (cooldowns end, players walk, respawn)
				for _, p in Players:GetPlayers() do
					if p:GetAttribute("Job") ~= nil then
						refreshSpotTarget(p)
					end
				end
			end
			for player, stop in routeTarget do
				local job = jobOf(player)
				if not job or job.kind ~= "route" then
					continue
				end
				local seat = drivingJobVehicle(player, job)
				if seat and (seat.Position - stop.Position).Magnitude < Jobs.STOP_RADIUS then
					-- Sit still at the stop for job.dwell seconds (loading / unloading). Driving through pays nothing,
					-- and leaving the stop starts the count over.
					if seat.AssemblyLinearVelocity.Magnitude <= Economy.ROUTE_DWELL_SPEED then
						local held = (routeDwell[player] or 0) + 1
						routeDwell[player] = held
						if held == 1 and (job.dwell or 0) > 1 then
							notify:FireClient(player, `Stay put for {job.dwell}s.`, 3)
						end
						if held >= (job.dwell or 0) then
							local rates = Economy.ROUTE_PAY[job.id]
							local from = routeFrom[player]
							local legDistance = if from then (stop.Position - from).Magnitude else 0
							local leg = if from then math.min(legDistance, Economy.ROUTE_MAX_LEG) else 600
							-- No leg can be driven faster than the vehicle's top speed (with margin). A client moving its own
							-- truck between stops fails this: no pay for the stop, logged, nothing else happens to them.
							local config = Vehicles.byId[job.vehicle or ""]
							local legStart = routeLegAt[player]
							local elapsed = if legStart then os.clock() - legStart else math.huge
							local minTime = if config and from then math.max(0, legDistance - Jobs.STOP_RADIUS) / (config.maxSpeed * ROUTE_SPEED_MARGIN) else 0
							if routeVoid[player] then
								notify:FireClient(player, "Stop not counted.")
							elseif elapsed < minTime then
								ModerationService.logInteraction(player, `Route stop refused (too fast): {math.floor(legDistance)} studs in {math.floor(elapsed)}s, min {math.ceil(minTime)}s`, nil)
								notify:FireClient(player, "That stop didn't count: you got there faster than the vehicle can drive.")
							else
								local pay = if rates then math.floor(rates.base + rates.perStud * leg + 0.5) else job.pay
								DataService.addCash(player, pay, "job")
								notify:FireClient(player, `Stop done: +${pay}`)
							end
							routeFrom[player] = stop.Position
							nextStop(player, job)
						end
					end
				else
					routeDwell[player] = nil
				end
			end
		end
	end)
end

return JobService
