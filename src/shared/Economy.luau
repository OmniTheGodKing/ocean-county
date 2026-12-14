--!strict
-- Money numbers in one place.

return {
	STARTING_CASH = 1500,

	PAYCHECK_INTERVAL = 300, -- seconds of eligible duty time per paycheck
	PAYCHECKS = { -- per team id, paid per PAYCHECK_INTERVAL of eligible duty time
		GPD = 400,
		OCSO = 400,
		CSHP = 400,
		SBI = 400,
		OCFD = 400,
		OCEMS = 400,
		Civilian = 40, -- small base pay ($480/h) so jobs are where civilians earn
	} :: { [string]: number },

	-- Civilian earning targets, $ per hour of ACTIVE solo work (Addendum v1 s5; numbers are proposals).
	-- Emergency services pay $4,800/h, civilian work should out-earn it. Not guaranteed: pay is per task.
	-- Assumptions behind the per-task values below:
	--   * cruising speed = 55% of the vehicle's MaxSpeed (turns, junctions, careful driving)
	--   * road distance = 1.25 x straight line
	--   * spot jobs: task time = prompt hold + 3s (walk to the next spot and re-arm the prompt)
	--   * route jobs: time per stop = road distance / speed + dwell + overhead (dwell is enforced by JobService)
	JOB_HOURLY_TARGET = {
		Tow = 8500,
		PublicWorks = 7000,
		Trucker = 8000,
		Mechanic = 7000,
		Logger = 7500,
		Construction = 7000,
		Taxi = 6500,
		Farmer = 6500,
		Bus = 6000,
		Stocker = 6000,
	} :: { [string]: number },

	-- Spot jobs: pay per completed task (hold lengths live in Jobs). Task time = hold + 3s.
	--   Stocker 6s hold -> 9s  -> 400/h x $15 = $6,000/h
	--   Farmer 7s       -> 10s -> 360/h x $18 = $6,480/h
	--   Construction 8s -> 11s -> 327/h x $21 = $6,870/h
	--   Logger 8s       -> 11s -> 327/h x $23 = $7,520/h
	-- Spot cooldown (Jobs.SPOT_COOLDOWN 25s) stays below spots x task time, so nobody waits but nobody can
	-- hammer one spot either.
	TASK_PAY = {
		Stocker = 15,
		Farmer = 18,
		Construction = 21,
		Logger = 23,
	} :: { [string]: number },

	-- Route jobs: pay = base + perStud x straight-line leg length (previous stop to this stop, capped), so a
	-- lucky short leg and a long leg earn the same per minute. base covers dwell + overhead.
	--   Trucker: 44 studs/s, dwell 8 + 6  -> base 31, 0.0631/stud, typical 1,200-stud leg $107 (~75 stops/h = $8,000/h)
	--   Taxi:    52 studs/s, dwell 5 + 6  -> base 20, 0.0432/stud, typical 1,200-stud leg $72  (~90 stops/h = $6,500/h)
	--   Bus:     41 studs/s, dwell 7 + 6  -> base 22, 0.0505/stud, typical 300-stud leg   $37  (~162 stops/h = $6,000/h)
	ROUTE_PAY = {
		Trucker = { base = 31, perStud = 0.0631, typical = 107 },
		Taxi = { base = 20, perStud = 0.0432, typical = 72 },
		Bus = { base = 22, perStud = 0.0505, typical = 37 },
	} :: { [string]: { base: number, perStud: number, typical: number } },
	ROUTE_MAX_LEG = 2200, -- studs counted per leg
	ROUTE_MIN_LEG = 300, -- random-stop routes never pick a next stop closer than this to the previous one
	ROUTE_DWELL_SPEED = 12, -- studs/s: below this inside the stop radius counts as stopped

	-- Tow: $250 per delivered tow. The generated wreck comes every ~100s (TowService WRECK_INTERVAL) so a solo
	-- operator tops out near 34 tows/h = ~$8,500/h. Player requests are paid by the requester, impounds this much.
	TOW_PAY = 250,

	-- Emergency services (GPD, OCSO, CSHP, SBI, OCFD, OCEMS) are paid for eligible duty time, plus cash for a
	-- valid completed arrest (owner decision 2026-12-13, Addendum v1 s5 amendment). Still nothing for calls,
	-- citations, revives, treatments or fires. The pay is flat: a bigger number for a wanted suspect would
	-- give away hidden state. At the cap that's $1,200/h on top of $4,800/h duty pay.
	ARREST_PAY = 100,
	ARREST_PAIR_COOLDOWN = 1200, -- seconds before the same officer and suspect count again
	ARREST_HOURLY_CAP = 12, -- arrests per officer per rolling hour that pay and count toward unlocks

	ACTIVE_WINDOW = 300, -- Civilian duty time only counts if the player moved or did something in this many seconds
	DUTY_ACTIVE_WINDOW = 600, -- same for emergency teams (stationary duty like a traffic post is fine)

	WANTED_TIME = 240, -- seconds a crime keeps you wanted

	-- Vehicle money sinks (VehicleCareService, VehicleService recovery)
	FUEL_PRICE = 50, -- full tank
	FUEL_FREE_ABOVE = 90, -- no charge (and "Tank's full") above this much fuel
	-- Self-service Repair Bay: instant, but priced above any mechanic or County shop order (see MECHANIC_*)
	REPAIR_BASIC = 250, -- health 50 and up
	REPAIR_MAJOR = 450, -- health below 50
	REPAIR_MAJOR_BELOW = 50,
	RECOVERY_PRICE = 150,
	RECOVERY_COOLDOWN = 60, -- seconds per player

	-- Towing as a profession (TowService). Civilian job pay is fine (tow is civilian work); the requester
	-- pays the price on completion only, and the operator is paid that same price.
	TOW_REQUEST_PRICE = 250, -- player roadside request, taken from the requester when the car is delivered
	TOW_COUNTY_PRICE = 325, -- same request handled by County tow (NPC fallback), a bit higher
	TOW_REQUEST_COOLDOWN = 300, -- per requester, one open request at a time
	TOW_ACCEPT_TIMEOUT = 180, -- no operator accepted in this long: County tow steps in
	TOW_COUNTY_DELAY = 90, -- County tow arrives this long after it is dispatched
	IMPOUND_FEE = 300, -- owner pays this at the Impound lot to release a police-impounded car

	-- Mechanic repair orders (MechanicService). The owner pays on completion and the mechanic is paid what
	-- was collected. price = BASE + PER_POINT x missing health (rounded to $5): health 80 -> $115, 50 -> $180,
	-- 0 -> $290. The County shop fallback charges MECHANIC_COUNTY_MULT x that. Self-service stays above both
	-- (basic $250 vs County max $225 at health 50; major $450 vs County max $363).
	MECHANIC_BASE = 70,
	MECHANIC_PER_POINT = 2.2,
	MECHANIC_COUNTY_MULT = 1.25,
	MECHANIC_ACCEPT_TIMEOUT = 180, -- no mechanic accepted in this long: County shop steps in
	MECHANIC_COUNTY_DELAY = 60, -- County shop finishes this long after it starts
	MECHANIC_DIAGNOSE_HOLD = 7, -- seconds, stage 1
	MECHANIC_REPAIR_HOLD = 9, -- seconds, stage 2
	MECHANIC_ORDER_BELOW = 90, -- parked cars under this health get an order automatically
	-- NPC customers (event director generator): one at a time per mechanic, health 20-70 (avg price ~$190),
	-- one every ~95s -> ~34/h -> roughly $6,500-7,000/h for a solo mechanic.
	MECHANIC_CUSTOMER_COOLDOWN = 95,
	MECHANIC_TYPICAL_PAY = 190,

	-- Public Works (PublicWorksService, PowerService, RoadService): paid per environment-made task, never for
	-- self-made work. Target about $7,000/h solo (Economy.JOB_HOURLY_TARGET.PublicWorks).
	--   routine (director generator "publicworks_maintenance", one open task per on-duty worker, ~45-50s per cycle
	--   including the walk, the hold and the director tick): pothole $95 (8s hold), streetlight $85 (6s hold) -> ~75/h x $90 = ~$6,800/h
	--   weather work: power fault $80 (8s hold, ~43s each with travel) -> ~$6,700/h;
	--   debris piece $60 (6s hold, pieces are close together, ~31s each) -> ~$7,000/h;
	--   plowed segment $115 (drive the length at ~38 studs/s, ~60s with the approach) -> ~$6,900/h
	PUBLICWORKS_PAY = {
		pothole = 95,
		streetlight = 85,
		fault = 80,
		debris = 60,
		plow = 115,
	} :: { [string]: number },
	PUBLICWORKS_TYPICAL_PAY = 90,
}
