--!strict
-- Streetlights glow from dusk to dawn, and only the ones near the camera (there are hundreds).
-- Only Brightness changes here. Enabled and Material belong to the server (outages and burnt-out bulbs).
-- Also runs a light mist over the fountain (tag "Fountain"): near only, less on phones, off on low graphics.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))
local UI = require(script.Parent:WaitForChild("UI"))

local ON_AT, OFF_AT = 18, 6.5
local DISTANCE = 450
local UPDATE_GAP = 0.5
local FOUNTAIN_RATE = 20 -- particles per second (8 when reduced)
local FOUNTAIN_RANGE = 120 -- studs
local SOFT_TEXTURE = "rbxasset://textures/particles/smoke_main.dds" -- ships with the engine

local original: { [Light]: number } = InstanceMap() :: any

-- Fountain mist -------------------------------------------------------------------

local mistAttachment = Instance.new("Attachment")
mistAttachment.Name = "FountainMist"
mistAttachment.Parent = workspace.Terrain
local mist = Instance.new("ParticleEmitter")
mist.Name = "Mist"
mist.Texture = SOFT_TEXTURE
mist.Color = ColorSequence.new(Color3.fromRGB(225, 238, 250))
mist.LightEmission = 0.1
mist.LightInfluence = 1
mist.Lifetime = NumberRange.new(2, 3)
mist.Speed = NumberRange.new(1.5, 3)
mist.SpreadAngle = Vector2.new(35, 35)
mist.Acceleration = Vector3.new(0, -1, 0)
mist.Rotation = NumberRange.new(0, 360)
mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) })
mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(1, 1) })
mist.Rate = FOUNTAIN_RATE
mist.Enabled = false
mist.Parent = mistAttachment

local fountain: BasePart? = nil
local function findFountain()
	fountain = nil
	for _, item in CollectionService:GetTagged("Fountain") do
		if item:IsA("BasePart") and item:IsDescendantOf(workspace) then
			fountain = item
			-- World height of the top of the part, whatever its rotation
			local cf = item.CFrame
			local half = (math.abs(cf.RightVector.Y) * item.Size.X + math.abs(cf.UpVector.Y) * item.Size.Y + math.abs(cf.LookVector.Y) * item.Size.Z) / 2
			mistAttachment.WorldPosition = cf.Position + Vector3.new(0, half, 0)
			break
		end
	end
end
findFountain()
CollectionService:GetInstanceAddedSignal("Fountain"):Connect(findFountain)
CollectionService:GetInstanceRemovedSignal("Fountain"):Connect(findFountain)

local function updateMist(from: Vector3)
	local f = fountain
	local tier = if f and f.Parent and (f.Position - from).Magnitude < FOUNTAIN_RANGE then UI.effectsTier() else 0
	mist.Rate = if tier == 1 then FOUNTAIN_RATE * 0.4 else FOUNTAIN_RATE
	mist.Enabled = tier > 0
end

while true do
	local camera = workspace.CurrentCamera
	if camera then
		local from = camera.CFrame.Position
		updateMist(from)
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
