--!strict
-- Money numbers in one place.

return {
	STARTING_CASH = 1500,

	PAYCHECK_INTERVAL = 300, -- seconds (5 minutes)
	PAYCHECKS = { -- per team id, every interval
		GPD = 450,
		OCSO = 450,
		CSHP = 500,
		SBI = 550,
		OCFD = 400,
		OCEMS = 400,
		Civilian = 100,
	} :: { [string]: number },

	ARREST_BONUS = 200, -- officer, per booking
	WANTED_ARREST_BONUS = 150, -- extra if the suspect was wanted

	WANTED_TIME = 240, -- seconds a crime keeps you wanted

	-- Officer pay for treating, extinguishing etc. lives with each system
}
