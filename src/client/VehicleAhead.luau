--!strict
-- "Is there a car ahead of me?" for the Tag and Stop actions (docs/UI_SPEC.md v2 point 4). A cheap cone check from the
-- patrol car you drive: another occupied vehicle within RANGE studs and inside a CONE-degree cone in front. Cached
-- and recomputed at most 4 times a second however often the HUD asks. It only decides whether the HUD shows the
-- shortcut; the keys always work and the server still decides what a tag or stop does.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InstanceMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InstanceMap"))

local VehicleAhead = {}

local RANGE = 75 -- studs
local CONE = math.rad(28) -- half angle
local REFRESH = 0.25

local player = Players.LocalPlayer
local seats: { [Model]: VehicleSeat } = InstanceMap() :: any
local noSeat: { [Model]: boolean } = InstanceMap() :: any
local cachedAt = -1
local cached = false

local function driverSeatOf(car: Model): VehicleSeat?
	local known = seats[car]
	if known then
		return known
	end
	if noSeat[car] then
		return nil
	end
	local found = car:FindFirstChildWhichIsA("VehicleSeat", true)
	if found then
		seats[car] = found
	else
		noSeat[car] = true
	end
	return found
end

local function compute(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local mySeat = humanoid and humanoid.SeatPart
	if not mySeat or not mySeat:IsA("VehicleSeat") then
		return false
	end
	local myCar = mySeat:FindFirstAncestorWhichIsA("Model")
	local origin = mySeat.Position
	local flat = Vector3.new(mySeat.CFrame.LookVector.X, 0, mySeat.CFrame.LookVector.Z)
	if flat.Magnitude < 0.1 then
		return false
	end
	local look = flat.Unit
	local cosLimit = math.cos(CONE)
	for _, car in CollectionService:GetTagged("OCVehicle") do
		if car ~= myCar and car:IsA("Model") then
			local seat = driverSeatOf(car)
			if seat and seat.Occupant ~= nil then
				local offset = seat.Position - origin
				local flatOffset = Vector3.new(offset.X, 0, offset.Z)
				local distance = flatOffset.Magnitude
				if distance > 4 and distance <= RANGE and flatOffset.Unit:Dot(look) >= cosLimit then
					return true
				end
			end
		end
	end
	return false
end

function VehicleAhead.check(): boolean
	local now = os.clock()
	if now - cachedAt >= REFRESH then
		cachedAt = now
		cached = compute()
	end
	return cached
end

return VehicleAhead
