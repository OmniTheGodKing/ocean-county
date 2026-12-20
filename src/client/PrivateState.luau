--!strict
-- What the server told this player about themselves through PrivateStatus (never replicated to others):
-- their own wanted timer and their duty / training progress. Shared by the HUD and ResetGuard.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local privateStatus = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PrivateStatus") :: RemoteEvent

export type Wanted = { untilTime: number, level: number, reason: string }
export type Progress = {
	dutyHours: number?,
	nextRankHours: number?,
	nextRankAppointed: boolean,
	needsAcademy: boolean,
	needsFieldTraining: boolean,
	fieldTrainingInfo: string?,
}

local PrivateState = {}

local myWanted: Wanted? = nil
local myProgress: Progress? = nil
local listeners: { () -> () } = {}

privateStatus.OnClientEvent:Connect(function(status: unknown)
	myWanted = nil
	myProgress = nil
	if typeof(status) == "table" then
		local sections = status :: { [string]: unknown }
		local pr = sections.progress
		if typeof(pr) == "table" then
			local p = pr :: { [string]: unknown }
			myProgress = {
				dutyHours = if typeof(p.dutyHours) == "number" then p.dutyHours else nil,
				nextRankHours = if typeof(p.nextRankHours) == "number" then p.nextRankHours else nil,
				nextRankAppointed = p.nextRankAppointed == true,
				needsAcademy = p.needsAcademy == true,
				needsFieldTraining = p.needsFieldTraining == true,
				fieldTrainingInfo = if typeof(p.fieldTrainingInfo) == "string" then p.fieldTrainingInfo else nil,
			}
		end
		local w = sections.wanted
		if typeof(w) == "table" then
			local info = w :: { [string]: unknown }
			if typeof(info.untilTime) == "number" and typeof(info.level) == "number" then
				myWanted = {
					untilTime = info.untilTime,
					level = info.level,
					reason = if typeof(info.reason) == "string" then info.reason else "",
				}
			end
		end
	end
	for _, callback in listeners do
		task.spawn(callback)
	end
end)

function PrivateState.wanted(): Wanted?
	return myWanted
end

-- True while my own wanted timer is still running (the timer expiring counts as not wanted)
function PrivateState.isWanted(): boolean
	local w = myWanted
	return w ~= nil and w.untilTime > workspace:GetServerTimeNow()
end

function PrivateState.progress(): Progress?
	return myProgress
end

function PrivateState.needsAcademy(): boolean
	return myProgress ~= nil and myProgress.needsAcademy
end

-- Calls back after every PrivateStatus update
function PrivateState.onChanged(callback: () -> ())
	table.insert(listeners, callback)
end

return PrivateState
