--!strict
-- One place that answers "what role is this player working right now?".
-- Roles: "police" (any law team), "fire" (OCFD), "ems" (OCEMS), "tow" (Civilian with Job == "Tow"), "mechanic" (Civilian with Job == "Mechanic"), "publicworks" (Civilian with Job == "PublicWorks").

local Players = game:GetService("Players")

local Util = require(script.Parent.Util)

local Roles = {}

function Roles.roleOf(player: Player): string?
	local teamId = Util.teamIdOf(player)
	if not teamId then
		return nil
	end
	if Util.isLaw(player) then
		return "police"
	elseif teamId == "OCFD" then
		return "fire"
	elseif teamId == "OCEMS" then
		return "ems"
	elseif teamId == "Civilian" and player:GetAttribute("Job") == "Tow" then
		return "tow"
	elseif teamId == "Civilian" and player:GetAttribute("Job") == "Mechanic" then
		return "mechanic"
	elseif teamId == "Civilian" and player:GetAttribute("Job") == "PublicWorks" then
		return "publicworks"
	end
	return nil
end

-- Players with a character who are working this role
function Roles.onDuty(role: string): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player.Character and Roles.roleOf(player) == role then
			table.insert(list, player)
		end
	end
	return list
end

return Roles
