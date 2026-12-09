--!strict
-- Small helpers used all over the server (and fine on the client too).

local TeamConfig = require(script.Parent.TeamConfig)

local Util = {}

-- Shared server clock; matches what clients see from workspace:GetServerTimeNow()
function Util.now(): number
	return workspace:GetServerTimeNow()
end

-- The player's team id ("GPD", "Civilian", ...) or nil
function Util.teamIdOf(player: Player): string?
	local team = player.Team
	local id = team and team:GetAttribute("TeamId")
	return if typeof(id) == "string" then id else nil
end

function Util.isLaw(player: Player): boolean
	local id = Util.teamIdOf(player)
	local config = if id then TeamConfig.byId[id] else nil
	return config ~= nil and config.isLaw
end

-- Fire and EMS can treat and revive
function Util.isMedic(player: Player): boolean
	local id = Util.teamIdOf(player)
	return id == "OCEMS" or id == "OCFD"
end

function Util.rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

return Util
