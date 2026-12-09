--!strict
-- Criminal gameplay numbers (blueprint 8). Fictional, server-controlled events.

export type Tier = {
	id: string,
	name: string,
	reward: number,
	cooldown: number, -- seconds before the same location can be hit again
	minPolice: number, -- officers on duty needed to start it (ignored in Studio)
	wantedLevel: number,
	rep: number, -- criminal reputation gained
	major: boolean, -- only one major event can be active per server
	hold: number, -- seconds to hold the prompt
}

local tiers: { [string]: Tier } = {
	store = { id = "store", name = "Convenience store", reward = 450, cooldown = 360, minPolice = 2, wantedLevel = 2, rep = 1, major = false, hold = 8 },
	commercial = { id = "commercial", name = "Commercial", reward = 900, cooldown = 600, minPolice = 3, wantedLevel = 3, rep = 2, major = false, hold = 12 },
	warehouse = { id = "warehouse", name = "Warehouse", reward = 1200, cooldown = 900, minPolice = 3, wantedLevel = 3, rep = 3, major = true, hold = 15 },
	bank = { id = "bank", name = "Bank", reward = 2500, cooldown = 1500, minPolice = 5, wantedLevel = 4, rep = 5, major = true, hold = 20 },
}

-- Seconds of wanted status per level
local WANTED_SECONDS = { 240, 360, 480, 600 }

-- Cosmetic titles only. Reputation never makes you stronger.
local TITLES: { { rep: number, title: string } } = {
	{ rep = 150, title = "Kingpin" },
	{ rep = 75, title = "Career Criminal" },
	{ rep = 30, title = "Known to Police" },
	{ rep = 10, title = "Small-Time Crook" },
}

local function titleFor(rep: number): string?
	for _, t in TITLES do
		if rep >= t.rep then
			return t.title
		end
	end
	return nil
end

local function wantedSeconds(level: number): number
	return WANTED_SECONDS[math.clamp(math.floor(level), 1, #WANTED_SECONDS)]
end

return {
	tiers = tiers,
	wantedSeconds = wantedSeconds,
	titleFor = titleFor,
	MAX_LEVEL = #WANTED_SECONDS,
	-- Shooting someone (non-police) puts you at this level
	ASSAULT_LEVEL = 3,
}
