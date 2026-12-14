--!strict
-- Radio channels, who may use them, and preset status messages. Both sides read this.
--
-- Channels (Berkeley County style): Primary, Alt, Team, Watchlist. A player starts on No Channel.
-- Old ids still work for RadioService.broadcast: "County" means Primary, an agency id ("GPD", "OCSO",
-- "CSHP", "SBI", "Fire", "EMS") means that agency's Team channel (see Radio.resolve).

local TeamConfig = require(script.Parent.TeamConfig)

export type Channel = {
	id: string,
	name: string, -- tab text
	short: string,
	color: Color3,
	blurb: string,
}

export type Preset = {
	id: string,
	label: string, -- button text
	text: string, -- what goes out on the radio
	status: string?, -- unit status it sets, if any
}

local channels: { Channel } = {
	{ id = "Primary", name = "Primary", short = "PRMY", color = Color3.fromRGB(230, 190, 60), blurb = "Every responder and Public Works." },
	{ id = "Alt", name = "Alt", short = "ALT", color = Color3.fromRGB(150, 170, 200), blurb = "Same people as Primary, for side traffic." },
	{ id = "Team", name = "Team", short = "TEAM", color = Color3.fromRGB(90, 140, 255), blurb = "Just your own agency." },
	{ id = "Watchlist", name = "Watchlist", short = "WTLST", color = Color3.fromRGB(255, 120, 90), blurb = "Police only. BOLO and vehicle notices land here." },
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

-- Old channel ids -> agency team ids (their Team channel)
local LEGACY_AGENCY: { [string]: string } = {
	GPD = "GPD",
	OCSO = "OCSO",
	CSHP = "CSHP",
	SBI = "SBI",
	Fire = "OCFD",
	EMS = "OCEMS",
}

local EMERGENCY_TEAMS = { GPD = true, OCSO = true, CSHP = true, SBI = true, OCFD = true, OCEMS = true }

-- Maps any channel id (new or old) to the new channel id, plus the agency team it is limited to.
-- Returns nil for an id nobody knows.
local function resolve(id: string): (string?, string?)
	if channelById[id] then
		return id, nil
	elseif id == "County" then
		return "Primary", nil
	end
	local agency = LEGACY_AGENCY[id]
	if agency then
		return "Team", agency
	end
	return nil, nil
end

-- Does this team (and civilian job) carry a radio at all? Public Works counts.
local function hasRadio(teamId: string?, job: string?): boolean
	if not teamId then
		return false
	end
	return EMERGENCY_TEAMS[teamId] == true or (teamId == "Civilian" and job == "PublicWorks")
end

local function isLawTeam(teamId: string?): boolean
	local config = if teamId then TeamConfig.byId[teamId] else nil
	return config ~= nil and config.isLaw
end

-- Can someone on this team (with this civilian job) use (send on and hear) this channel?
-- Accepts old ids too.
local function canUse(teamId: string?, channelId: string, job: string?): boolean
	local id, agency = resolve(channelId)
	if not id or not hasRadio(teamId, job) then
		return false
	end
	if agency and agency ~= teamId then
		return false
	end
	if id == "Team" then
		return teamId ~= nil and EMERGENCY_TEAMS[teamId] == true
	elseif id == "Watchlist" then
		return isLawTeam(teamId)
	end
	return true
end

-- Channels this player could pick, in tab order
local function available(teamId: string?, job: string?): { Channel }
	local list = {}
	for _, c in channels do
		if canUse(teamId, c.id, job) then
			table.insert(list, c)
		end
	end
	return list
end

-- Where a team's radio opens when you want a sensible default (the app itself starts on No Channel)
local function homeChannel(teamId: string?): string
	return if teamId and EMERGENCY_TEAMS[teamId] then "Team" else "Primary"
end

return {
	channels = channels,
	channelById = channelById,
	presets = presets,
	presetById = presetById,
	resolve = resolve,
	hasRadio = hasRadio,
	canUse = canUse,
	available = available,
	homeChannel = homeChannel,
	isLawTeam = isLawTeam,
	MAX_LENGTH = 100,
	NO_CHANNEL_PROMPT = "Pick a channel above to start communicating!",
}
