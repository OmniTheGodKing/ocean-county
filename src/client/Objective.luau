--!strict
-- The call this player is attached to, published by DispatchController and read by the HUD's objective card.
-- Only the player's own call: nothing about suspects.

export type Call = { ref: string, kind: string, text: string, position: Vector3 }

local Objective = {}

local current: Call? = nil

function Objective.setCall(call: Call?)
	current = call
end

function Objective.getCall(): Call?
	return current
end

return Objective
