--!strict
-- Night readability for people. Between lamps a character is a black silhouette because nothing lights it. This puts a very dim,
-- cool "moon and sky bounce" light on your own character and the nearest other players (client only, nobody else sees it, nothing
-- on the server). It is strongest on the darkest nights, fades out in daylight and under a roof, and never casts shadows. A real
-- light would be a hack too, so it stays small: range 8, brightness well under a streetlight's.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local LightState = require(script.Parent:WaitForChild("LightState"))

local RANGE = 8
local BRIGHTNESS = 0.55
local OTHERS_RADIUS = 45
local EVERY = 0.4

local localPlayer = Players.LocalPlayer
local fills: { PointLight } = {} -- fills[1] is yours, the rest follow the nearest others

local function fillFor(index: number): PointLight
	local existing: PointLight? = fills[index]
	if existing then
		return existing
	end
	do
		local fill = Instance.new("PointLight")
		fill.Name = "NightFill"
		fill.Color = Color3.fromRGB(176, 190, 225)
		fill.Range = RANGE
		fill.Shadows = false
		fill.Enabled = false
		fills[index] = fill
		return fill
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

local nearest: { { root: BasePart, dist: number } } = {}

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < EVERY then
		return
	end
	acc = 0
	local look = LightState.look
	local tier = LightState.tier
	local strength = if look then math.clamp((look.dark - 0.5) * 2, 0, 1) * (1 - LightState.covered) else 0
	local wanted = if strength > 0.02 then 1 + tier.fillOthers else 0

	local mine = rootOf(localPlayer)
	table.clear(nearest)
	if wanted > 1 and mine then
		for _, other in Players:GetPlayers() do
			local root = if other ~= localPlayer then rootOf(other) else nil
			if root then
				local d = (root.Position - mine.Position).Magnitude
				if d < OTHERS_RADIUS then
					table.insert(nearest, { root = root, dist = d })
				end
			end
		end
		table.sort(nearest, function(a, b)
			return a.dist < b.dist
		end)
	end

	for i = 1, 1 + tier.fillOthers do
		local fill = fillFor(i)
		local other = nearest[i - 1]
		local root = if i == 1 then mine elseif other then other.root else nil
		if root and i <= wanted then
			if fill.Parent ~= root then
				fill.Parent = root
			end
			fill.Brightness = BRIGHTNESS * strength
			fill.Enabled = true
		else
			fill.Enabled = false
		end
	end
end)
