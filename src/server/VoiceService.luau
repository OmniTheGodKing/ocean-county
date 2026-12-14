--!strict
-- Voice over the radio or to people nearby (system 4), built on the Audio API.
--
-- Needs VoiceChatService.UseAudioApi = Enabled and EnableDefaultVoice = false, and
-- SoundService.DefaultListenerLocation = Camera (see default.project.json). With the default setup off
-- this file makes the objects itself:
--   per player:  AudioDeviceInput (mic, under the Player, Player = them)
--                AudioEmitter under their HumanoidRootPart, wired from the mic  (proximity)
--                AudioFilter chain (highpass, lowpass) wired from the mic       (radio sound)
--                AudioDeviceOutput with Player = them                           (radio you hear)
--   radio on: the proximity wire is removed and the chain is wired to the output of every player who
--   is listening to the same channel. Nobody next to you hears you unless they are on the channel too.
-- All audio is processed on clients; the server only builds and edits the wiring, and it is the only
-- place that does. RadioService tells this file who transmits and who listens (VoiceService.setRoute).

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local VoiceChatService = game:GetService("VoiceChatService")

local VoiceService = {}

type Rig = {
	input: AudioDeviceInput?,
	emitter: AudioEmitter?,
	proxWire: Wire?,
	folder: Folder, -- holds the filter chain and every radio wire from this player
	chainIn: AudioFilter,
	chainOut: AudioFilter,
	output: AudioDeviceOutput, -- what this player hears the radio through
	radioWires: { [Player]: Wire },
}

type Route = { transmit: string?, listen: string? }

local root = Instance.new("Folder")
root.Name = "RadioAudio"

local rigs: { [Player]: Rig } = {}
local routes: { [Player]: Route } = {}
local dirty = false

-- Proximity voice rolloff: the same curve the old default voice used (7 to 80 studs)
local MIN_DISTANCE = 7
local MAX_DISTANCE = 80

local function buildCurve(): { [number]: number }
	local curve: { [number]: number } = {}
	for d = MIN_DISTANCE, MAX_DISTANCE, 2 do
		curve[d] = ((d - MIN_DISTANCE) - (MAX_DISTANCE - MIN_DISTANCE)) ^ 2 / (MAX_DISTANCE - MIN_DISTANCE) ^ 2
	end
	curve[MAX_DISTANCE] = 0
	return curve
end
local CURVE = buildCurve()

local function wire(source: Instance, target: Instance, parent: Instance): Wire
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = parent
	return w
end

-- True if Roblox says this player can use voice (age and ID checked, opted in)
function VoiceService.hasVoice(player: Player): boolean
	local rig = rigs[player]
	return rig ~= nil and rig.input ~= nil
end

local function reconcile(speaker: Player)
	local rig = rigs[speaker]
	if not rig or not rig.input then
		return
	end
	local route = routes[speaker]
	local channel = route and route.transmit

	-- Proximity: on unless they are transmitting on the radio
	if channel then
		if rig.proxWire then
			rig.proxWire:Destroy()
			rig.proxWire = nil
		end
	elseif rig.emitter and rig.emitter.Parent and not (rig.proxWire and rig.proxWire.Parent) then
		rig.proxWire = wire(rig.input, rig.emitter, rig.emitter)
	end

	-- Radio: one wire from the chain to each listener's output
	for listener, w in rig.radioWires do
		local theirRoute = routes[listener]
		local keep = channel ~= nil and rigs[listener] ~= nil and theirRoute ~= nil and theirRoute.listen == channel and listener.Parent == Players
		if not keep then
			w:Destroy()
			rig.radioWires[listener] = nil
		end
	end
	if channel then
		for listener, theirRig in rigs do
			local theirRoute = routes[listener]
			if listener ~= speaker and theirRoute and theirRoute.listen == channel and not rig.radioWires[listener] then
				rig.radioWires[listener] = wire(rig.chainOut, theirRig.output, rig.folder)
			end
		end
	end
end

local function reconcileAll()
	for speaker in rigs do
		reconcile(speaker)
	end
end

-- Coalesce many changes in one frame into one pass
local function markDirty()
	if dirty then
		return
	end
	dirty = true
	task.defer(function()
		dirty = false
		reconcileAll()
	end)
end

-- transmit: the channel your mic goes to (nil = proximity only). listen: the channel you hear (nil = none).
function VoiceService.setRoute(player: Player, transmit: string?, listen: string?)
	local old = routes[player]
	if old and old.transmit == transmit and old.listen == listen then
		return
	end
	routes[player] = { transmit = transmit, listen = listen }
	markDirty()
end

local function attachEmitter(player: Player, character: Model)
	local rig = rigs[player]
	if not rig then
		return
	end
	local hrp = character:WaitForChild("HumanoidRootPart", 10)
	if not hrp or not hrp:IsA("BasePart") or rigs[player] ~= rig or player.Character ~= character then
		return
	end
	if rig.emitter then
		rig.emitter:Destroy() -- also takes its proximity wire with it
	end
	rig.proxWire = nil
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = "VoiceEmitter"
	pcall(function()
		emitter:SetDistanceAttenuation(CURVE)
	end)
	emitter.Parent = hrp
	rig.emitter = emitter
	markDirty()
end

local function detachEmitter(player: Player)
	local rig = rigs[player]
	if rig then
		if rig.emitter then
			rig.emitter:Destroy()
		end
		rig.emitter = nil
		rig.proxWire = nil
	end
end

local function addPlayer(player: Player)
	local folder = Instance.new("Folder")
	folder.Name = `Radio_{player.UserId}`

	-- Radio sound: cut the lows and highs so it sounds like a handset
	local highpass = Instance.new("AudioFilter")
	highpass.Name = "RadioHighpass"
	highpass.FilterType = Enum.AudioFilterType.Highpass24dB
	highpass.Frequency = 500
	highpass.Parent = folder
	local lowpass = Instance.new("AudioFilter")
	lowpass.Name = "RadioLowpass"
	lowpass.FilterType = Enum.AudioFilterType.Lowpass24dB
	lowpass.Frequency = 3200
	lowpass.Parent = folder
	wire(highpass, lowpass, folder)

	local output = Instance.new("AudioDeviceOutput")
	output.Name = `RadioOut_{player.UserId}`
	output.Player = player
	output.Parent = root
	folder.Parent = root

	local rig: Rig = {
		input = nil,
		emitter = nil,
		proxWire = nil,
		folder = folder,
		chainIn = highpass,
		chainOut = lowpass,
		output = output,
		radioWires = {},
	}
	rigs[player] = rig

	-- Does Roblox let them use voice? Checked off the main thread, it can yield.
	task.spawn(function()
		local ok, enabled = pcall(function()
			return VoiceChatService:IsVoiceEnabledForUserIdAsync(player.UserId)
		end)
		if not ok or enabled ~= true or rigs[player] ~= rig then
			return
		end
		local input = Instance.new("AudioDeviceInput")
		input.Name = "AudioDeviceInput"
		input.Player = player
		input.Parent = player
		rig.input = input
		wire(input, highpass, folder)
		if player.Character then
			task.spawn(attachEmitter, player, player.Character)
		end
		markDirty()
		player:SetAttribute("HasVoice", true)
	end)

	player.CharacterAdded:Connect(function(character)
		attachEmitter(player, character)
	end)
	player.CharacterRemoving:Connect(function()
		detachEmitter(player)
	end)
	if player.Character then
		task.spawn(attachEmitter, player, player.Character)
	end
end

local function removePlayer(player: Player)
	local rig = rigs[player]
	rigs[player] = nil
	routes[player] = nil
	if rig then
		rig.folder:Destroy() -- filters and every wire out of this player
		rig.output:Destroy()
		if rig.input then
			rig.input:Destroy()
		end
		if rig.emitter then
			rig.emitter:Destroy()
		end
	end
	markDirty() -- other players' wires into the removed output get dropped
end

function VoiceService.start()
	root.Parent = SoundService
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(removePlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(addPlayer, player)
	end
end

return VoiceService
