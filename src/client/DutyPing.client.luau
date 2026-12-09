--!strict
-- Duty heartbeat: tells the server "a human is at the controls" when any input happens (keyboard,
-- mouse, gamepad or touch), at most once per PING_EVERY seconds. The server only uses it to decide
-- whether duty time counts for pay (DataService), and rate-limits it. It carries no data.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local PING_EVERY = 30

local dutyPing = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DutyPing") :: RemoteEvent

local lastSent = 0.0
UserInputService.InputBegan:Connect(function()
	local now = os.clock()
	if now - lastSent >= PING_EVERY then
		lastSent = now
		dutyPing:FireServer()
	end
end)
