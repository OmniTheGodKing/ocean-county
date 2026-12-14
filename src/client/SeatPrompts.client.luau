--!strict
-- A car has a door prompt on every seat and they overlap, so Roblox would pick one by camera angle. This keeps only the
-- closest free seat's prompt in reach: stand at the driver's door and F drives, stand at a back door and F rides.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local NEAR = 45 -- studs; cars further away than this are skipped
local reach: { [ProximityPrompt]: number } = {} -- the distance the server gave each prompt

while true do
	task.wait(0.15)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		for prompt in reach do
			if not prompt:IsDescendantOf(workspace) then
				reach[prompt] = nil
			end
		end
		for _, car in CollectionService:GetTagged("OCVehicle") do
			if car:IsA("Model") and (car:GetPivot().Position - root.Position).Magnitude < NEAR then
				local closest: ProximityPrompt? = nil
				local best = math.huge
				local prompts: { ProximityPrompt } = {}
				for _, seat in car:GetChildren() do
					if seat:IsA("Seat") or seat:IsA("VehicleSeat") then
						local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
						if prompt then
							reach[prompt] = reach[prompt] or prompt.MaxActivationDistance
							table.insert(prompts, prompt)
							local distance = (seat.Position - root.Position).Magnitude
							if prompt.Enabled and distance < best then
								closest, best = prompt, distance
							end
						end
					end
				end
				for _, prompt in prompts do
					local wanted = if prompt == closest then reach[prompt] else 0
					if prompt.MaxActivationDistance ~= wanted then
						prompt.MaxActivationDistance = wanted
					end
				end
			end
		end
	end
end
