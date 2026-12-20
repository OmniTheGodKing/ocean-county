--!strict
-- Server-side "does this officer have real grounds against this person?" (Addendum v1 s6-7).
-- Used at the ENFORCEMENT step only: the identity grant from cuffing, compulsory ID, booking.
-- Attempting things (cuffing, asking for ID) is never gated by this; ordinary RP stays free.
--
-- The answer and the reason never go to a client. Reasons are a small fixed set so callers can
-- decide what the officer may be told: "wanted" is hidden suspect state, so it is the only reason
-- that must not be echoed back to the officer in any wording that differs from an ungrounded case.
--
-- Requires no gameplay service that requires us. CrimeService's wanted lookup is handed in by Main
-- (CrimeService requires CuffService, which requires this).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authorization = require(script.Parent.Authorization)
local IncidentService = require(script.Parent.IncidentService)
local TrafficService = require(script.Parent.TrafficService)
local Util = require(ReplicatedStorage.Shared.Util)

export type Reason = "stop" | "observed" | "incident" | "suspended" | "wanted"

-- Categories whose subject IS the suspect (a 911 or panic call's subject is the caller or officer).
-- A pursuit counts only if the officer already had grounds when it opened (incident.grounded).
local SUSPECT_SUBJECT_CATEGORIES: { [string]: boolean } = { pursuit = true, robbery = true }

local Grounds = {}

local wantedCheck: (Player) -> boolean = function(_player)
	return false
end

-- Main.server wires CrimeService.isWanted in here
function Grounds.setWantedCheck(fn: (Player) -> boolean)
	wantedCheck = fn
end

-- Reasons the officer can legitimately know about. "wanted" is excluded: it is hidden state, so the
-- officer's feedback must look the same as for an ungrounded encounter.
function Grounds.isDisclosable(reason: string?): boolean
	return reason ~= nil and reason ~= "wanted"
end

-- True if the officer has real grounds to detain / compulsorily identify / book the target right now,
-- and why (nil when ungrounded). Disclosable reasons are checked first, so "wanted" is only returned
-- when nothing the officer could know about applies.
function Grounds.forDetention(officer: Player, target: Player): (boolean, Reason?)
	if officer == target or not Util.isLaw(officer) or Util.isLaw(target) then
		return false, nil
	end
	-- An active grounded traffic stop (TrafficStopService grants this source and revokes it on finish)
	if Authorization.hasSource(officer, target, "identity", "traffic_stop") then
		return true, "stop"
	end
	-- An observed violation (120s), not yet turned into a stop
	if Authorization.has(officer, target, "traffic_stop") then
		return true, "observed"
	end
	-- Incident-linked: the officer is assigned to the incident
	local incident = IncidentService.assignedTo(officer)
	if incident and incident.audience == "police" then
		-- Being near a scene is not grounds (addendum 7: bystanders are not suspects)
		if incident.subject == target and SUSPECT_SUBJECT_CATEGORIES[incident.category] and (incident.category ~= "pursuit" or incident.grounded) then
			return true, "incident"
		end
	end
	-- Evidence-linked: the officer collected evidence that points at this person, was shown the match on
	-- the MDT, and holds an identity grant. A link alone is never grounds (no auto-detention).
	if Authorization.has(officer, target, "identity") then
		for _, open in IncidentService.active() do
			if open.audience == "police" and IncidentService.suspectLinkKnown(open, officer, target) then
				return true, "incident"
			end
		end
	end
	if TrafficService.droveSuspendedRecently(target) then
		return true, "suspended"
	end
	-- A warrant counts only once the officer legitimately knows who this is (ID provided, grounded
	-- stop, booking...). Otherwise cuffing a stranger and seeing whether the MDT unlocks would be a
	-- wanted-status oracle.
	if Authorization.has(officer, target, "identity") and wantedCheck(target) then
		return true, "wanted"
	end
	return false, nil
end

return Grounds
