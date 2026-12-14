--!strict
-- Radio (system 4): the server owns each player's channel, validates every request, keeps the log lines,
-- and tells VoiceService who talks to whom. Channels live in shared/Radio.luau.
--
-- Remotes: RadioSend (typed text and presets), RadioMessage (log lines to clients),
-- VoiceMode (everything else: channel, mic, deafen, VC radio, location, panic, talking; state back).
--
-- Public functions:
--   RadioService.broadcast(channelId, text, from?, options?)  old ids still work (County = Primary, agency ids = Team)
--   RadioService.watchlist(text)                              BOLO / vehicle notice on Watchlist (law only)
--   RadioService.channelOf(player) -> string?                 their current channel, nil = No Channel

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local CustodyState = require(script.Parent.CustodyState)
local DataService = require(script.Parent.DataService)
local IncidentService = require(script.Parent.IncidentService)
local ProgressionService = require(script.Parent.ProgressionService)
local RateLimit = require(script.Parent.RateLimit)
local VoiceService = require(script.Parent.VoiceService)
local Radio = require(ReplicatedStorage.Shared.Radio)
local Util = require(ReplicatedStorage.Shared.Util)

local remotes = ReplicatedStorage.Remotes
local radioSend = remotes.RadioSend :: RemoteEvent
local radioMessage = remotes.RadioMessage :: RemoteEvent
local voiceMode = remotes.VoiceMode :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

-- Places is written by another system; load it safely and fall back to a plain position
local placesOk, Places = pcall(function()
	return require(ReplicatedStorage.Shared.Places)
end)

local RadioService = {}

local teamIdOf = Util.teamIdOf

type State = {
	channel: string?, -- nil = No Channel
	mic: boolean, -- radio mic wanted (N)
	deaf: boolean,
	vcRadio: boolean, -- take part in radio voice (hear and speak). Off = text only.
	talkingAt: number, -- last "talking" report, os.clock
}

local states: { [Player]: State } = {}

local TALK_TIMEOUT = 3 -- the client re-sends every 2s while talking

local function jobOf(player: Player): string?
	local job = player:GetAttribute("Job")
	return if typeof(job) == "string" then job else nil
end

local function hasRadio(player: Player): boolean
	return Radio.hasRadio(teamIdOf(player), jobOf(player))
end

local function canUseChannel(player: Player, channelId: string): boolean
	return Radio.canUse(teamIdOf(player), channelId, jobOf(player))
end

-- What voice is routed by. Every agency has its own Team channel, so the agency is part of the key
local function voiceKey(player: Player, channel: string?): string?
	return if channel == "Team" then `Team:{teamIdOf(player) or ""}` else channel
end

-- Cuffed, jailed or downed players can't transmit on the radio
local function isLocked(player: Player): boolean
	return player:GetAttribute("Cuffed") == true or player:GetAttribute("Downed") == true or CustodyState.isJailed(player)
end

local function filter(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

-- State to the client and the audio routes to VoiceService ---------------------------------

local function pushState(player: Player)
	local s = states[player]
	if not s then
		return
	end
	voiceMode:FireClient(player, "state", {
		channel = s.channel,
		mic = s.mic,
		deaf = s.deaf,
		vcRadio = s.vcRadio,
		voice = VoiceService.hasVoice(player),
		locked = isLocked(player),
		radio = hasRadio(player),
	})
end

local function transmitting(player: Player, s: State): boolean
	return s.mic and s.channel ~= nil and s.vcRadio and hasRadio(player) and not isLocked(player) and VoiceService.hasVoice(player)
end

local function applyRoute(player: Player)
	local s = states[player]
	if not s then
		return
	end
	local on = transmitting(player, s)
	local key = voiceKey(player, s.channel)
	VoiceService.setRoute(player, if on then key else nil, if s.vcRadio and not s.deaf then key else nil)
	player:SetAttribute("OnRadio", if on then true else nil)
	if on then
		player:SetAttribute("Talking", nil) -- radio talk never shows a bubble
	end
end

-- A change to channel, team, job or lock state: fix up anything that is no longer allowed, then re-route
local function revalidate(player: Player)
	local s = states[player]
	if not s then
		return
	end
	local changed = false
	if s.channel and not canUseChannel(player, s.channel) then
		s.channel = nil
		changed = true
	end
	if s.mic and (s.channel == nil or isLocked(player) or not hasRadio(player)) then
		s.mic = false
		changed = true
	end
	applyRoute(player)
	if changed then
		pushState(player)
	end
end

-- Log lines -------------------------------------------------------------------------------------

export type BroadcastOptions = {
	p1: boolean?, -- shown to every radio user, even on No Channel
	waypoint: Vector3?, -- listeners get a temporary marker here
}

-- Sends a line to everyone listening to the channel. `from` = nil for system lines ([DISPATCH]).
-- Old ids: "County" = Primary, agency ids = that agency's Team channel.
function RadioService.broadcast(channelId: string, text: string, from: Player?, options: BroadcastOptions?)
	local id, agency = Radio.resolve(channelId)
	if not id then
		return
	end
	if id == "Team" and not agency then
		agency = if from then teamIdOf(from) else nil -- Team traffic never leaves the sender's agency
		if not agency then
			return
		end
	end
	local p1 = options ~= nil and options.p1 == true
	local callsign = if from then from:GetAttribute("Callsign") else nil
	local payload = {
		channel = id,
		system = from == nil,
		from = if from then from.DisplayName else "DISPATCH",
		callsign = if typeof(callsign) == "string" then callsign else nil,
		unit = if from then (from:GetAttribute("UnitStatus") :: string?) else nil,
		text = text,
		t = workspace:GetServerTimeNow(),
		p1 = p1,
		waypoint = if options then options.waypoint else nil,
	}
	for _, player in Players:GetPlayers() do
		local s = states[player]
		if not s or not hasRadio(player) then
			continue
		end
		local listening = s.channel == id and canUseChannel(player, id) and (agency == nil or teamIdOf(player) == agency)
		if listening or p1 then
			radioMessage:FireClient(player, payload)
		end
	end
end

-- Other systems call this for BOLO and vehicle notices. Law players listening to Watchlist see it.
function RadioService.watchlist(text: string)
	RadioService.broadcast("Watchlist", text, nil)
end

function RadioService.channelOf(player: Player): string?
	local s = states[player]
	return if s then s.channel else nil
end

-- Remote handlers ---------------------------------------------------------------------------------

local INCIDENT_STATUSES = { enroute = true, onscene = true, transporting = true }

local function onSend(player: Player, channelId: unknown, kind: unknown, body: unknown)
	if not RateLimit.allow(player, "Radio", 1, 2) then
		notify:FireClient(player, "Radio: wait a moment.")
		return
	end
	local s = states[player]
	if not s or typeof(channelId) ~= "string" or not hasRadio(player) then
		return
	end
	-- The server owns the channel: the client may only send on the one it is on
	if s.channel == nil then
		notify:FireClient(player, Radio.NO_CHANNEL_PROMPT)
		return
	end
	if channelId ~= s.channel or not canUseChannel(player, s.channel) then
		return
	end
	if isLocked(player) then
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
		RadioService.broadcast(s.channel, preset.text, player)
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
		RadioService.broadcast(s.channel, clean, player)
	end
end

local function describeSpot(position: Vector3): string
	if placesOk then
		local ok, text = pcall(function()
			local p = Places :: any
			return p.format(p.describe(position))
		end)
		if ok and typeof(text) == "string" and text ~= "" then
			return text
		end
	end
	return string.format("near %d, %d", math.floor(position.X), math.floor(position.Z))
end

local function sendLocation(player: Player, s: State)
	local root = Util.rootOf(player)
	if not root or s.channel == nil or not canUseChannel(player, s.channel) or isLocked(player) then
		return
	end
	local ready = RateLimit.cooldown(player, "RadioLocation", 5)
	if not ready then
		return
	end
	-- Position and street come from the server, never from the client
	RadioService.broadcast(s.channel, `Location: {describeSpot(root.Position)}`, player, { waypoint = root.Position })
end

local function onVoiceMode(player: Player, action: unknown, value: unknown)
	if not RateLimit.allow(player, "VoiceMode", 10, 2) then
		return
	end
	local s = states[player]
	if not s or typeof(action) ~= "string" then
		return
	end

	if action == "sync" then
		pushState(player)
	elseif action == "channel" then
		-- A channel id, or false / nil for No Channel. Pressing the same tab again leaves the channel.
		if typeof(value) == "string" then
			if Radio.channelById[value] and canUseChannel(player, value) then
				s.channel = if s.channel == value then nil else value
			end
		elseif value == false or value == nil then
			s.channel = nil
		else
			return
		end
		revalidate(player)
		pushState(player)
	elseif action == "mic" then
		if typeof(value) ~= "boolean" then
			return
		end
		if value then
			if not hasRadio(player) then
				return
			elseif s.channel == nil then
				notify:FireClient(player, Radio.NO_CHANNEL_PROMPT)
			elseif isLocked(player) then
				notify:FireClient(player, "You can't use the radio right now.")
			else
				s.mic = true
			end
		else
			s.mic = false
		end
		revalidate(player)
		pushState(player)
	elseif action == "deaf" and typeof(value) == "boolean" then
		s.deaf = value
		revalidate(player)
		pushState(player)
	elseif action == "vcradio" and typeof(value) == "boolean" then
		s.vcRadio = value
		local profile = DataService.get(player)
		if profile then
			profile.radioVoice = value
		end
		revalidate(player)
		pushState(player)
	elseif action == "location" then
		sendLocation(player, s)
	elseif action == "talking" and typeof(value) == "boolean" then
		-- Reported by the speaker's own client (the server can't hear audio). Only a speech bubble depends on it.
		if value and not transmitting(player, s) then
			s.talkingAt = os.clock()
			player:SetAttribute("Talking", true)
		else
			player:SetAttribute("Talking", nil)
		end
	elseif action == "panic" then
		-- Every responder's panic opens a police call through DispatchAction "panic". Fire and EMS don't see
		-- police calls, so their own people also get a P1 line on the radio.
		local teamId = teamIdOf(player)
		local root = Util.rootOf(player)
		if (teamId == "OCFD" or teamId == "OCEMS") and root and not isLocked(player) then
			local ready = RateLimit.cooldown(player, "RadioPanic", 15)
			if ready then
				local callsign = player:GetAttribute("Callsign")
				local who = if typeof(callsign) == "string" then `[{callsign}] {player.DisplayName}` else player.DisplayName
				RadioService.broadcast(
					"Primary",
					`PANIC: {who} needs assistance at {describeSpot(root.Position)}`,
					nil,
					{ p1 = true, waypoint = root.Position }
				)
			end
		end
	end
end

local function watch(player: Player)
	states[player] = { channel = nil, mic = false, deaf = false, vcRadio = true, talkingAt = 0 }

	-- Switching teams (or jobs) drops a channel you can no longer use, and gives emergency units a fresh status
	local function onTeamOrJob()
		player:SetAttribute("UnitStatus", if teamIdOf(player) and Radio.canUse(teamIdOf(player), "Primary", jobOf(player)) then "available" else nil)
		player:SetAttribute("Talking", nil)
		revalidate(player)
		pushState(player)
	end
	player:GetPropertyChangedSignal("Team"):Connect(onTeamOrJob)
	player:GetAttributeChangedSignal("Job"):Connect(function()
		revalidate(player)
		pushState(player)
	end)
	for _, attribute in { "Cuffed", "Downed", "InCustody", "HasVoice" } do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			revalidate(player)
			pushState(player)
		end)
	end
	-- Respawn: nothing is carried on the character, but the client re-syncs
	player.CharacterAdded:Connect(function()
		player:SetAttribute("Talking", nil)
		revalidate(player)
		pushState(player)
	end)
	task.defer(pushState, player)
end

function RadioService.start()
	-- VoiceService.start is called from Main
	radioSend.OnServerEvent:Connect(onSend)
	voiceMode.OnServerEvent:Connect(onVoiceMode)

	DataService.onLoaded(function(player, profile)
		local s = states[player]
		if s then
			s.vcRadio = profile.radioVoice
			revalidate(player)
			pushState(player)
		end
	end)
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	-- Talking flag times out if the client stops reporting; jail release has no attribute signal worth
	-- trusting for every path, so lock state is re-checked here too.
	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for player, s in states do
				if player:GetAttribute("Talking") and now - s.talkingAt > TALK_TIMEOUT then
					player:SetAttribute("Talking", nil)
				end
				if s.mic and isLocked(player) then
					revalidate(player)
				end
			end
		end
	end)

	-- Big incidents go out on Primary, and to everyone with a radio even on No Channel
	IncidentService.onCreated(function(incident)
		if incident.priority == 1 then
			RadioService.broadcast("Primary", `{incident.ref} P1: {incident.text}`, nil, { p1 = true })
		end
	end)
end

return RadioService
