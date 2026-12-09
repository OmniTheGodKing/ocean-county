--!strict
-- Body camera (blueprint 10.9). Roleplay recording indicator only: no video, nothing is saved.
-- Law and OCFD/OCEMS players can turn it on by hand or it starts by itself when they sit in a
-- vehicle with the lights or siren on. State is the player attribute BodyCam (boolean) so every
-- client can show the indicator. Events go into a session-only ring buffer for admins.
--
--   Client -> server:  BodyCam:FireServer("toggle")
--
-- Not hooked up: logging incident status changes. IncidentService.onChanged passes no arguments,
-- so there's no clean way to tell which incident or unit changed. Other services can call
-- BodyCamService.log(player, event, detail) themselves.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IncidentService = require(script.Parent.IncidentService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)

local MAX_ENTRIES = 300
local AUTO_REASON = "auto: lights/siren"

local bodyCam = ReplicatedStorage.Remotes.BodyCam :: RemoteEvent

local BodyCamService = {}

export type Entry = {
	t: number,
	userId: number,
	name: string,
	event: string,
	reason: string?,
	incident: string?,
}

local history: { Entry } = {}

local function eligible(player: Player): boolean
	return Util.isLaw(player) or Util.isMedic(player)
end

function BodyCamService.log(player: Player, event: string, detail: string?)
	local incident = IncidentService.assignedTo(player)
	table.insert(history, {
		t = os.time(),
		userId = player.UserId,
		name = player.Name,
		event = event,
		reason = detail,
		incident = if incident then incident.ref else nil,
	})
	while #history > MAX_ENTRIES do
		table.remove(history, 1)
	end
end

-- Newest last. Pass a userId to filter to one player.
function BodyCamService.recent(userId: number?, count: number): { Entry }
	local out: { Entry } = {}
	for i = #history, 1, -1 do
		if #out >= count then
			break
		end
		local entry = history[i]
		if userId == nil or entry.userId == userId then
			table.insert(out, 1, entry)
		end
	end
	return out
end

function BodyCamService.isOn(player: Player): boolean
	return player:GetAttribute("BodyCam") == true
end

local function setCam(player: Player, on: boolean, reason: string)
	if BodyCamService.isOn(player) == on then
		return
	end
	player:SetAttribute("BodyCam", if on then true else nil)
	BodyCamService.log(player, if on then "on" else "off", reason)
end

-- OCVehicle the player is driving/riding in, if any
local function vehicleOf(player: Player): Model?
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	if not seat or not seat:IsA("VehicleSeat") then
		return nil
	end
	local model = seat:FindFirstAncestorWhichIsA("Model")
	while model and not CollectionService:HasTag(model, "OCVehicle") do
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return model
end

local function isDead(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

function BodyCamService.start()
	bodyCam.OnServerEvent:Connect(function(player: Player, action: unknown)
		if not RateLimit.allow(player, "BodyCam", 2) then
			return
		end
		if action ~= "toggle" or not eligible(player) or isDead(player) then
			return
		end
		setCam(player, not BodyCamService.isOn(player), "manual")
	end)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			setCam(player, false, "respawned")
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end

	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local on = BodyCamService.isOn(player)
				if not eligible(player) then
					if on then
						setCam(player, false, "no longer on duty")
					end
				elseif isDead(player) then
					if on then
						setCam(player, false, "died")
					end
				elseif not on then
					local vehicle = vehicleOf(player)
					if vehicle and (vehicle:GetAttribute("Lights") == true or vehicle:GetAttribute("Siren") == true) then
						setCam(player, true, AUTO_REASON)
					end
				end
			end
		end
	end)
end

return BodyCamService
