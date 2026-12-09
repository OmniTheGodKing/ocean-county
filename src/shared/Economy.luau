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
		Civilian = 100,
	} :: { [string]: number },

	-- Emergency services (GPD, OCSO, CSHP, SBI, OCFD, OCEMS) are paid for eligible duty time only:
	-- no cash for arrests, calls, citations, revives, treatments or fires (owner decision, Addendum v1 s5).

	ACTIVE_WINDOW = 300, -- Civilian duty time only counts if the player moved or did something in this many seconds
	DUTY_ACTIVE_WINDOW = 600, -- same for emergency teams (stationary duty like a traffic post is fine)

	WANTED_TIME = 240, -- seconds a crime keeps you wanted

	-- Vehicle money sinks (VehicleCareService, VehicleService recovery)
	FUEL_PRICE = 50, -- full tank
	FUEL_FREE_ABOVE = 90, -- no charge (and "Tank's full") above this much fuel
	REPAIR_BASIC = 100, -- health 50 and up
	REPAIR_MAJOR = 300, -- health below 50
	REPAIR_MAJOR_BELOW = 50,
	RECOVERY_PRICE = 150,
	RECOVERY_COOLDOWN = 60, -- seconds per player

	-- Towing as a profession (TowService). Civilian job pay is fine (tow is civilian work); the requester
	-- pays the price on completion only, and the operator is paid that same price.
	TOW_REQUEST_PRICE = 200, -- player roadside request, taken from the requester when the car is delivered
	TOW_COUNTY_PRICE = 260, -- same request handled by County tow (NPC fallback), a bit higher
	TOW_REQUEST_COOLDOWN = 300, -- per requester, one open request at a time
	TOW_ACCEPT_TIMEOUT = 180, -- no operator accepted in this long: County tow steps in
	TOW_COUNTY_DELAY = 90, -- County tow arrives this long after it is dispatched
	IMPOUND_FEE = 300, -- owner pays this at the Impound lot to release a police-impounded car
}
