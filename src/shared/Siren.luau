--!strict
-- Siren tones and horn settings. Shared so the server (which owns the Sound objects and the
-- SirenTone attribute) and the client (which animates the pitch locally) agree.
--
-- Sounds: there is no vetted audio asset in the project yet, so every SoundId here is empty on
-- purpose. Paste your own (or a licensed, logged in docs/DEPENDENCIES.md) rbxassetid://... into
-- SIREN_SOUND (in Vehicles.luau), HORN_SOUND and AIR_HORN_SOUND. Until then lights, tones and the
-- horn all work as controls but stay silent. A tone's own soundId (optional) overrides the base siren.
--
-- tools/audio/make_sounds.js writes original WAVs into assets/audio/. After uploading them yourself
-- (nothing is uploaded for you), paste the ids like this. An empty id means silent, no errors:
--   assets/audio/siren_base.wav   -> Vehicles.SIREN_SOUND   (Vehicles.luau; Siren.speedAt sweeps its pitch)
--   assets/audio/horn.wav         -> HORN_SOUND             (below)
--   assets/audio/air_horn.wav     -> AIR_HORN_SOUND         (below)
--   assets/audio/signal_tick.wav  -> SIGNAL_TICK_SOUND      (below; played only for people inside the car)
--   assets/audio/engine_loop.wav  -> ENGINE_SOUND           (below; every client pitches it with speed)
--
-- Owner rule: lights, siren, tones and horn are never gated on violations, suspects or flags.
-- The only checks are "you're driving it" and "it's an emergency vehicle" (siren and tones).

export type Shape = "tri" | "saw" | "hilo"

export type Tone = {
	id: string,
	name: string,
	shape: Shape,
	low: number, -- PlaybackSpeed range
	high: number,
	period: number, -- seconds for one full cycle
	soundId: string, -- optional override of the base siren sound ("" = use the base)
	fireEmsOnly: boolean?,
}

local tones: { Tone } = {
	{ id = "wail", name = "Wail", shape = "tri", low = 0.8, high = 1.3, period = 4.5, soundId = "" },
	{ id = "yelp", name = "Yelp", shape = "tri", low = 0.8, high = 1.3, period = 0.35, soundId = "" },
	{ id = "phaser", name = "Phaser", shape = "saw", low = 0.95, high = 1.45, period = 0.12, soundId = "" },
	{ id = "hilo", name = "Hi-Lo", shape = "hilo", low = 0.85, high = 1.2, period = 0.9, soundId = "", fireEmsOnly = true },
}

local toneById: { [string]: Tone } = {}
for _, t in tones do
	toneById[t.id] = t
end

local FIRE_EMS_PREFIXES = { "OCFD_", "OCEMS_" }

local function isFireEms(vehicleId: string): boolean
	for _, prefix in FIRE_EMS_PREFIXES do
		if string.sub(vehicleId, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

-- Tones this vehicle can use, in cycle order
local function tonesFor(vehicleId: string): { Tone }
	local out = {}
	local fire = isFireEms(vehicleId)
	for _, t in tones do
		if not t.fireEmsOnly or fire then
			table.insert(out, t)
		end
	end
	return out
end

-- PlaybackSpeed of a tone at a point in time (clients call this every frame for nearby sirens)
local function speedAt(tone: Tone, now: number): number
	local phase = (now % tone.period) / tone.period -- 0..1
	if tone.shape == "tri" then
		local k = if phase < 0.5 then phase * 2 else (1 - phase) * 2
		return tone.low + (tone.high - tone.low) * k
	elseif tone.shape == "saw" then
		return tone.low + (tone.high - tone.low) * phase
	end
	return if phase < 0.5 then tone.high else tone.low
end

return {
	tones = tones,
	toneById = toneById,
	DEFAULT_TONE = "wail",
	tonesFor = tonesFor,
	speedAt = speedAt,

	-- Horn: paste ids here (see the note at the top). Empty = silent.
	HORN_SOUND = "",
	AIR_HORN_SOUND = "", -- emergency vehicles
	HORN_VOLUME = 1.2,
	AIR_HORN_VOLUME = 2.5,
	-- Turn signal click: a one-shot played on each blink for the driver and passengers only. Empty = silent.
	SIGNAL_TICK_SOUND = "",
	SIGNAL_TICK_VOLUME = 0.5,
	-- Engine idle loop: played while someone drives; each client sets its pitch from the car's speed. Empty = silent.
	ENGINE_SOUND = "",
	ENGINE_ROLLOFF = 160,
	HORN_MIN_GAP = 0.3, -- seconds between horn starts per player
	HORN_MAX_HOLD = 3, -- auto-stop if no release arrives
}
