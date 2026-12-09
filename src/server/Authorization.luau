--!strict
-- Temporary legal authority: "this officer may know X about that person, because of Y".
-- Server memory only, never replicated. Grants have a source (why), a scope (what it unlocks)
-- and an optional expiry. Nothing here is a yes/no question a client can ask.
--
-- Granted by: traffic stops (driver, until the stop ends), cuffing (until uncuffed + 5 min),
-- booking (10 min), observed speeding (traffic_stop scope, 120s). Cleared when either side leaves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Shared.Util)

-- "identity": MDT person lookup / ID. "traffic_stop": may start a stop on that driver (observed violation).
export type Scope = "identity" | "traffic_stop"

type Grant = {
	expiresAt: number?, -- nil = until revoked
}

local Authorization = {}

-- [officer][target][scope][source] = grant
local grants: { [Player]: { [Player]: { [string]: { [string]: Grant } } } } = {}

local now = Util.now

function Authorization.grant(officer: Player, target: Player, scope: Scope, source: string, expiresAt: number?)
	if officer == target then
		return
	end
	local byTarget = grants[officer]
	if not byTarget then
		byTarget = {}
		grants[officer] = byTarget
	end
	local byScope = byTarget[target]
	if not byScope then
		byScope = {}
		byTarget[target] = byScope
	end
	local bySource = byScope[scope]
	if not bySource then
		bySource = {}
		byScope[scope] = bySource
	end
	bySource[source] = { expiresAt = expiresAt }
end

function Authorization.has(officer: Player, target: Player, scope: Scope): boolean
	local byTarget = grants[officer]
	local byScope = byTarget and byTarget[target]
	local bySource = byScope and byScope[scope]
	if not bySource then
		return false
	end
	local t = now()
	local found = false
	for source, grant in bySource do
		local expiresAt = grant.expiresAt
		if expiresAt ~= nil and expiresAt <= t then
			bySource[source] = nil -- expired grounds create no authority
		else
			found = true
		end
	end
	return found
end

-- True if this one source holds a live grant (grounds from a specific origin, e.g. "traffic_stop")
function Authorization.hasSource(officer: Player, target: Player, scope: Scope, source: string): boolean
	local byTarget = grants[officer]
	local byScope = byTarget and byTarget[target]
	local bySource = byScope and byScope[scope]
	local grant = bySource and bySource[source]
	if not grant then
		return false
	end
	local expiresAt = grant.expiresAt
	if expiresAt ~= nil and expiresAt <= now() then
		(bySource :: { [string]: Grant })[source] = nil
		return false
	end
	return true
end

-- source nil = every source for that scope
function Authorization.revoke(officer: Player, target: Player, scope: Scope, source: string?)
	local byTarget = grants[officer]
	local byScope = byTarget and byTarget[target]
	local bySource = byScope and byScope[scope]
	if not bySource then
		return
	end
	if source then
		bySource[source] = nil
	else
		byScope[scope] = nil
	end
end

function Authorization.start()
	Players.PlayerRemoving:Connect(function(player)
		grants[player] = nil
		for _, byTarget in grants do
			byTarget[player] = nil
		end
	end)
end

return Authorization
