--!strict
-- Interior ceiling lights are only switched on near the player. The map has a couple of hundred of them, and every enabled light is
-- work for the renderer even when nobody is in the room. This client keeps its own copy of each light's Enabled value: a light is
-- on only when the camera is within its range plus a margin (so walking in never pops a lit room), otherwise off. Rooms keep their
-- authored look, nothing is changed on the server, and the lights come back exactly as authored.
--
-- Light leaking out through walls and windows onto the lawn and the trim is stopped by shadows: the nearest few lit lights
-- (tier.shadowedLights) cast shadows, so the walls block them. Everything farther is too far to see the leak.
--
-- Not touched: lights the server owns (streetlights, building lights, vehicle lights). Only lights under Map.Interiors.

local RunService = game:GetService("RunService")

local LightState = require(script.Parent:WaitForChild("LightState"))

local MARGIN = 40 -- studs past the light's own range where it is still kept on
local EVERY = 0.5

type Entry = { light: Light, part: BasePart, authored: boolean, range: number, shadowed: boolean, dist: number }
local entries: { Entry } = {}
local lit: { Entry } = {} -- reused each pass

local function add(item: Instance)
	local part = item.Parent
	if not part or not part:IsA("BasePart") then
		return
	end
	if item:IsA("PointLight") or item:IsA("SpotLight") then
		table.insert(entries, { light = item :: any, part = part, authored = item.Enabled, range = item.Range, shadowed = false, dist = math.huge })
	end
end

task.spawn(function()
	local map = workspace:WaitForChild("Map", 60)
	local folder = if map then map:WaitForChild("Interiors", 30) else nil
	if not folder then
		return
	end
	for _, item in folder:GetDescendants() do
		add(item)
	end
	folder.DescendantAdded:Connect(add)
end)

local function byDistance(a: Entry, b: Entry): boolean
	return a.dist < b.dist
end

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < EVERY then
		return
	end
	acc = 0
	local camera = LightState.cameraPos
	local tier = LightState.tier
	local scale = tier.interiorScale
	table.clear(lit)
	for i = #entries, 1, -1 do
		local e = entries[i]
		if not e.light.Parent then
			table.remove(entries, i)
		elseif e.authored then
			local dist = (e.part.Position - camera).Magnitude
			e.dist = dist
			local want = dist <= (e.range + MARGIN) * scale
			if e.light.Enabled ~= want then
				e.light.Enabled = want
			end
			if want then
				table.insert(lit, e)
			elseif e.shadowed then
				e.shadowed = false
				e.light.Shadows = false
			end
		end
	end
	table.sort(lit, byDistance)
	for i, e in lit do
		local want = i <= tier.shadowedLights
		if e.shadowed ~= want then
			e.shadowed = want
			e.light.Shadows = want
		end
	end
end)
