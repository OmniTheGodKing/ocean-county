--!strict
-- Every playable side in Ocean County. Flip `enabled` to open a team up.
-- Each team needs its own BrickColor: Roblox matches spawns to teams by color.

export type TeamConfig = {
	id: string,
	name: string,
	shortName: string,
	color: BrickColor,
	enabled: boolean,
	-- Police agencies: carry cuffs, can't cuff each other.
	isLaw: boolean,
	description: string,
	-- Used only if the map has no SpawnLocation with this team's color yet.
	fallbackSpawn: Vector3,
	-- Only the owner and WHITELIST can join (everyone can in Studio)
	whitelisted: boolean?,
}

-- Roblox user ids allowed on whitelisted teams (SBI)
local WHITELIST: { number } = {}

local list: { TeamConfig } = {
	{
		id = "GPD",
		name = "Greenville Police Department",
		shortName = "GPD",
		color = BrickColor.new("Navy blue"),
		enabled = true,
		isLaw = true,
		description = "City police. Patrol Greenville.",
		fallbackSpawn = Vector3.new(-40, 1, 0),
	},
	{
		id = "Civilian",
		name = "Civilian",
		shortName = "CIV",
		color = BrickColor.new("Medium stone grey"),
		enabled = true,
		isLaw = false,
		description = "Work a job, or don't. Your call.",
		fallbackSpawn = Vector3.new(40, 1, 0),
	},

	-- County, state, fire and EMS
	{
		id = "OCSO",
		name = "Ocean County Sheriff's Office",
		shortName = "OCSO",
		color = BrickColor.new("Brown"),
		enabled = true,
		isLaw = true,
		description = "County deputies and the county jail.",
		fallbackSpawn = Vector3.new(0, 1, 60),
	},
	{
		id = "CSHP",
		name = "Carolina State Highway Patrol",
		shortName = "CSHP",
		color = BrickColor.new("Dark stone grey"),
		enabled = true,
		isLaw = true,
		description = "Troopers on I-40 and US-74.",
		fallbackSpawn = Vector3.new(0, 1, -60),
	},
	{
		id = "SBI",
		name = "State Bureau of Investigation",
		shortName = "SBI",
		color = BrickColor.new("Really black"),
		enabled = true,
		isLaw = true,
		description = "State investigators. Whitelisted.",
		fallbackSpawn = Vector3.new(60, 1, 60),
		whitelisted = true,
	},
	{
		id = "OCFD",
		name = "Ocean County Fire Department",
		shortName = "OCFD",
		color = BrickColor.new("Bright red"),
		enabled = true,
		isLaw = false,
		description = "Fire and rescue.",
		fallbackSpawn = Vector3.new(-60, 1, 60),
	},
	{
		id = "OCEMS",
		name = "Ocean County EMS",
		shortName = "EMS",
		color = BrickColor.new("Bright orange"),
		enabled = true,
		isLaw = false,
		description = "Medical calls and transport.",
		fallbackSpawn = Vector3.new(-60, 1, -60),
	},
}

local byId: { [string]: TeamConfig } = {}
for _, team in list do
	byId[team.id] = team
end

return {
	list = list,
	byId = byId,
	WHITELIST = WHITELIST,
}
