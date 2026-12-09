--!strict
-- Civilian jobs: taking / quitting a job, work spot prompts, and delivery-style routes.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local RateLimit = require(script.Parent.RateLimit)
local Jobs = require(ReplicatedStorage.Shared.Jobs)
local Util = require(ReplicatedStorage.Shared.Util)

local remotes = ReplicatedStorage.Remotes
local jobAction = remotes.JobAction :: RemoteEvent
local openMenu = remotes.OpenMenu :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local JobService = {}

local lastWork: { [Player]: { [Instance]: number } } = {}
local routeTarget: { [Player]: BasePart } = {}
local routeIndex: { [Player]: number } = {}

local teamIdOf = Util.teamIdOf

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
	-- Stable order so bus routes go the same way every lap
	table.sort(found, function(a, b)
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
		local i = ((routeIndex[player] or 0) % #stops) + 1
		routeIndex[player] = i
		stop = stops[i]
	else
		-- Random stop, but not the same one twice in a row
		repeat
			stop = stops[math.random(1, #stops)]
		until #stops == 1 or stop ~= routeTarget[player]
	end
	routeTarget[player] = stop
	player:SetAttribute("JobTarget", stop.Position)
	player:SetAttribute("JobTargetName", (stop:GetAttribute("DisplayName") :: string?) or stop.Name)
end

local function clearJob(player: Player)
	player:SetAttribute("Job", nil)
	player:SetAttribute("JobTarget", nil)
	player:SetAttribute("JobTargetName", nil)
	routeTarget[player] = nil
	routeIndex[player] = nil
end

local function takeJob(player: Player, jobId: string)
	local job = Jobs.byId[jobId]
	if not job or teamIdOf(player) ~= "Civilian" or CustodyState.isJailed(player) then
		return
	end
	clearJob(player)
	player:SetAttribute("Job", job.id)
	if job.kind == "route" then
		nextStop(player, job)
		notify:FireClient(player, `You're a {job.name}. Spawn the {job.vehicle} at a civilian vehicle pad (V) and follow the marker.`, 6)
	elseif job.kind == "tow" then
		notify:FireClient(player, `You're a {job.name}. Spawn the Tow Truck (V). Tow calls show on the calls board (C).`, 6)
	else
		notify:FireClient(player, `You're a {job.name}. Find the work spots and hold F.`, 5)
	end
end

local function setupSpot(spot: BasePart)
	local jobId = spot:GetAttribute("Job")
	local job = if typeof(jobId) == "string" then Jobs.byId[jobId] else nil
	if not job then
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
	prompt.Parent = spot
	prompt.Triggered:Connect(function(player)
		if player:GetAttribute("Job") ~= job.id then
			notify:FireClient(player, `Take the {job.name} job at the Job Center first.`)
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
			takeJob(player, arg)
		elseif action == "quit" then
			clearJob(player)
			notify:FireClient(player, "You quit your job.")
		end
	end)

	local function onPlayerAdded(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			clearJob(player)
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
	end)

	-- Check route arrivals
	task.spawn(function()
		while true do
			task.wait(1)
			for player, stop in routeTarget do
				local job = jobOf(player)
				if not job or job.kind ~= "route" then
					continue
				end
				local seat = drivingJobVehicle(player, job)
				if seat and (seat.Position - stop.Position).Magnitude < Jobs.STOP_RADIUS then
					DataService.addCash(player, job.pay, "job")
					notify:FireClient(player, `Stop done: +${job.pay}`)
					nextStop(player, job)
				end
			end
		end
	end)
end

return JobService
