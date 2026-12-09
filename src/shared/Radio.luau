--!strict
-- Radio channels and preset status messages. Both sides read this.

export type Channel = {
	id: string,
	name: string,
	teams: { string }?, -- nil = every emergency team (police, fire, EMS)
	color: Color3,
}

export type Preset = {
	id: string,
	label: string, -- button text
	text: string, -- what goes out on the radio
	status: string?, -- unit status it sets, if any
}

local channels: { Channel } = {
	{ id = "County", name = "Countywide", teams = nil, color = Color3.fromRGB(230, 190, 60) },
	{ id = "GPD", name = "GPD Dispatch", teams = { "GPD" }, color = Color3.fromRGB(90, 140, 255) },
	{ id = "OCSO", name = "OCSO Dispatch", teams = { "OCSO" }, color = Color3.fromRGB(200, 150, 90) },
	{ id = "CSHP", name = "Highway Patrol", teams = { "CSHP" }, color = Color3.fromRGB(170, 170, 180) },
	{ id = "SBI", name = "SBI", teams = { "SBI" }, color = Color3.fromRGB(140, 220, 160) },
	{ id = "Fire", name = "Fire Ops", teams = { "OCFD" }, color = Color3.fromRGB(255, 90, 70) },
	{ id = "EMS", name = "EMS Ops", teams = { "OCEMS" }, color = Color3.fromRGB(255, 160, 60) },
}

local presets: { Preset } = {
	{ id = "available", label = "Available", text = "10-8, available for calls", status = "available" },
	{ id = "enroute", label = "En route", text = "En route", status = "enroute" },
	{ id = "onscene", label = "On scene", text = "On scene", status = "onscene" },
	{ id = "transporting", label = "Transporting", text = "Transporting", status = "transporting" },
	{ id = "unavailable", label = "Unavailable", text = "10-7, unavailable", status = "unavailable" },
	{ id = "backup", label = "Need backup", text = "Requesting backup at my location", status = nil },
	{ id = "code4", label = "Code 4", text = "Code 4, scene is secure", status = nil },
}

local channelById: { [string]: Channel } = {}
for _, c in channels do
	channelById[c.id] = c
end
local presetById: { [string]: Preset } = {}
for _, p in presets do
	presetById[p.id] = p
end

local EMERGENCY_TEAMS = { GPD = true, OCSO = true, CSHP = true, SBI = true, OCFD = true, OCEMS = true }

-- Can someone on this team use (send on and hear) this channel?
local function canUse(teamId: string?, channelId: string): boolean
	local channel = channelById[channelId]
	if not channel or not teamId or not EMERGENCY_TEAMS[teamId] then
		return false
	end
	return channel.teams == nil or table.find(channel.teams, teamId) ~= nil
end

-- The team's own channel (where the radio opens by default)
local function homeChannel(teamId: string?): string
	for _, c in channels do
		if c.teams and teamId and table.find(c.teams, teamId) then
			return c.id
		end
	end
	return "County"
end

return {
	channels = channels,
	channelById = channelById,
	presets = presets,
	presetById = presetById,
	canUse = canUse,
	homeChannel = homeChannel,
	MAX_LENGTH = 100,
}
