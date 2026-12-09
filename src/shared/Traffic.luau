--!strict
-- Traffic enforcement numbers in one place (Addendum v1 s7-8). All proposals, tune freely.
-- Speeds are studs per second. The client speedometer uses the same MPH factor.

local Traffic = {}

Traffic.MPH_PER_STUD = 0.6 -- studs/s to mph (matches the speedometer)
Traffic.DEFAULT_LIMIT = 75 -- studs/s = 45 mph. Parts tagged "SpeedZone" can override with a "Limit" attribute (studs/s)
Traffic.SPEED_TOLERANCE = 0.10 -- must exceed the limit by this fraction to count
Traffic.SAMPLE_SECONDS = 0.5 -- how often occupied cars are measured

-- Officer observation
Traffic.OBSERVE_RANGE = 250 -- studs from an on-duty officer's character
Traffic.OBSERVE_WINDOW = 120 -- seconds the officer keeps grounds for a traffic stop
Traffic.OBSERVE_TOAST_COOLDOWN = 30 -- per officer per car

-- Cameras (parts tagged "TrafficCamera"; optional attributes Limit (studs/s), Radius, Powered)
Traffic.CAMERA_RADIUS = 40
Traffic.CAMERA_FINE = 150
Traffic.CAMERA_COOLDOWN = 60 -- per car per camera

-- Suspended registration
Traffic.ALPR_RANGE = 60 -- a law player's own patrol car this close to a suspended car gets a private ping
Traffic.ALPR_COOLDOWN = 60 -- per officer per car
Traffic.SUSPENDED_DRIVE_WINDOW = 300 -- seconds after driving a suspended car that the charge is still valid

-- Traffic signals (SignalService). Parts tagged "TrafficSignal" (heads) and "SignalStopLine" (zones).
Traffic.SIGNAL_GREEN = 20 -- seconds
Traffic.SIGNAL_YELLOW = 4
Traffic.SIGNAL_ALL_RED = 2
Traffic.SIGNAL_FLASH_PERIOD = 1 -- seconds per flash cycle while the district is out of power (all-way stop)
Traffic.SIGNAL_TICK = 0.25
-- Red-light violations: a car crossing a stop line at more than this speed (studs/s) while that approach has been red
-- for at least RED_GRACE seconds (a bit more than the sampler interval, so it was red at the previous sample too)
Traffic.RED_LIGHT_MIN_SPEED = 22 -- ~13 mph: blowing through counts, a slow right turn on red after slowing does not
Traffic.RED_GRACE = 0.6

function Traffic.toMph(studsPerSecond: number): number
	return studsPerSecond * Traffic.MPH_PER_STUD
end

function Traffic.limitMph(limit: number): number
	return math.floor(limit * Traffic.MPH_PER_STUD + 0.5)
end

function Traffic.speeding(speed: number, limit: number): boolean
	return speed > limit * (1 + Traffic.SPEED_TOLERANCE)
end

return Traffic
