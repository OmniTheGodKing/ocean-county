--!strict
-- Phone inbox (Addendum Phase 3). Each player's mail lives in their profile (newest first, capped).
-- Other services call MailService.send(player, from, subject, body). The unread count goes to the owner
-- through PrivateStatus ("mailUnread"); the phone reads the inbox and the Bank list through the Phone
-- RemoteFunction (everything here is private to that player).
--
--   MailService.send(player, from, subject, body) -> boolean   (false if the profile isn't loaded)
--   Phone:InvokeServer("bank" | "mail" | "read" id | "delete" id | "readAll")
--
-- Requires DataService and PrivateStatus only, so VehicleRecords and others can require it freely.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local PrivateStatus = require(script.Parent.PrivateStatus)
local RateLimit = require(script.Parent.RateLimit)

local MAX_MAIL = 30
local MAX_SUBJECT = 60
local MAX_BODY = 300
local MAX_FROM = 30

local phone = ReplicatedStorage.Remotes.Phone :: RemoteFunction

local MailService = {}

local function unreadCount(profile: DataService.Profile): number
	local n = 0
	for _, m in profile.mail do
		if not m.read then
			n += 1
		end
	end
	return n
end

local function pushUnread(player: Player, profile: DataService.Profile)
	PrivateStatus.set(player, { mailUnread = unreadCount(profile) })
end

function MailService.send(player: Player, from: string, subject: string, body: string): boolean
	local profile = DataService.get(player)
	if not profile then
		return false
	end
	table.insert(profile.mail, 1, {
		id = HttpService:GenerateGUID(false),
		t = os.time(),
		from = string.sub(from, 1, MAX_FROM),
		subject = string.sub(subject, 1, MAX_SUBJECT),
		body = string.sub(body, 1, MAX_BODY),
		read = false,
	})
	while #profile.mail > MAX_MAIL do
		table.remove(profile.mail) -- oldest goes first
	end
	pushUnread(player, profile)
	return true
end

local function inboxView(profile: DataService.Profile): { any }
	local list = {}
	for _, m in profile.mail do
		table.insert(list, { id = m.id, t = m.t, from = m.from, subject = m.subject, body = m.body, read = m.read })
	end
	return list
end

local function mailReply(profile: DataService.Profile): { [string]: any }
	return { ok = true, mail = inboxView(profile), unread = unreadCount(profile) }
end

local function handle(player: Player, action: unknown, arg: unknown): { [string]: any }
	if typeof(action) ~= "string" then
		return { ok = false }
	end
	local profile = DataService.get(player)
	if not profile then
		return { ok = false }
	end
	if action == "bank" then
		return { ok = true, cash = profile.cash, entries = DataService.recentMoney(player) }
	elseif action == "mail" then
		return mailReply(profile)
	elseif action == "readAll" then
		for _, m in profile.mail do
			m.read = true
		end
		pushUnread(player, profile)
		return mailReply(profile)
	elseif action == "read" or action == "delete" then
		if typeof(arg) ~= "string" or #arg > 64 then
			return { ok = false }
		end
		for i, m in profile.mail do
			if m.id == arg then
				if action == "read" then
					m.read = true
				else
					table.remove(profile.mail, i)
				end
				break
			end
		end
		pushUnread(player, profile)
		return mailReply(profile)
	end
	return { ok = false }
end

function MailService.start()
	phone.OnServerInvoke = function(player: Player, action: unknown, arg: unknown)
		if not RateLimit.allow(player, "Phone", 6, 2) then
			return { ok = false }
		end
		return handle(player, action, arg)
	end

	DataService.onLoaded(function(player, profile)
		if not profile.mailWelcomed then
			profile.mailWelcomed = true
			MailService.send(
				player,
				"Ocean County",
				"Welcome to Ocean County",
				"This is your phone. Bank, mail, fines, your cars, jobs, 911 and your status are all in one place. Open it any time with O or the Phone button."
			)
		else
			pushUnread(player, profile)
		end
	end)
end

return MailService
