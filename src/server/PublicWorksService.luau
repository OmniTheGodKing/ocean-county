--!strict
-- Shared plumbing for the Public Works job (Phase 4). PowerService (outages) and RoadService (debris, snow,
-- routine upkeep) own the work itself; this module gives them one way to
--   * check "is this player a Public Works worker on duty",
--   * build a server-validated hold prompt (job check, rate limit, real hold time, distance),
--   * pay a task once (IncidentService.claimReward per task kind, then cash, no payment for self-made work), and
--   * point a worker's waypoint at the nearest piece of work of the incident they accepted.
-- Public Works is the one civilian job here for utilities too (decision: utilities live in Public Works for now).
--
-- Anti-farm: every task is created by the environment (weather roll, director, admin test command), each task
-- pays once per incident+kind, and a prompt only counts if the hold was really held.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local Roles = require(ReplicatedStorage.Shared.Roles)
local Util = require(ReplicatedStorage.Shared.Util)

local HOLD_SLACK = 0.7 -- fraction of the prompt hold that must really have been held
local WORK_RANGE = 24 -- the worker must be this close to the work when the hold finishes
local PROMPT_RANGE = 14

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

export type TargetProvider = (Player, IncidentService.Incident) -> (Vector3?, string?)

local PublicWorksService = {}

local providers: { TargetProvider } = {}
local hasTarget: { [Player]: boolean } = {}

function PublicWorksService.isWorker(player: Player): boolean
	return Roles.roleOf(player) == "publicworks" and Util.rootOf(player) ~= nil
end

function PublicWorksService.onDutyCount(): number
	return #Roles.onDuty("publicworks")
end

-- Pays `amount` once for (incident, kind) to this worker. Returns whether they were paid.
function PublicWorksService.payTask(player: Player, incidentId: number, kind: string, amount: number): boolean
	if not IncidentService.claimReward(incidentId, player, kind) then
		return false
	end
	DataService.addCash(player, amount, "job")
	notify:FireClient(player, `+${amount}`)
	return true
end

-- A hold prompt that only a Public Works worker can complete. onDone runs after every server check passed.
-- anchor: the part the prompt sits on (also what the distance check uses).
function PublicWorksService.makePrompt(
	anchor: BasePart,
	actionText: string,
	objectText: string,
	hold: number,
	onDone: (Player) -> ()
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = hold
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_RANGE
	prompt:SetAttribute("Job", "PublicWorks") -- the client hides prompts for other jobs
	local began: { [Player]: number } = {}
	prompt.PromptButtonHoldBegan:Connect(function(player)
		began[player] = os.clock()
	end)
	prompt.Triggered:Connect(function(player)
		local start = began[player]
		began[player] = nil
		if not RateLimit.allow(player, "PublicWorksTask", 2, 1) then
			return
		end
		if not PublicWorksService.isWorker(player) then
			notify:FireClient(player, "Take the Public Works job at the Job Center first.")
			return
		end
		if not start or os.clock() - start < hold * HOLD_SLACK then
			return -- the prompt fired without the hold being held
		end
		local root = Util.rootOf(player)
		if not root or not anchor.Parent or (root.Position - anchor.Position).Magnitude > WORK_RANGE then
			notify:FireClient(player, "Stay close to the work.")
			return
		end
		onDone(player)
	end)
	prompt.Parent = anchor
	return prompt
end

-- A service adds one of these; given a worker and the incident they accepted it returns where to go
function PublicWorksService.addTargetProvider(fn: TargetProvider)
	table.insert(providers, fn)
end

local function updateWaypoint(player: Player)
	local target: Vector3? = nil
	local label = ""
	if PublicWorksService.isWorker(player) then
		local incident = IncidentService.assignedTo(player)
		if incident and incident.audience == "publicworks" then
			for _, provider in providers do
				local position, name = provider(player, incident)
				if position then
					target, label = position, name or "Work"
					break
				end
			end
		end
	end
	if target then
		player:SetAttribute("JobTarget", target)
		player:SetAttribute("JobTargetName", label)
		hasTarget[player] = true
	elseif hasTarget[player] then
		hasTarget[player] = nil
		player:SetAttribute("JobTarget", nil)
		player:SetAttribute("JobTargetName", nil)
	end
end

function PublicWorksService.start()
	Players.PlayerRemoving:Connect(function(player)
		hasTarget[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(2)
			for _, player in Players:GetPlayers() do
				updateWaypoint(player)
			end
		end
	end)
end

return PublicWorksService
