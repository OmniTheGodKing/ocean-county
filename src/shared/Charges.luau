--!strict
-- Charges an officer can pick when booking someone. Times are real seconds served.

export type Charge = {
	id: string,
	name: string,
	seconds: number,
}

local list: { Charge } = {
	-- Server-validated: only valid if the cuffed person drove a suspended-registration car in the last 5 min
	{ id = "SuspendedReg", name = "Driving with suspended registration", seconds = 45 },
	-- Server-validated: only valid if the person refused a COMPULSORY ID request in the last 10 min
	{ id = "FailToID", name = "Failure to identify", seconds = 30 },
	{ id = "Trespassing", name = "Trespassing", seconds = 60 },
	{ id = "Reckless", name = "Reckless driving", seconds = 60 },
	{ id = "Larceny", name = "Larceny (theft)", seconds = 90 },
	{ id = "Resisting", name = "Resisting arrest", seconds = 90 },
	{ id = "ConcealedWeapon", name = "Carrying a concealed weapon", seconds = 90 },
	{ id = "Assault", name = "Assault", seconds = 120 },
	{ id = "Fleeing", name = "Fleeing to elude arrest", seconds = 120 },
	{ id = "Robbery", name = "Robbery", seconds = 180 },
	{ id = "ADW", name = "Assault with a deadly weapon", seconds = 180 },
	{ id = "ArmedRobbery", name = "Armed robbery", seconds = 240 },
	{ id = "Murder", name = "Murder", seconds = 300 },
}

local byId: { [string]: Charge } = {}
for _, charge in list do
	byId[charge.id] = charge
end

-- Tickets: no jail, just a fine
local citations = {
	{ id = "Speeding", name = "Speeding", fine = 150 },
	{ id = "RedLight", name = "Running a red light / stop sign", fine = 100 },
	{ id = "Careless", name = "Careless and reckless driving", fine = 300 },
	{ id = "NoLights", name = "Driving without headlights", fine = 75 },
	{ id = "Parking", name = "Illegal parking", fine = 75 },
	{ id = "Disorderly", name = "Disorderly conduct", fine = 200 },
	{ id = "Loitering", name = "Loitering", fine = 100 },
}
local citationById = {}
for _, c in citations do
	citationById[c.id] = c
end

return {
	list = list,
	byId = byId,
	citations = citations,
	citationById = citationById,
	MAX_SENTENCE = 600, -- 10 minutes, no matter how many charges
	LEFT_WHILE_CUFFED = 300, -- served on rejoin if you leave the game while cuffed
}
