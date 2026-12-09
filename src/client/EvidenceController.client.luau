--!strict
-- Evidence markers are only for law players. The server validates every collection; this just keeps the
-- little parts and their prompts out of everyone else's view.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"))

local player = Players.LocalPlayer

local function apply(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	local law = Util.isLaw(player)
	instance.LocalTransparencyModifier = if law then 0 else 1
	local prompt = instance:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = law
	end
end

local function refresh()
	for _, instance in CollectionService:GetTagged("EvidenceItem") do
		apply(instance)
	end
end

CollectionService:GetInstanceAddedSignal("EvidenceItem"):Connect(function(instance)
	task.defer(apply, instance)
end)
player:GetPropertyChangedSignal("Team"):Connect(refresh)
refresh()
