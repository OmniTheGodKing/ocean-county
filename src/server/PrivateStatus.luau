--!strict
-- One private payload per player, sent only to that player over the PrivateStatus remote
-- (player attributes replicate to everyone, so anything private goes here instead).
-- Sections today: wanted, crimeTitle (CrimeService), jail (JailService via CrimeService.pushStatus),
-- progress (ProgressionService). Each send carries every section, so clients replace their copy.
-- Requires nothing from other services, so any of them can use it without a require cycle.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RESEND_SECONDS = 15 -- covers a client whose scripts loaded after the first push
local LOAD_DELAY = 3

local remote = ReplicatedStorage.Remotes.PrivateStatus :: RemoteEvent

local PrivateStatus = {}

local sections: { [Player]: { [string]: any } } = {}

local function send(player: Player)
	if player.Parent ~= Players then
		return
	end
	remote:FireClient(player, sections[player] or {})
end

-- patch values: a table/string/number sets the section, false clears it. Sends right away.
function PrivateStatus.set(player: Player, patch: { [string]: any })
	local mine = sections[player]
	if not mine then
		mine = {}
		sections[player] = mine
	end
	for key, value in patch do
		mine[key] = if value == false then nil else value
	end
	send(player)
end

function PrivateStatus.resend(player: Player)
	send(player)
end

Players.PlayerAdded:Connect(function(player)
	task.delay(LOAD_DELAY, send, player)
end)
Players.PlayerRemoving:Connect(function(player)
	task.defer(function()
		sections[player] = nil
	end)
end)

task.spawn(function()
	while true do
		task.wait(RESEND_SECONDS)
		for player in sections do
			send(player)
		end
	end
end)

return PrivateStatus
