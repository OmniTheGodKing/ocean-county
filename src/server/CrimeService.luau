--!strict
-- Robberies, wanted status, citations (tickets) and the taser.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Charges = require(ReplicatedStorage.Shared.Charges)
local Crime = require(ReplicatedStorage.Shared.Crime)
local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local RateLimit = require(script.Parent.RateLimit)
local TeamConfig = require(ReplicatedStorage.Shared.TeamConfig)
local Util = require(ReplicatedStorage.Shared.Util)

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
local citedCallbacks: { (Player, Player, string, string) -> () } = {}

local now = Util.now

local isLaw = Util.isLaw

local rootOf = Util.rootOf

local function policeOnline(): number
	local count = 0
	for _, p in Players:GetPlayers() do
		if isLaw(p) and p.Character then
			count += 1
		end
	end
	return count
end

-- Wanted levels 1-4 (blueprint 8). Never lowers an existing level; time resets to the level's length.
function CrimeService.makeWanted(player: Player, reason: string, level: number?)
	local current = player:GetAttribute("WantedLevel")
	local untilTime = player:GetAttribute("WantedUntil")
	local stillWanted = typeof(untilTime) == "number" and untilTime > now()
	local newLevel = math.clamp(level or 1, 1, Crime.MAX_LEVEL)
	if stillWanted and typeof(current) == "number" then
		newLevel = math.max(newLevel, current)
	end
	player:SetAttribute("WantedLevel", newLevel)
	player:SetAttribute("WantedUntil", now() + Crime.wantedSeconds(newLevel))
	player:SetAttribute("WantedReason", reason)
end

local function addRep(player: Player, amount: number)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local before = Crime.titleFor(profile.rep)
	profile.rep += amount
	local after = Crime.titleFor(profile.rep)
	player:SetAttribute("CrimeTitle", after)
	if after and after ~= before then
		notify:FireClient(player, `Word on the street: you're a {after}.`, 5)
	end
end

-- Only one major event (warehouse, bank) at a time per server
local majorActive: BasePart? = nil

local function tierOf(register: BasePart): Crime.Tier
	local id = register:GetAttribute("Tier")
	if typeof(id) == "string" and Crime.tiers[id] then
		return Crime.tiers[id]
	end
	-- Older maps only set Payout; guess the tier from it
	local payout = (register:GetAttribute("Payout") :: number?) or 0
	return if payout >= 2000 then Crime.tiers.bank elseif payout >= 1500 then Crime.tiers.warehouse elseif payout >= 800 then Crime.tiers.commercial else Crime.tiers.store
end

-- Robberies ---------------------------------------------------------------------

local function setupRobbable(register: BasePart)
	local name = (register:GetAttribute("DisplayName") :: string?) or "Store"
	local tier = tierOf(register)
	local payout = (register:GetAttribute("Payout") :: number?) or tier.reward
	local hold = (register:GetAttribute("HoldTime") :: number?) or tier.hold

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
			DispatchService.createCall("police", `Silent alarm: {name} ({tier.name})`, register.Position, nil, tier.major, "robbery", player)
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
		if not RunService:IsStudio() and policeOnline() < tier.minPolice then
			notify:FireClient(player, `Need {tier.minPolice} police on duty to hit a {string.lower(tier.name)}.`)
			return
		end
		if tier.major and majorActive and majorActive ~= register then
			notify:FireClient(player, "Another big job is already going down. Wait it out.")
			return
		end
		prompt.Enabled = false
		register:SetAttribute("CooldownUntil", now() + tier.cooldown)
		if tier.major then
			majorActive = register
			task.delay(300, function()
				if majorActive == register then
					majorActive = nil
				end
			end)
		end
		DataService.addCash(player, payout, "robbery")
		CrimeService.makeWanted(player, `Robbery: {name}`, tier.wantedLevel)
		addRep(player, tier.rep)
		notify:FireClient(player, `Took ${payout}. Wanted level {player:GetAttribute("WantedLevel")}. Lose the cops.`, 4)
		task.delay(tier.cooldown, function()
			prompt.Enabled = true
		end)
	end)
end

-- Citations ------------------------------------------------------------------------

-- fn(officer, target, citationId, violationName) runs after a ticket is written
function CrimeService.onCited(fn: (Player, Player, string, string) -> ())
	table.insert(citedCallbacks, fn)
end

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
	local paid = DataService.takeUpTo(target, violation.fine, "citation")
	local citationId = "CT-" .. string.upper(string.sub(HttpService:GenerateGUID(false), 1, 6))
	DataService.addCitation(target, violation.name, violation.fine, citationId)
	notify:FireClient(officer, `Cited {target.DisplayName}: {violation.name} ({citationId}).`)
	notify:FireClient(target, `Ticket from {officer.DisplayName}: {violation.name}. Fine ${violation.fine} (paid ${paid}).`, 5)
	for _, fn in citedCallbacks do
		task.spawn(fn, officer, target, citationId, violation.name)
	end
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
		local level = player:GetAttribute("WantedLevel")
		profile.wantedLevel = if left > 0 and typeof(level) == "number" then level else 0
	end
	DataService.onLoaded(function(player, profile)
		player:SetAttribute("CrimeTitle", Crime.titleFor(profile.rep))
		if profile.wanted.seconds > 0 and player.Parent and player:GetAttribute("WantedUntil") == nil then
			player:SetAttribute("WantedLevel", math.max(1, profile.wantedLevel))
			player:SetAttribute("WantedUntil", now() + profile.wanted.seconds)
			player:SetAttribute("WantedReason", if profile.wanted.reason ~= "" then profile.wanted.reason else "Outstanding warrant")
			notify:FireClient(player, "You're still wanted from last time.", 5)
		end
		-- Keep the save current between autosaves too, in case the server goes down
		player:GetAttributeChangedSignal("WantedUntil"):Connect(function()
			-- Anything that clears wanted (booking, admin, expiry) clears the level too
			if player:GetAttribute("WantedUntil") == nil then
				player:SetAttribute("WantedLevel", nil)
			end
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
