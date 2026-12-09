--!strict
-- "Request ID" (Addendum v1 s7). Any officer may ASK anyone nearby; the server alone decides whether
-- the request is compulsory (real grounds, see Grounds) or voluntary.
--
--   Officer client -> server:  IDRequest:FireServer("request", targetPlayer)
--   Server -> civilian:        IDRequest:FireClient(p, "prompt", { id, officer, required }) / ("close", id)
--   Civilian client -> server: IDRequest:FireServer("respond", id, provide: boolean)
--
-- Voluntary: Provide or Decline; declining has no consequence at all.
-- Compulsory: Provide or Refuse; a refusal makes "Failure to identify" bookable for 10 minutes, but ONLY
-- when the officer's grounds were ones the officer could legitimately know (stop, observed violation,
-- incident link, suspended car). If the only ground is a hidden warrant, a refusal records nothing and the
-- officer is told the same thing as for a voluntary decline, so neither the wording nor a later booking
-- attempt can reveal hidden wanted status.
-- Providing ID gives the officer an "identity" grant (10 min) so MDT lookups work.
--
-- Officer feedback (never reveals hidden state):
--   request sent:  "ID request sent (required)" only when the officer's grounds are disclosable;
--                  otherwise "ID request sent" (identical for ungrounded and warrant-only).
--   outcome:       "ID provided" / "refused ID (required)" (disclosable grounds only) / "declined to provide ID" /
--                  "did not respond".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authorization = require(script.Parent.Authorization)
local Grounds = require(script.Parent.Grounds)
local ModerationService = require(script.Parent.ModerationService)
local RateLimit = require(script.Parent.RateLimit)
local Util = require(ReplicatedStorage.Shared.Util)

local REQUEST_RANGE = 12 -- client targets within 10; a little slack for lag
local REQUEST_COOLDOWN = 3 -- seconds per officer
local PROMPT_SECONDS = 30
local ID_GRANT_SECONDS = 600
local REFUSAL_WINDOW = 600

local remotes = ReplicatedStorage.Remotes
local idRequest = remotes.IDRequest :: RemoteEvent
local notify = remotes.Notify :: RemoteEvent

local IdentificationService = {}

type Pending = {
	id: number,
	officer: Player,
	civilian: Player,
	compulsory: boolean, -- server-side truth (any grounds, including a hidden warrant)
	disclosable: boolean, -- the officer legitimately knows why, so refusal can carry a charge
	reason: string, -- staff log only
}

local pendingByCivilian: { [Player]: Pending } = {}
local pendingByOfficer: { [Player]: Pending } = {}
local refusedAt: { [Player]: number } = {}
local nextId = 1

local now = Util.now

-- True if this person refused a compulsory (disclosable-grounds) ID request in the last 10 minutes.
-- JailService uses it to validate the "Failure to identify" charge.
function IdentificationService.refusedRecently(player: Player): boolean
	local at = refusedAt[player]
	return at ~= nil and now() - at <= REFUSAL_WINDOW
end

local function clear(pending: Pending)
	if pendingByCivilian[pending.civilian] == pending then
		pendingByCivilian[pending.civilian] = nil
	end
	if pendingByOfficer[pending.officer] == pending then
		pendingByOfficer[pending.officer] = nil
	end
	if pending.civilian.Parent == Players then
		idRequest:FireClient(pending.civilian, "close", pending.id)
	end
end

-- outcome: "provided" | "refused" | "timeout". `refused` covers both Refuse and Decline buttons.
local function finish(pending: Pending, outcome: string)
	if pendingByCivilian[pending.civilian] ~= pending then
		return -- already finished
	end
	clear(pending)
	local officer, civilian = pending.officer, pending.civilian
	local kind = if pending.compulsory then `compulsory:{pending.reason}` else "voluntary"
	ModerationService.logInteraction(officer, `ID request ({kind}) outcome: {outcome}`, civilian)

	if outcome == "provided" then
		Authorization.grant(officer, civilian, "identity", "id_provided", now() + ID_GRANT_SECONDS)
		if officer.Parent == Players then
			notify:FireClient(officer, `{civilian.DisplayName} provided ID.`)
		end
		return
	end

	if pending.compulsory and pending.disclosable then
		refusedAt[civilian] = now() -- "Failure to identify" becomes bookable (JailService validates it)
	end
	if officer.Parent == Players then
		if outcome == "timeout" then
			notify:FireClient(officer, `{civilian.DisplayName} did not respond to the ID request.`)
		elseif pending.compulsory and pending.disclosable then
			notify:FireClient(officer, `{civilian.DisplayName} refused ID (required).`)
		else
			notify:FireClient(officer, `{civilian.DisplayName} declined to provide ID.`)
		end
	end
end

local function onRequest(officer: Player, target: unknown)
	if not Util.isLaw(officer) then
		return
	end
	if typeof(target) ~= "Instance" or not target:IsA("Player") then
		return
	end
	local civilian = target :: Player
	if civilian == officer or Util.isLaw(civilian) or civilian.Parent ~= Players then
		return
	end
	local ready = RateLimit.cooldown(officer, "IDRequest", REQUEST_COOLDOWN)
	if not ready then
		return
	end
	local officerRoot, civilianRoot = Util.rootOf(officer), Util.rootOf(civilian)
	if not officerRoot or not civilianRoot then
		return
	end
	if (officerRoot.Position - civilianRoot.Position).Magnitude > REQUEST_RANGE then
		notify:FireClient(officer, "Get closer.")
		return
	end
	if pendingByCivilian[civilian] then
		notify:FireClient(officer, "They already have an ID request open.")
		return
	end
	local old = pendingByOfficer[officer]
	if old then
		clear(old) -- replaced by a new request: no outcome, nothing recorded
	end

	local grounded, reason = Grounds.forDetention(officer, civilian)
	local disclosable = grounded and Grounds.isDisclosable(reason)
	local pending: Pending = {
		id = nextId,
		officer = officer,
		civilian = civilian,
		compulsory = grounded,
		disclosable = disclosable,
		reason = reason or "none",
	}
	nextId += 1
	pendingByCivilian[civilian] = pending
	pendingByOfficer[officer] = pending

	ModerationService.logInteraction(
		officer,
		`ID request ({if grounded then "compulsory:" .. (reason or "") else "voluntary"})`,
		civilian
	)
	idRequest:FireClient(civilian, "prompt", { id = pending.id, officer = officer.DisplayName, required = grounded })
	notify:FireClient(officer, if disclosable then "ID request sent (required)." else "ID request sent.")

	task.delay(PROMPT_SECONDS, function()
		finish(pending, "timeout")
	end)
end

local function onRespond(civilian: Player, id: unknown, provide: unknown)
	if typeof(id) ~= "number" or typeof(provide) ~= "boolean" then
		return
	end
	local pending = pendingByCivilian[civilian]
	if not pending or pending.id ~= id then
		return
	end
	finish(pending, if provide then "provided" else "refused")
end

function IdentificationService.start()
	idRequest.OnServerEvent:Connect(function(player: Player, action: unknown, a: unknown, b: unknown)
		if not RateLimit.allow(player, "IDRequest", 4) then
			return
		end
		if action == "request" then
			onRequest(player, a)
		elseif action == "respond" then
			onRespond(player, a, b)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		local asCivilian = pendingByCivilian[player]
		if asCivilian then
			finish(asCivilian, "timeout")
		end
		local asOfficer = pendingByOfficer[player]
		if asOfficer then
			clear(asOfficer)
		end
		refusedAt[player] = nil
	end)
end

return IdentificationService
