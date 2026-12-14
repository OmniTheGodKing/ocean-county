--!strict
-- Rank ladders and progression rules per agency (blueprint 6.1, 6.2, 10.4; owner decision: no incident XP).
-- Progression comes from active duty time, training (certs) and appointment. Arrests, citations,
-- treatments and the like never move rank (arrests pay cash and help unlock special teams, see ProgressionService).
--
-- Unit: duty MINUTES per agency (stored). The HUD shows hours.
-- auto = promoted automatically once the minutes (and cert, if any) are met.
-- Otherwise the rank is appointed by staff (admin :rank command); minutes only make you eligible.

export type Rank = {
	name: string,
	minutes: number, -- eligible duty minutes needed (see creditedMinutes)
	auto: boolean,
	cert: string?, -- certification required (e.g. "academy")
}

-- Eligible-minute bar per rung, same for every agency (rung 1 is on join)
local STEPS = { 0, 60, 300, 900, 1800, 3000, 4800, 7200, 9600, 12000 }
-- SBI unlocks with arrests, hours and an academy (TeamConfig): rung 1 on join, then all appointed (no academy gate on rung 2)
local SBI_STEPS = { 0, 900, 1800, 3000, 4800 }

local function ladder(names: { string }, steps: { number }, autoCount: number, certs: { [number]: string }): { Rank }
	local list: { Rank } = {}
	for i, name in names do
		list[i] = {
			name = name,
			minutes = steps[i] or steps[#steps],
			auto = i <= autoCount,
			cert = certs[i],
		}
	end
	return list
end

local TRAINED_CERTS = { [2] = "academy", [3] = "field_training" }

local ladders: { [string]: { Rank } } = {
	GPD = ladder({ "Recruit", "Police Officer I", "Police Officer II", "Corporal", "Sergeant", "Lieutenant", "Captain", "Major", "Deputy Chief", "Chief of Police" }, STEPS, 3, TRAINED_CERTS),
	OCSO = ladder({ "Deputy Recruit", "Deputy Sheriff", "Senior Deputy", "Corporal", "Sergeant", "Lieutenant", "Captain", "Major", "Chief Deputy", "Sheriff" }, STEPS, 3, TRAINED_CERTS),
	CSHP = ladder({ "Cadet", "Trooper", "Trooper First Class", "Master Trooper", "Sergeant", "First Sergeant", "Lieutenant", "Captain", "Major", "Commander" }, STEPS, 3, TRAINED_CERTS),
	SBI = ladder({ "Special Agent", "Senior Special Agent", "Supervisory Special Agent", "Assistant Director", "Director" }, SBI_STEPS, 1, {}),
	OCFD = ladder({ "Recruit", "Firefighter", "Driver/Operator", "Lieutenant", "Captain", "Battalion Chief", "Assistant Chief", "Fire Chief" }, STEPS, 3, TRAINED_CERTS),
	OCEMS = ladder({ "EMT", "Advanced EMT", "Paramedic", "Field Training Officer", "Supervisor", "Lieutenant", "Captain", "EMS Chief" }, STEPS, 3, TRAINED_CERTS),
}

-- Cross-agency credit for ELIGIBILITY only (the stored minutes per agency are never changed).
-- Agencies in the same group count CROSS_CREDIT of each other's minutes. No credit across groups.
local CREDIT_GROUPS: { { string } } = {
	{ "GPD", "OCSO", "CSHP", "SBI" },
	{ "OCFD", "OCEMS" },
}
local CROSS_CREDIT = 0.5

local function rankIndex(teamId: string, name: string?): number
	local list = ladders[teamId]
	if not list or not name then
		return 1
	end
	for i, r in list do
		if r.name == name then
			return i
		end
	end
	return 1
end

-- Eligible minutes for an agency: its own plus half of the others in its group.
-- minutesByAgency maps team id -> stored minutes.
local function creditedMinutes(teamId: string, minutesByAgency: { [string]: number }): number
	local total = minutesByAgency[teamId] or 0
	for _, group in CREDIT_GROUPS do
		if table.find(group, teamId) then
			for _, other in group do
				if other ~= teamId then
					total += (minutesByAgency[other] or 0) * CROSS_CREDIT
				end
			end
		end
	end
	return total
end

-- The ladder index of the rung that needs a cert, or nil if the agency has none
local function certRung(teamId: string, cert: string): number?
	local list = ladders[teamId]
	if not list then
		return nil
	end
	for i, r in list do
		if r.cert == cert then
			return i
		end
	end
	return nil
end

return {
	ladders = ladders,
	rankIndex = rankIndex,
	creditedMinutes = creditedMinutes,
	certRung = certRung,
	CROSS_CREDIT = CROSS_CREDIT,
	DAILY_CAP_MINUTES = 360, -- duty minutes per UTC day that count toward progression (pay unaffected)
	ON_SCENE_RANGE = 150, -- studs: units this close when an incident closes count as on scene
	-- Field training (cert "field_training"), same module for every agency that has the rung
	FIELD_TRAINING = {
		cert = "field_training",
		checkpoints = 4, -- distinct PatrolCheckpoint parts to visit
		checkpointRange = 20, -- studs
		incidents = 3, -- calls attended after reaching rung 2
		radio = true, -- set a radio status once
	},
}
