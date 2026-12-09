--!strict
-- Building fires for OCFD. While a firefighter is on duty, a fire breaks out at a random
-- FireSpot every few minutes. Each fire has a few flames; hold F to put each one out.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local DispatchService = require(script.Parent.DispatchService)
local IncidentService = require(script.Parent.IncidentService)

local INTERVAL = 300 -- seconds between fires
local FLAMES = 3
local BURN_OUT = 600
local PAY = 200 -- per firefighter who helped

local notify = ReplicatedStorage.Remotes.Notify :: RemoteEvent

local FireService = {}
local burning: { [BasePart]: boolean } = {}

local function firefightersOnDuty(): number
	local count = 0
	for _, p in Players:GetPlayers() do
		local team = p.Team
		if team and team:GetAttribute("TeamId") == "OCFD" and p.Character then
			count += 1
		end
	end
	return count
end

function FireService.startFire(spot: BasePart?): boolean
	if not spot then
		local options = {}
		for _, s in CollectionService:GetTagged("FireSpot") do
			if s:IsA("BasePart") and not burning[s] then
				table.insert(options, s)
			end
		end
		if #options == 0 then
			return false
		end
		spot = options[math.random(1, #options)]
	end
	local origin = spot :: BasePart
	burning[origin] = true

	local folder = Instance.new("Folder")
	folder.Name = "ActiveFire"
	folder.Parent = workspace
	local helpers: { [Player]: boolean } = {}
	local remaining = FLAMES
	local incidentId: number? = nil

	local function finish(put_out: boolean)
		if not folder.Parent then
			return
		end
		folder:Destroy()
		burning[origin] = nil
		if incidentId then
			-- Everyone who put out a flame worked the call, board or not
			if put_out then
				for p in helpers do
					if p.Parent then
						IncidentService.assign(p, incidentId)
						IncidentService.setStatus(p, "onscene")
					end
				end
			end
			IncidentService.resolve(incidentId, if put_out then "Fire extinguished" else "Burned out", not put_out)
		end
		if put_out then
			for p in helpers do
				if p.Parent then
					DataService.addCash(p, PAY)
					notify:FireClient(p, `Fire's out. +${PAY}`)
				end
			end
		end
	end

	for i = 1, FLAMES do
		local angle = (i / FLAMES) * math.pi * 2
		local flame = Instance.new("Part")
		flame.Name = "Flame"
		flame.Anchored = true
		flame.CanCollide = false
		flame.Transparency = 1
		flame.Size = Vector3.new(4, 4, 4)
		flame.Position = origin.Position + Vector3.new(math.cos(angle) * 8, 2, math.sin(angle) * 8)
		flame.Parent = folder
		local fire = Instance.new("Fire")
		fire.Size = 12
		fire.Heat = 15
		fire.Parent = flame
		local smoke = Instance.new("Smoke")
		smoke.RiseVelocity = 8
		smoke.Opacity = 0.3
		smoke.Parent = flame
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 140, 40)
		light.Range = 20
		light.Brightness = 3
		light.Parent = flame

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Extinguish"
		prompt.ObjectText = "Fire"
		prompt.HoldDuration = 3
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 14
		prompt.Parent = flame
		prompt.Triggered:Connect(function(player)
			local team = player.Team
			if not team or team:GetAttribute("TeamId") ~= "OCFD" then
				notify:FireClient(player, "Call 911 (N). Leave it to the fire department.")
				return
			end
			helpers[player] = true
			flame:Destroy()
			remaining -= 1
			if remaining <= 0 then
				finish(true)
			end
		end)
	end

	incidentId = DispatchService.open({
		audience = "fire",
		category = "fire",
		priority = 1,
		text = "Structure fire reported",
		position = origin.Position,
	}).id
	task.delay(BURN_OUT, function()
		finish(false)
	end)
	return true
end

function FireService.start()
	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			if firefightersOnDuty() > 0 then
				FireService.startFire(nil)
			end
		end
	end)
end

return FireService
