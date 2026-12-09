--!strict
-- Rank ladders and XP rules per agency (blueprint 6.1, 6.2, 10.4).
-- auto = promoted automatically once XP (and cert, if any) is met.
-- Otherwise the rank is appointed by staff (admin :rank command); XP only makes you eligible.

export type Rank = {
	name: string,
	xp: number,
	auto: boolean,
	cert: string?, -- certification required (e.g. "academy")
}

-- Same XP steps for every agency so progress feels the same whatever you pick
local STEPS = { 0, 250, 1500, 4000, 8000, 15000, 25000, 40000, 60000, 80000 }

local function ladder(names: { string }, autoCount: number): { Rank }
	local list: { Rank } = {}
	for i, name in names do
		list[i] = {
			name = name,
			xp = STEPS[i] or STEPS[#STEPS],
			auto = i <= autoCount,
			cert = if i == 2 then "academy" else nil,
		}
	end
	return list
end

local ladders: { [string]: { Rank } } = {
	GPD = ladder({ "Recruit", "Police Officer I", "Police Officer II", "Corporal", "Sergeant", "Lieutenant", "Captain", "Major", "Deputy Chief", "Chief of Police" }, 3),
	OCSO = ladder({ "Deputy Recruit", "Deputy Sheriff", "Senior Deputy", "Corporal", "Sergeant", "Lieutenant", "Captain", "Major", "Chief Deputy", "Sheriff" }, 3),
	CSHP = ladder({ "Cadet", "Trooper", "Trooper First Class", "Master Trooper", "Sergeant", "First Sergeant", "Lieutenant", "Captain", "Major", "Commander" }, 3),
	SBI = ladder({ "Special Agent", "Senior Special Agent", "Supervisory Special Agent", "Assistant Director", "Director" }, 1),
	OCFD = ladder({ "Recruit", "Firefighter", "Driver/Operator", "Lieutenant", "Captain", "Battalion Chief", "Assistant Chief", "Fire Chief" }, 3),
	OCEMS = ladder({ "EMT", "Advanced EMT", "Paramedic", "Field Training Officer", "Supervisor", "Lieutenant", "Captain", "EMS Chief" }, 3),
}
-- SBI is whitelisted: agents start trained, so no academy gate on their second rank
ladders.SBI[2].cert = nil

-- XP per resolved incident, by category. P1 police calls count as emergencies.
local INCIDENT_XP: { [string]: number } = {
	["911"] = 20,
	alarm = 20,
	robbery = 20,
	panic = 35,
	fire = 30,
	person_down = 25,
	medical = 25,
	traffic_stop = 20,
	pursuit = 20,
}
local EMERGENCY_XP = 35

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

-- XP an incident is worth to a unit on it
local function incidentXP(category: string, priority: number): number
	local base = INCIDENT_XP[category] or 20
	if priority == 1 and (category == "911" or category == "alarm" or category == "robbery") then
		return EMERGENCY_XP
	end
	return base
end

return {
	ladders = ladders,
	rankIndex = rankIndex,
	incidentXP = incidentXP,
	BOOKING_XP = 20,
	ACADEMY_XP = 250,
	ON_SCENE_RANGE = 150, -- studs: units this close when an incident closes count as on scene
}
