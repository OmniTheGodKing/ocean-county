--!strict
-- Streetlights glow from dusk to dawn, and only the ones near the camera (there are hundreds).
-- Only Brightness changes here. Enabled and Material belong to the server (outages and burnt-out bulbs).

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local ON_AT, OFF_AT = 18, 6.5
local DISTANCE = 450
local UPDATE_GAP = 0.5

local original: { [Light]: number } = InstanceMap() :: any

while true do
	local camera = workspace.CurrentCamera
	if camera then
		local from = camera.CFrame.Position
		local dark = Lighting.ClockTime >= ON_AT or Lighting.ClockTime < OFF_AT
		for _, lamp in CollectionService:GetTagged("Streetlight") do
			if not lamp:IsA("BasePart") then
				continue
			end
			local glow = lamp:FindFirstChildWhichIsA("Light")
			if not glow then
				continue
			end
			local full = original[glow]
			if not full then
				full = glow.Brightness
				original[glow] = full
			end
			local want = if dark and (lamp.Position - from).Magnitude < DISTANCE then full else 0
			if glow.Brightness ~= want then
				glow.Brightness = want
			end
		end
	end
	task.wait(UPDATE_GAP)
end
