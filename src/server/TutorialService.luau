--!strict
-- First-join onboarding state. The profile keeps tutorial = { done, path }; the owner gets it through
-- PrivateStatus ("tutorial"). Existing players are migrated to done = true (DataService v12).
--
-- There is no remote for the client to report "done" or the chosen path yet (see the report: it needs a
-- TutorialAction RemoteEvent in default.project.json). Until then:
--   * the checklist ticks and the Dismiss button live on the client only
--   * the server marks the tutorial done after PLAYED_SECONDS in the server, so it stops showing on later joins
-- TutorialService.finish / setPath are ready for that remote to call.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local PrivateStatus = require(script.Parent.PrivateStatus)
local RateLimit = require(script.Parent.RateLimit)

local PLAYED_SECONDS = 30 * 60
local CHECK_EVERY = 30

local VALID_PATHS: { [string]: boolean } = { police = true, fire = true, civilian = true, explore = true }

local TutorialService = {}

local joinedAt: { [Player]: number } = {}

local function push(player: Player)
	local profile = DataService.get(player)
	if profile then
		PrivateStatus.set(player, { tutorial = { done = profile.tutorial.done, path = profile.tutorial.path } })
	end
end

-- Marks the tutorial done (the welcome card and checklist stop showing on later joins)
function TutorialService.finish(player: Player)
	local profile = DataService.get(player)
	if profile and not profile.tutorial.done then
		profile.tutorial.done = true
		push(player)
	end
end

-- Remembers the path they picked. Ignores anything that isn't one of the known paths.
function TutorialService.setPath(player: Player, path: unknown)
	local profile = DataService.get(player)
	if profile and typeof(path) == "string" and VALID_PATHS[path] then
		profile.tutorial.path = path
		push(player)
	end
end

function TutorialService.start()
	local tutorialRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Tutorial") :: RemoteEvent
	tutorialRemote.OnServerEvent:Connect(function(player: Player, action: unknown, arg: unknown)
		if not RateLimit.allow(player, "Tutorial", 4, 5) then
			return
		end
		if action == "path" and typeof(arg) == "string" then
			TutorialService.setPath(player, arg)
		elseif action == "done" then
			TutorialService.finish(player)
		end
	end)

	DataService.onLoaded(function(player)
		joinedAt[player] = os.clock()
		push(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		joinedAt[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_EVERY)
			for player, since in joinedAt do
				if os.clock() - since >= PLAYED_SECONDS then
					TutorialService.finish(player)
				end
			end
		end
	end)
end

return TutorialService
