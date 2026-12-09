--!strict
-- Central scheduler for generated work (addendum section 3). Services register generators;
-- the director decides when each may spawn, based on who is on duty and what is already open.
-- Players come first: generated work never piles on while a player-made call sits unanswered.
--
--   EventDirector.register(gen)   -- from a service's start(); the director never requires services
--   EventDirector.start()         -- begins the 10s tick
--   EventDirector.status()        -- { string } lines for :director

local IncidentService = require(script.Parent.IncidentService)
local Roles = require(game:GetService("ReplicatedStorage").Shared.Roles)
local Util = require(game:GetService("ReplicatedStorage").Shared.Util)

export type Generator = {
	id: string,
	role: string, -- "police" / "fire" / "ems" / "tow", or "any" with `roles` listing the roles that count
	roles: { string }?, -- for role "any": spawns while at least one of these has someone on duty
	cooldown: number, -- min seconds between spawns
	maxConcurrent: number, -- open generated incidents from this generator
	perDutyPlayer: number, -- target open generated work per on-duty player
	idleBeforeSpawn: number, -- role must have had no open work for this long
	canSpawn: (() -> boolean)?,
	spawn: () -> number?, -- returns the incident id, or nil if nothing spawned
}

local TICK = 10

local AUDIENCE: { [string]: IncidentService.Audience } = {
	police = "police",
	fire = "fire",
	ems = "medical",
	tow = "tow",
	mechanic = "mechanic",
	publicworks = "publicworks",
}

local EventDirector = {}

local generators: { Generator } = {}
local lastSpawn: { [string]: number } = {}
local roleLastBusy: { [string]: number } = {} -- role -> last time it had open work

local now = Util.now

local function isOpen(incident: IncidentService.Incident): boolean
	return incident.status == "pending" or incident.status == "active"
end

local function openForGenerator(id: string): number
	local n = 0
	for _, incident in IncidentService.active() do
		if isOpen(incident) and incident.generatorId == id then
			n += 1
		end
	end
	return n
end

local function roleHasOpenWork(role: string): boolean
	local audience = AUDIENCE[role]
	for _, incident in IncidentService.active() do
		if isOpen(incident) and incident.audience == audience then
			return true
		end
	end
	return false
end

-- A player-made incident for this role that nobody has picked up yet
local function playerDemandWaiting(role: string): boolean
	local audience = AUDIENCE[role]
	for _, incident in IncidentService.active() do
		if isOpen(incident) and incident.audience == audience and incident.source == "player" and next(incident.units) == nil then
			return true
		end
	end
	return false
end

local function targetFor(gen: Generator, onDuty: number): number
	return math.min(gen.maxConcurrent, math.ceil(onDuty * gen.perDutyPlayer))
end

-- The roles a generator cares about: its own role, or the list for a composite ("any") generator
local function rolesOf(gen: Generator): { string }
	if gen.role == "any" then
		return gen.roles or {}
	end
	return { gen.role }
end

local function dutyCount(gen: Generator): number
	local n = 0
	for _, role in rolesOf(gen) do
		n += #Roles.onDuty(role)
	end
	return n
end

local function demandWaiting(gen: Generator): boolean
	for _, role in rolesOf(gen) do
		if playerDemandWaiting(role) then
			return true
		end
	end
	return false
end

-- Latest time any of the generator's roles had open work
local function lastBusy(gen: Generator): number
	local latest = -math.huge
	for _, role in rolesOf(gen) do
		latest = math.max(latest, roleLastBusy[role] or -math.huge)
	end
	return latest
end

function EventDirector.register(gen: Generator)
	table.insert(generators, gen)
	lastSpawn[gen.id] = now() -- first spawn waits one cooldown, like the old timers
end

local function tick()
	local t = now()
	for role in AUDIENCE do
		if roleHasOpenWork(role) then
			roleLastBusy[role] = t
		end
	end
	for _, gen in generators do
		local onDuty = dutyCount(gen)
		if onDuty == 0 then
			continue
		end
		if openForGenerator(gen.id) >= targetFor(gen, onDuty) then
			continue
		end
		if demandWaiting(gen) then
			continue
		end
		if t - (lastSpawn[gen.id] or 0) < gen.cooldown then
			continue
		end
		if gen.idleBeforeSpawn > 0 and t - lastBusy(gen) < gen.idleBeforeSpawn then
			continue
		end
		if gen.canSpawn and not gen.canSpawn() then
			continue
		end
		local spawnFn = gen.spawn
		local ok, result = pcall(function(): number?
			return spawnFn()
		end)
		if not ok then
			warn(`[EventDirector] {gen.id} spawn failed: {result}`)
			lastSpawn[gen.id] = t -- don't retry every tick
			continue
		end
		if result then
			lastSpawn[gen.id] = t
			local incident = IncidentService.get(result)
			if incident and not incident.generatorId then
				incident.generatorId = gen.id
			end
		end
	end
end

function EventDirector.status(): { string }
	local t = now()
	local lines = {}
	for _, gen in generators do
		local onDuty = dutyCount(gen)
		local open = openForGenerator(gen.id)
		local cooldownLeft = math.max(0, math.ceil(gen.cooldown - (t - (lastSpawn[gen.id] or 0))))
		local age = math.floor(t - (lastSpawn[gen.id] or 0))
		table.insert(
			lines,
			`{gen.id} [{if gen.role == "any" then table.concat(rolesOf(gen), "/") else gen.role}] duty {onDuty}, open {open}/{targetFor(gen, onDuty)}, ready in {cooldownLeft}s, last spawn {age}s ago`
		)
	end
	if #lines == 0 then
		table.insert(lines, "No generators registered.")
	end
	return lines
end

function EventDirector.start()
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(tick :: () -> any)
			if not ok then
				warn(`[EventDirector] tick failed: {err}`)
			end
		end
	end)
end

return EventDirector
