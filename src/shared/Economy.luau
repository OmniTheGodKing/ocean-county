--!strict
-- Money numbers in one place.

return {
	STARTING_CASH = 1500,

	PAYCHECK_INTERVAL = 300, -- seconds (5 minutes)
	PAYCHECKS = { -- per team id, every interval
		GPD = 400,
		OCSO = 400,
		CSHP = 400,
		SBI = 400,
		OCFD = 400,
		OCEMS = 400,
		Civilian = 100,
	} :: { [string]: number },

	ARREST_BONUS = 100, -- officer, per booking
	WANTED_ARREST_BONUS = 50, -- extra if the suspect was wanted
	ARREST_PAIR_COOLDOWN = 1200, -- seconds before the same officer gets paid for the same suspect again
	REVIVE_PAIR_COOLDOWN = 900, -- same idea for EMS revives
	MEDICAL_REWARD = 150, -- per medic, per NPC medical call completed

	CALL_REWARD = 100, -- per police unit on scene, for clearing a call someone else made
	CALL_MIN_AGE = 45, -- seconds a call must be open before clearing it pays
	CALL_PAIR_COOLDOWN = 600, -- seconds before the same officer is paid for the same caller again
	CALL_PAY_CAP_PER_HOUR = 12, -- call rewards per officer per rolling hour

	ACTIVE_WINDOW = 300, -- paychecks only go to players who moved or did something in this many seconds

	WANTED_TIME = 240, -- seconds a crime keeps you wanted

	-- Vehicle money sinks (VehicleCareService, VehicleService recovery)
	FUEL_PRICE = 50, -- full tank
	FUEL_FREE_ABOVE = 90, -- no charge (and "Tank's full") above this much fuel
	REPAIR_BASIC = 100, -- health 50 and up
	REPAIR_MAJOR = 300, -- health below 50
	REPAIR_MAJOR_BELOW = 50,
	RECOVERY_PRICE = 150,
	RECOVERY_COOLDOWN = 60, -- seconds per player

	-- Officer pay for treating, extinguishing etc. lives with each system
}
