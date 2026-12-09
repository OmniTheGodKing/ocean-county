--!strict
-- Spam protection and reward-farming guards. Server only.
--
--   RateLimit.allow(player, key, rate, per)   token bucket: `rate` actions per `per` seconds (default 1s)
--   RateLimit.cooldown(player, key, seconds)  one action per `seconds`; returns ok, seconds left
--   RateLimit.pair(key, seconds)              server-wide cooldown on any string key, e.g. "arrest:12:34"
--                                             (survives the players leaving, so rejoining doesn't reset it)
--   RateLimit.lastAction(player)              when this player last did anything through a remote (os.clock)

local Players = game:GetService("Players")

type Bucket = { tokens: number, last: number }

local RateLimit = {}

local buckets: { [Player]: { [string]: Bucket } } = {}
local cooldowns: { [Player]: { [string]: number } } = {}
local pairs_: { [string]: number } = {}
local lastAction: { [Player]: number } = {}

function RateLimit.allow(player: Player, key: string, rate: number, per: number?): boolean
	local window = per or 1
	local now = os.clock()
	lastAction[player] = now
	local mine = buckets[player]
	if not mine then
		mine = {}
		buckets[player] = mine
	end
	local bucket = mine[key]
	if not bucket then
		bucket = { tokens = rate, last = now }
		mine[key] = bucket
	end
	bucket.tokens = math.min(rate, bucket.tokens + (now - bucket.last) * rate / window)
	bucket.last = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

function RateLimit.cooldown(player: Player, key: string, seconds: number): (boolean, number)
	local now = os.clock()
	local mine = cooldowns[player]
	if not mine then
		mine = {}
		cooldowns[player] = mine
	end
	local readyAt = mine[key] or 0
	if now < readyAt then
		return false, readyAt - now
	end
	mine[key] = now + seconds
	return true, 0
end

-- True (and starts the cooldown) if `key` hasn't been used in the last `seconds`.
function RateLimit.pair(key: string, seconds: number): boolean
	local now = os.clock()
	if (pairs_[key] or 0) > now then
		return false
	end
	pairs_[key] = now + seconds
	return true
end

function RateLimit.lastAction(player: Player): number
	return lastAction[player] or 0
end

Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
	cooldowns[player] = nil
	lastAction[player] = nil
end)

-- Drop expired pair keys now and then so the table doesn't grow forever
task.spawn(function()
	while true do
		task.wait(120)
		local now = os.clock()
		for key, expires in pairs_ do
			if expires <= now then
				pairs_[key] = nil
			end
		end
	end
end)

return RateLimit
