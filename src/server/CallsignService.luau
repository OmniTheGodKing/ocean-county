--!strict
-- Four-digit callsigns for emergency services. One holder per number on the whole server, any agency.
-- Nothing in claim() yields, so two players asking at the same moment can't both get it.
-- Public like a rank: the Callsign player attribute. The last one used is saved and suggested next time.

local Players = game:GetService("Players")

local DataService = require(script.Parent.DataService)

local CallsignService = {}

local holders: { [string]: Player? } = {}
local heldBy: { [Player]: string } = {}

function CallsignService.isValid(callsign: unknown): boolean
	return typeof(callsign) == "string" and string.match(callsign, "^%d%d%d%d$") ~= nil
end

function CallsignService.of(player: Player): string?
	return heldBy[player]
end

-- Free, or already theirs
function CallsignService.isFree(player: Player, callsign: string): boolean
	local holder = holders[callsign]
	return holder == nil or holder == player
end

function CallsignService.release(player: Player)
	local current = heldBy[player]
	if current then
		holders[current] = nil
		heldBy[player] = nil
		player:SetAttribute("Callsign", nil)
	end
end

-- Takes the number and lets go of their old one. False if it's malformed or someone else has it.
function CallsignService.claim(player: Player, callsign: string): boolean
	if player.Parent ~= Players or not CallsignService.isValid(callsign) or not CallsignService.isFree(player, callsign) then
		return false
	end
	CallsignService.release(player)
	holders[callsign] = player
	heldBy[player] = callsign
	player:SetAttribute("Callsign", callsign)
	local profile = DataService.get(player)
	if profile then
		profile.settings.callsign = callsign
	end
	return true
end

-- A number for the menu to pre-fill: the one they hold, their last one, or a random free one.
-- Not reserved; claim() decides.
function CallsignService.suggest(player: Player): string
	local profile = DataService.get(player)
	local saved = heldBy[player] or (profile and profile.settings.callsign)
	if CallsignService.isValid(saved) and CallsignService.isFree(player, saved :: string) then
		return saved :: string
	end
	local pick: string
	repeat
		pick = tostring(math.random(1000, 9999))
	until holders[pick] == nil
	return pick
end

Players.PlayerRemoving:Connect(CallsignService.release)

return CallsignService
