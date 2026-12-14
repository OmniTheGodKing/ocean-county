--!strict
-- Everything on the Jobs menu in one list: agencies, their specialized units, plain Civilian and the
-- civilian jobs. Built from TeamConfig and Jobs, so add a team or a job there, not here.
-- Both sides read it. Slot counts come from Team and Job, which already replicate.

local Players = game:GetService("Players")

local Jobs = require(script.Parent.Jobs)
local TeamConfig = require(script.Parent.TeamConfig)

export type Entry = {
	id: string, -- team id, unit id or civilian job id
	name: string,
	description: string,
	color: Color3,
	teamId: string, -- the agency this plays as ("GPD" for SWAT, "Civilian" for a trucker)
	unitId: string?,
	jobId: string?,
	slots: number?, -- nil = no limit
	emergency: boolean, -- gets a callsign
	requires: TeamConfig.Requirements?,
}

local list: { Entry } = {}
local byId: { [string]: Entry } = {}

local function add(entry: Entry)
	table.insert(list, entry)
	byId[entry.id] = entry
end

for _, team in TeamConfig.list do
	if not team.enabled or team.id == "Civilian" then
		continue
	end
	add({
		id = team.id,
		name = team.name,
		description = team.description,
		color = team.color.Color,
		teamId = team.id,
		slots = team.slots,
		emergency = true,
		requires = team.requires,
	})
	for _, unit in TeamConfig.units do
		if unit.agency == team.id then
			add({
				id = unit.id,
				name = unit.name,
				description = unit.description,
				color = unit.color.Color,
				teamId = team.id,
				unitId = unit.id,
				slots = unit.slots,
				emergency = true,
				requires = unit.requires,
			})
		end
	end
end

local civilian = TeamConfig.byId.Civilian
add({
	id = "Civilian",
	name = "Civilian",
	description = "Free roam. No job, no uniform, your call.",
	color = civilian.color.Color,
	teamId = "Civilian",
	emergency = false,
})
for _, job in Jobs.list do
	add({
		id = job.id,
		name = job.name,
		description = job.description,
		color = civilian.color.Color,
		teamId = "Civilian",
		jobId = job.id,
		slots = job.slots,
		emergency = false,
	})
end

local JobList = { list = list, byId = byId }

-- The entry this player is on right now, or nil while they're still picking
function JobList.entryOf(player: Player): Entry?
	local team = player.Team
	if not team then
		return nil
	end
	local id: any = team:GetAttribute("UnitId") or team:GetAttribute("TeamId")
	if id == "Civilian" then
		id = player:GetAttribute("Job") or id
	end
	return if typeof(id) == "string" then byId[id] else nil
end

-- Players per entry id, for the whole server
function JobList.counts(): { [string]: number }
	local counts: { [string]: number } = {}
	for _, player in Players:GetPlayers() do
		local entry = JobList.entryOf(player)
		if entry then
			counts[entry.id] = (counts[entry.id] or 0) + 1
		end
	end
	return counts
end

function JobList.isFull(entry: Entry): boolean
	return entry.slots ~= nil and (JobList.counts()[entry.id] or 0) >= entry.slots
end

return JobList
