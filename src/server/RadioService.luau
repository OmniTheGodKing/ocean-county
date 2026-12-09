--!strict
-- Agency radio: typed messages and one-tap presets on channels (shared/Radio.luau).
-- Presets also set the unit's status, which shows on the dispatch board.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local CustodyState = require(script.Parent.CustodyState)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local Radio = require(ReplicatedStorage.Shared.Radio)
local Util = require(ReplicatedStorage.Shared.Util)

local remotes = ReplicatedStorage.Remotes
local radioSend = remotes.RadioSend :: RemoteEvent
local radioMessage = remotes.RadioMessage :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local RadioService = {}

local teamIdOf = Util.teamIdOf

local function filter(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

-- Sends a line to everyone who can hear the channel. `from` = nil for system messages.
function RadioService.broadcast(channelId: string, text: string, from: Player?)
	local channel = Radio.channelById[channelId]
	if not channel then
		return
	end
	local payload = {
		channel = channelId,
		from = if from then from.DisplayName else "Dispatch",
		unit = if from then (from:GetAttribute("UnitStatus") :: string?) else nil,
		text = text,
		t = workspace:GetServerTimeNow(),
	}
	for _, player in Players:GetPlayers() do
		if Radio.canUse(teamIdOf(player), channelId) then
			radioMessage:FireClient(player, payload)
		end
	end
end

local INCIDENT_STATUSES = { enroute = true, onscene = true, transporting = true }

local function onSend(player: Player, channelId: unknown, kind: unknown, body: unknown)
	if not RateLimit.allow(player, "Radio", 1, 2) then
		notify:FireClient(player, "Radio: wait a moment.")
		return
	end
	if typeof(channelId) ~= "string" or not Radio.canUse(teamIdOf(player), channelId) then
		return
	end
	if player:GetAttribute("Cuffed") or CustodyState.isJailed(player) then
		return
	end

	if kind == "preset" then
		local preset = if typeof(body) == "string" then Radio.presetById[body] else nil
		if not preset then
			return
		end
		if preset.status then
			ProgressionService.noteRadioStatus(player) -- field training
			player:SetAttribute("UnitStatus", preset.status)
			if INCIDENT_STATUSES[preset.status] then
				IncidentService.setStatus(player, preset.status :: IncidentService.UnitStatus)
			end
		end
		RadioService.broadcast(channelId, preset.text, player)
	elseif kind == "text" and typeof(body) == "string" then
		local text = string.sub(body, 1, Radio.MAX_LENGTH)
		if #string.gsub(text, "%s", "") < 2 then
			return
		end
		local clean = filter(text, player)
		if not clean then
			notify:FireClient(player, "Radio: couldn't send that.")
			return
		end
		RadioService.broadcast(channelId, clean, player)
	end
end

function RadioService.start()
	radioSend.OnServerEvent:Connect(onSend)

	-- New shift: emergency units start available, everyone else has no status
	local function watch(player: Player)
		player:GetPropertyChangedSignal("Team"):Connect(function()
			local teamId = teamIdOf(player)
			player:SetAttribute("UnitStatus", if Radio.canUse(teamId, "County") then "available" else nil)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	-- Big incidents go out countywide so every agency hears them
	IncidentService.onCreated(function(incident)
		if incident.priority == 1 then
			RadioService.broadcast("County", `{incident.ref} P1: {incident.text}`, nil)
		end
	end)
end

return RadioService
