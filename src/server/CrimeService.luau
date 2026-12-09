--!strict
-- Robberies, wanted status, citations (tickets) and the taser.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Charges = require(ReplicatedStorage.Shared.Charges)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local RateLimit = require(script.Parent.RateLimit)
local Economy = require(ReplicatedStorage.Shared.Economy)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)

local ROBBERY_COOLDOWN = 300 -- per store
local MIN_POLICE_TO_ROB = 1 -- ignored in Studio so you can test alone
local CITATION_RANGE = 14
local CITATION_TARGET_COOLDOWN = 60 -- one ticket per person per minute, from any officer
local TASER_RANGE = 40
local TASER_COOLDOWN = 5
local TASER_STUN = 4

local remotes = ReplicatedStorage.Remotes
local crimeAction = remotes.CrimeAction :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local CrimeService = {}

local lastTase: { [Player]: number } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function isLaw(player: Player): boolean
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	local config = if typeof(id) == "string" then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function policeOnline(): number
	local count = 0
	for _, p in Players:GetPlayers() do
		if isLaw(p) and p.Character then
			count += 1
		end
	end
	return count
end

function CrimeService.makeWanted(player: Player, reason: string)
	player:SetAttribute("WantedUntil", now() + Economy.WANTED_TIME)
	player:SetAttribute("WantedReason", reason)
end

-- Robberies ---------------------------------------------------------------------

local function setupRobbable(register: BasePart)
	local name = (register:GetAttribute("DisplayName") :: string?) or "Store"
	local payout = (register:GetAttribute("Payout") :: number?) or 500
	local hold = (register:GetAttribute("HoldTime") :: number?) or 8

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Rob"
	prompt.ObjectText = name
	prompt.HoldDuration = hold
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = register

	prompt.PromptButtonHoldBegan:Connect(function(player)
		-- The alarm trips as soon as someone starts the robbery
		-- One alarm per register per 30s, however many times someone taps the prompt
		if not isLaw(player) and prompt.Enabled and RateLimit.pair(`alarm:{register:GetFullName()}`, 30) then
			DispatchService.createCall("police", `Silent alarm: {name}`, register.Position, nil, false, "robbery", player)
		end
	end)

	prompt.Triggered:Connect(function(player)
		if isLaw(player) then
			notify:FireClient(player, "You're a cop.")
			return
		end
		if player:GetAttribute("Cuffed") or player:GetAttribute("JailUntil") then
			return
		end
		if not RunService:IsStudio() and policeOnline() < MIN_POLICE_TO_ROB then
			notify:FireClient(player, "Not enough police on duty to rob right now.")
			return
		end
		prompt.Enabled = false
		register:SetAttribute("CooldownUntil", now() + ROBBERY_COOLDOWN)
		DataService.addCash(player, payout)
		CrimeService.makeWanted(player, `Robbery: {name}`)
		notify:FireClient(player, `Took ${payout}. You're wanted. Lose the cops.`, 4)
		task.delay(ROBBERY_COOLDOWN, function()
			prompt.Enabled = true
		end)
	end)
end

-- Citations ------------------------------------------------------------------------

local function cite(officer: Player, target: Player, violationId: string)
	local violation = Charges.citationById[violationId]
	local a, b = rootOf(officer), rootOf(target)
	if not violation or not a or not b or target == officer or isLaw(target) then
		return
	end
	if (a.Position - b.Position).Magnitude > CITATION_RANGE then
		notify:FireClient(officer, "Get closer to write a ticket.")
		return
	end
	-- Officers don't get paid for tickets (no farming), and one person can't be stacked with fines
	if not RateLimit.pair(`cite:{target.UserId}`, CITATION_TARGET_COOLDOWN) then
		notify:FireClient(officer, `{target.DisplayName} was just ticketed. Give it a minute.`)
		return
	end
	local paid = DataService.takeUpTo(target, violation.fine)
	DataService.addCitation(target, violation.name, violation.fine)
	notify:FireClient(officer, `Cited {target.DisplayName}: {violation.name}.`)
	notify:FireClient(target, `Ticket from {officer.DisplayName}: {violation.name}. Fine ${violation.fine} (paid ${paid}).`, 5)
end

-- Taser ------------------------------------------------------------------------------

local function tase(officer: Player, target: Player)
	local a, b = rootOf(officer), rootOf(target)
	local officerCharacter = officer.Character
	local targetCharacter = target.Character
	if not a or not b or not officerCharacter or not targetCharacter or isLaw(target) then
		return
	end
	local tool = officerCharacter:FindFirstChildOfClass("Tool")
	if not tool or tool.Name ~= "Taser" then
		return
	end
	if (lastTase[officer] or 0) > now() - TASER_COOLDOWN then
		return
	end
	if (a.Position - b.Position).Magnitude > TASER_RANGE then
		notify:FireClient(officer, "Out of taser range.")
		return
	end
	-- Line of sight
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { officerCharacter }
	local result = workspace:Raycast(a.Position, b.Position - a.Position, params)
	if result and not result.Instance:IsDescendantOf(targetCharacter) then
		notify:FireClient(officer, "No clear shot.")
		return
	end
	lastTase[officer] = now()

	-- Yellow beam for a moment
	local a0 = Instance.new("Attachment")
	a0.Parent = a
	local a1 = Instance.new("Attachment")
	a1.Parent = b
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 230, 60))
	beam.Width0 = 0.15
	beam.Width1 = 0.15
	beam.FaceCamera = true
	beam.Parent = a
	Debris:AddItem(beam, 0.4)
	Debris:AddItem(a0, 0.4)
	Debris:AddItem(a1, 0.4)

	local humanoid = targetCharacter:FindFirstChildOfClass("Humanoid")
	if humanoid and not target:GetAttribute("Tased") then
		target:SetAttribute("Tased", true)
		humanoid.PlatformStand = true
		notify:FireClient(target, "You've been tased!")
		task.delay(TASER_STUN, function()
			target:SetAttribute("Tased", nil)
			-- Don't stand them back up if they're being escorted (escort uses PlatformStand too)
			if humanoid.Parent and not target:GetAttribute("EscortedBy") then
				humanoid.PlatformStand = false
			end
		end)
	end
end

local function makeTaser(): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Taser"
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool.ToolTip = "Click a suspect to tase them (40 studs)"
	tool:SetAttribute("TaserTool", true)
	return tool
end

-- Wiring ---------------------------------------------------------------------------------

local function onCrimeAction(player: Player, action: unknown, target: unknown, arg: unknown)
	if not RateLimit.allow(player, "CrimeAction", 5) then
		return
	end
	if not isLaw(player) or typeof(target) ~= "Instance" or not target:IsA("Player") then
		return
	end
	if action == "tase" then
		tase(player, target :: Player)
	elseif action == "cite" and typeof(arg) == "string" then
		cite(player, target :: Player, arg)
	end
end

function CrimeService.start()
	for _, register in CollectionService:GetTagged("Robbable") do
		if register:IsA("BasePart") then
			setupRobbable(register)
		end
	end
	CollectionService:GetInstanceAddedSignal("Robbable"):Connect(function(register)
		if register:IsA("BasePart") then
			setupRobbable(register)
		end
	end)

	crimeAction.OnServerEvent:Connect(onCrimeAction)

	-- Tasers go in every police loadout
	local loadouts = ServerStorage:WaitForChild("Loadouts")
	for _, config in TeamConfig.list do
		if config.isLaw then
			local kit = loadouts:FindFirstChild(config.id)
			if kit and not kit:FindFirstChild("Taser") then
				makeTaser().Parent = kit
			end
		end
	end

	-- Wanted status survives leaving and rejoining. Time left is frozen while offline.
	local function snapshot(player: Player, profile: DataService.Profile)
		local untilTime = player:GetAttribute("WantedUntil")
		local left = if typeof(untilTime) == "number" then untilTime - now() else 0
		local reason = player:GetAttribute("WantedReason")
		profile.wanted = {
			seconds = math.max(0, math.ceil(left)),
			reason = if typeof(reason) == "string" then reason else "",
		}
	end
	DataService.onLoaded(function(player, profile)
		if profile.wanted.seconds > 0 and player.Parent and player:GetAttribute("WantedUntil") == nil then
			player:SetAttribute("WantedUntil", now() + profile.wanted.seconds)
			player:SetAttribute("WantedReason", if profile.wanted.reason ~= "" then profile.wanted.reason else "Outstanding warrant")
			notify:FireClient(player, "You're still wanted from last time.", 5)
		end
		-- Keep the save current between autosaves too, in case the server goes down
		player:GetAttributeChangedSignal("WantedUntil"):Connect(function()
			local current = DataService.get(player)
			if current then
				snapshot(player, current)
			end
		end)
	end)
	DataService.onLeaving(snapshot)

	-- Clear expired wanted status
	task.spawn(function()
		while true do
			task.wait(5)
			local t = now()
			for _, p in Players:GetPlayers() do
				local untilTime = p:GetAttribute("WantedUntil")
				if typeof(untilTime) == "number" and untilTime <= t then
					p:SetAttribute("WantedUntil", nil)
					p:SetAttribute("WantedReason", nil)
					notify:FireClient(p, "You're no longer wanted.")
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(p)
		lastTase[p] = nil
	end)
end

return CrimeService
