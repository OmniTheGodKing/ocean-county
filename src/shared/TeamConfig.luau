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
	slots: number?, -- nil = no limit (slot numbers are proposals, tune in playtests)
	requires: Requirements?,
}

-- What an officer needs before a team opens up. Checked on the server (ProgressionService.requirements).
-- agency set: academy and duty hours in that agency. nil: academy in any law agency, hours across all of them.
-- Arrests always count from every law agency.
export type Requirements = { arrests: number, hours: number, agency: string? }

-- A specialized unit inside an agency. It gets its own Roblox team and slots, but the team carries the
-- agency's TeamId (plus a UnitId), so ranks, pay, vehicles, radio and loadouts all follow the agency.
export type UnitConfig = {
	id: string,
	agency: string,
	name: string,
	color: BrickColor,
	description: string,
	slots: number,
	requires: Requirements,
}

local units: { UnitConfig } = {
	{
		id = "SWAT",
		agency = "GPD",
		name = "GPD SWAT",
		color = BrickColor.new("Deep blue"),
		description = "Greenville's tactical team. High-risk warrants, barricades and armed robberies.",
		slots = 4,
		requires = { arrests = 10, hours = 3, agency = "GPD" },
	},
	{
		id = "SERT",
		agency = "OCSO",
		name = "OCSO SERT",
		color = BrickColor.new("Reddish brown"),
		description = "Sheriff's Emergency Response Team. Tactical calls out in the county and at the jail.",
		slots = 4,
		requires = { arrests = 10, hours = 3, agency = "OCSO" },
	},
	{
		id = "ERT",
		agency = "CSHP",
		name = "CSHP ERT",
		color = BrickColor.new("Smoky grey"),
		description = "Highway Patrol's Emergency Response Team. Backs up any agency on high-risk calls.",
		slots = 4,
		requires = { arrests = 10, hours = 3, agency = "CSHP" },
	},
}

local list: { TeamConfig } = {
	{
		id = "GPD",
		name = "Greenville Police Department",
		slots = 10,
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
		slots = 8,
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
		slots = 6,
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
		slots = 4,
		shortName = "SBI",
		color = BrickColor.new("Really black"),
		enabled = true,
		isLaw = true,
		description = "State investigators. Work the bigger cases across the county.",
		fallbackSpawn = Vector3.new(60, 1, 60),
		requires = { arrests = 25, hours = 10 },
	},
	{
		id = "OCFD",
		name = "Ocean County Fire Department",
		slots = 6,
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
		slots = 6,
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
	units = units,
}
