--!strict
-- Pure data and logic for vehicle lights: part names, signal timing, flash patterns, state cycles,
-- headlight rules and the signal self-cancel. No service calls, so the server (VehicleService,
-- VehicleDressing) and the clients (VehicleLights, VehicleController, VehicleDash) share one source.
--
-- State lives as attributes on the car model, written only by VehicleService:
--   Signal    "off" | "left" | "right" | "hazard"
--   HeadMode  "auto" | "low" | "high" | "off"   (what the driver picked)
--   Headlights 0 | 1 | 2                        (effective level: off, low, high)
--   LightMode "off" | "rear" | "all"            (emergency vehicles; Lights stays true for any mode but off)
--   Scene     boolean                           (emergency vehicles: white floods + spotlight)
--   Brake, Reverse, Handbrake  boolean          (sent by the driver's client)
-- The driver's client also sets LocalBrake / LocalReverse / LocalHandbrake on the car it drives. Those
-- never replicate: they let the driver see their own lights without waiting for the server.
-- L and R in every part name are the driver's left and right (chassis -X is left, +X is right).

export type Signal = "off" | "left" | "right" | "hazard"
export type HeadMode = "auto" | "low" | "high" | "off"
export type LightMode = "off" | "rear" | "all"
export type Color = "red" | "blue"
export type Role = "head" | "signalL" | "signalR" | "brakeL" | "brakeR" | "tail" | "reverse" | "scene" | "spotLens" | "zone" | "legacy"
export type PartInfo = { role: Role, color: Color?, zone: string? }

local Lighting = {}

Lighting.LOCAL_BRAKE = "LocalBrake"
Lighting.LOCAL_REVERSE = "LocalReverse"
Lighting.LOCAL_HANDBRAKE = "LocalHandbrake"

-- Invisible parts that carry the real Light objects (made by VehicleDressing, found by name on the client)
Lighting.PART = {
	headBeam = "HeadBeam",
	sceneBeam = "SceneBeam",
	spotBeam = "SpotBeam",
	glowRed = "GlowRed",
	glowBlue = "GlowBlue",
	reverse = "ReverseLight",
}

-- Which part name does what. Old names (TailLight, LightRed, LightBlue, Headlight, Taillight) still work.
local partInfos: { [string]: PartInfo } = {
	HeadLight = { role = "head" },
	Headlight = { role = "head" },
	SignalFL = { role = "signalL" },
	SignalFR = { role = "signalR" },
	BrakeL = { role = "brakeL" },
	BrakeR = { role = "brakeR" },
	TailLight = { role = "tail" },
	Taillight = { role = "tail" },
	ReverseLight = { role = "reverse" },
	LightWhite = { role = "scene" },
	SpotLens = { role = "spotLens" },
	LightRed = { role = "legacy", color = "red" },
	LightBlue = { role = "legacy", color = "blue" },
}
local ZONES = { "BarInner", "BarOuter", "Front", "Rear", "Side", "Dash" }
for _, zone in ZONES do
	partInfos["LightRed_" .. zone] = { role = "zone", color = "red", zone = zone }
	partInfos["LightBlue_" .. zone] = { role = "zone", color = "blue", zone = zone }
end

function Lighting.partInfo(name: string): PartInfo?
	return partInfos[name]
end

-- Which dealer light option a zone belongs to ("rear" has no switch). Legacy LightRed / LightBlue parts are the roof bar.
local OPTION_OF_ZONE: { [string]: string } = { BarInner = "bar", BarOuter = "bar", Front = "grille", Side = "side", Dash = "dash", Rear = "rear" }
function Lighting.optionOf(info: PartInfo): string?
	if info.role == "legacy" then
		return "bar"
	end
	return if info.zone then OPTION_OF_ZONE[info.zone] else nil
end

-- Name of the parent part -> which group of Light objects it belongs to
local lightGroups: { [string]: string } = {
	HeadBeam = "head",
	Headlight = "head", -- old maps: the lamp itself carries the SpotLight
	SceneBeam = "scene",
	SpotBeam = "spot",
	GlowRed = "glowRed",
	GlowBlue = "glowBlue",
	ReverseLight = "reverse",
}
function Lighting.lightGroup(parentName: string): string?
	return lightGroups[parentName]
end

-- Looks ---------------------------------------------------------------------------------------

Lighting.COLORS = {
	headOff = Color3.fromRGB(222, 222, 212),
	headLow = Color3.fromRGB(255, 244, 214),
	headHigh = Color3.fromRGB(255, 255, 245),
	signalOff = Color3.fromRGB(226, 228, 232),
	signalAmber = Color3.fromRGB(205, 120, 40), -- unlit amber lens (trucks, part attribute "Amber")
	signalRun = Color3.fromRGB(246, 246, 240), -- white running light while the headlights are on
	signalOn = Color3.fromRGB(255, 160, 20),
	brakeOff = Color3.fromRGB(95, 14, 14),
	brakeDim = Color3.fromRGB(150, 12, 12),
	brakeOn = Color3.fromRGB(255, 36, 30),
	reverseOff = Color3.fromRGB(214, 218, 222),
	reverseOn = Color3.fromRGB(255, 255, 255),
	sceneOff = Color3.fromRGB(226, 228, 232),
	sceneOn = Color3.fromRGB(255, 252, 240),
	redOn = Color3.fromRGB(255, 30, 30),
	blueOn = Color3.fromRGB(30, 80, 255),
	zoneOffMix = Color3.fromRGB(34, 34, 38), -- an unlit zone is its lit color mixed toward this
}
Lighting.ZONE_OFF_MIX = 0.6
Lighting.ZONE_OFF_TRANSPARENCY = 0.3

-- Beams: level 1 = low, 2 = high (longer and brighter)
Lighting.BEAM = {
	{ range = 60, brightness = 2.5, angle = 70 },
	{ range = 115, brightness = 4.5, angle = 58 },
}

-- Signals -------------------------------------------------------------------------------------

Lighting.SIGNAL_PERIOD = 0.7 -- seconds per blink cycle (on for the first half)

-- True during the "on" half of the blink for this server time. Every client agrees.
function Lighting.signalOn(now: number): boolean
	return now % Lighting.SIGNAL_PERIOD < Lighting.SIGNAL_PERIOD / 2
end

local function asSignal(value: unknown): Signal
	if value == "left" or value == "right" or value == "hazard" then
		return value :: any
	end
	return "off"
end

-- Parses a client's signal request. nil = not a valid request.
function Lighting.requestedSignal(value: unknown): Signal?
	if value == "left" or value == "right" or value == "hazard" or value == "off" then
		return value :: any
	end
	return nil
end

-- Pressing a key again turns its signal off; pressing another switches to it.
function Lighting.nextSignal(current: unknown, pressed: string): Signal
	if pressed == "off" or asSignal(current) == pressed then
		return "off"
	end
	return asSignal(pressed)
end

function Lighting.signalSide(signal: unknown, side: "left" | "right"): boolean
	return signal == "hazard" or signal == side
end

-- Self-cancel: a left or right signal turns itself off once the car has really turned (the heading has
-- changed by TURN_RAD toward the signaled side) and the wheel has then been straight for STRAIGHT_TIME.
export type Cancel = { signal: string, turned: number, straight: number }
Lighting.TURN_RAD = math.rad(35)
Lighting.STRAIGHT_TIME = 0.45
Lighting.STRAIGHT_STEER = 0.12

function Lighting.newCancel(): Cancel
	return { signal = "off", turned = 0, straight = 0 }
end

-- yawRate: rad/s about +Y (positive = turning left). steer: SteerFloat (positive = right).
-- Returns true when the signal should cancel now.
function Lighting.stepCancel(state: Cancel, dt: number, signal: string, steer: number, yawRate: number, speed: number): boolean
	if signal ~= state.signal then
		state.signal = signal
		state.turned = 0
		state.straight = 0
	end
	if signal ~= "left" and signal ~= "right" then
		return false
	end
	local dir = if signal == "left" then 1 else -1
	if math.abs(speed) > 2 then
		state.turned = math.max(0, state.turned + dir * yawRate * dt)
	end
	if state.turned < Lighting.TURN_RAD then
		return false
	end
	if math.abs(steer) < Lighting.STRAIGHT_STEER then
		state.straight += dt
	else
		state.straight = 0
	end
	return state.straight >= Lighting.STRAIGHT_TIME
end

-- Headlights ----------------------------------------------------------------------------------

local HEAD_CYCLE: { HeadMode } = { "auto", "low", "high", "off" }

function Lighting.asHeadMode(value: unknown): HeadMode
	if value == "low" or value == "high" or value == "off" then
		return value :: any
	end
	return "auto"
end

function Lighting.nextHeadMode(mode: unknown): HeadMode
	local current = Lighting.asHeadMode(mode)
	local index = table.find(HEAD_CYCLE, current) or 1
	return HEAD_CYCLE[index % #HEAD_CYCLE + 1]
end

-- Dusk to dawn on the game clock
Lighting.DARK_FROM = 17.5
Lighting.DARK_UNTIL = 6.5
function Lighting.isDark(clockTime: number): boolean
	return clockTime >= Lighting.DARK_FROM or clockTime < Lighting.DARK_UNTIL
end

-- Effective level (0 off, 1 low, 2 high). Auto = low when it's dark or raining hard, and only while
-- someone is driving. Manual modes stay as picked.
function Lighting.headLevel(mode: unknown, clockTime: number, roadWet: unknown, occupied: boolean): number
	local m = Lighting.asHeadMode(mode)
	if m == "low" then
		return 1
	elseif m == "high" then
		return 2
	elseif m == "off" then
		return 0
	end
	local heavyRain = typeof(roadWet) == "number" and roadWet >= 2
	return if occupied and (Lighting.isDark(clockTime) or heavyRain) then 1 else 0
end

local HEAD_NAMES: { [string]: string } = { auto = "Auto", low = "Low", high = "High", off = "Off" }
function Lighting.headModeName(mode: unknown): string
	return HEAD_NAMES[Lighting.asHeadMode(mode)]
end

-- Emergency lights ----------------------------------------------------------------------------

local LIGHT_CYCLE: { LightMode } = { "off", "rear", "all" }

function Lighting.asLightMode(value: unknown, lightsOn: unknown): LightMode
	if value == "off" or value == "rear" or value == "all" then
		return value :: any
	end
	return (if lightsOn == true then "all" else "off") :: LightMode -- cars from before LightMode existed
end

function Lighting.nextLightMode(mode: string): LightMode
	local index = table.find(LIGHT_CYCLE :: any, mode) or 1
	return LIGHT_CYCLE[index % #LIGHT_CYCLE + 1]
end

local LIGHT_NAMES: { [string]: string } = { off = "Off", rear = "Rear", all = "All" }
function Lighting.lightModeName(mode: string): string
	return LIGHT_NAMES[mode] or "Off"
end

-- Quick LED-style bursts. One pattern step is STEP seconds; the cycle is STEPS steps long. Each zone
-- flashes on the listed steps. Red and blue alternate, and front and rear zones sit out of phase with the bar.
local STEP = 0.08
local STEPS = 20
local CYCLE = STEP * STEPS
local bursts: { [string]: { number } } = {
	red_BarOuter = { 0, 2, 4 },
	red_BarInner = { 6, 8 },
	red_Front = { 10, 12 },
	red_Rear = { 5, 7, 9 },
	blue_BarOuter = { 10, 12, 14 },
	blue_BarInner = { 16, 18 },
	blue_Front = { 0, 2 },
	blue_Rear = { 15, 17, 19 },
	red_Side = { 1, 3, 5 },
	blue_Side = { 11, 13, 15 },
	red_Dash = { 7, 9 },
	blue_Dash = { 17, 19 },
}
local patterns: { [string]: { boolean } } = {}
for key, steps in bursts do
	local row: { boolean } = {}
	for i = 1, STEPS do
		row[i] = false
	end
	for _, s in steps do
		row[s + 1] = true
	end
	patterns[key] = row
end

local SLOW_PERIOD = 1.0 -- slow alternate, for cars with no rear zones in "rear" mode
local REDUCED_PERIOD = 2.0 -- reduced motion: red, then blue, one second each

local function alternate(color: Color, now: number, period: number): boolean
	local first = now % period < period / 2
	return if color == "red" then first else not first
end

-- Is this light part lit at this time? hasRear: the car has any _Rear zone.
-- legacy parts (LightRed / LightBlue) use the outer-bar burst in "all" and a slow flash in "rear".
function Lighting.zoneLit(info: PartInfo, mode: string, now: number, reduced: boolean, hasRear: boolean): boolean
	if mode == "off" or info.color == nil then
		return false
	end
	local color: Color = info.color :: Color
	if mode == "rear" then
		if info.role == "zone" and hasRear then
			if info.zone ~= "Rear" then
				return false
			end
			return if reduced then alternate(color, now, REDUCED_PERIOD) else patterns[color .. "_Rear"][math.floor(now % CYCLE / STEP) + 1]
		end
		return alternate(color, now, if reduced then REDUCED_PERIOD else SLOW_PERIOD)
	end
	if reduced then
		return alternate(color, now, REDUCED_PERIOD)
	end
	local zone = info.zone or "BarOuter"
	return patterns[color .. "_" .. zone][math.floor(now % CYCLE / STEP) + 1]
end

-- Engine sound -------------------------------------------------------------------------------

-- PlaybackSpeed for an idle loop at this fraction of top speed (0..1)
function Lighting.enginePitch(speedFraction: number): number
	local f = math.clamp(speedFraction, 0, 1)
	return 0.75 + 1.25 * f ^ 0.85
end

function Lighting.engineVolume(speedFraction: number): number
	return 0.35 + 0.35 * math.clamp(speedFraction, 0, 1)
end

return Lighting
