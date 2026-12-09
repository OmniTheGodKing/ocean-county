--!strict
-- Server-only jail state. Requires nothing, so any service can read it without a require cycle.
-- JailService is the only writer. Release time and reason are private (never player attributes,
-- those replicate to every client); the jailed player gets their own copy via PrivateStatus.
-- The public boolean attribute InCustody is fine: being in the jail is visible in the world anyway.

export type JailInfo = { untilTime: number, reason: string }

local CustodyState = {}

local jailed: { [Player]: JailInfo? } = {}

function CustodyState.set(player: Player, info: JailInfo?)
	jailed[player] = info
	player:SetAttribute("InCustody", if info then true else nil)
end

function CustodyState.get(player: Player): JailInfo?
	return jailed[player]
end

function CustodyState.isJailed(player: Player): boolean
	return jailed[player] ~= nil
end

-- Drop the record without touching attributes (player already leaving)
function CustodyState.forget(player: Player)
	jailed[player] = nil
end

return CustodyState
