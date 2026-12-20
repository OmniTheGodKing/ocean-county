--!strict
-- Onboarding publishes its checklist here; the HUD shows the next step on the objective card and the whole list
-- in the hub's Help section. Onboarding registers `dismiss` so the hub can tuck the checklist away.

export type Row = { text: string, done: boolean }
export type Snapshot = { title: string, rows: { Row } }

local OnboardingState = {}

local snapshot: Snapshot? = nil
local dismissCallback: (() -> ())? = nil

function OnboardingState.set(value: Snapshot?)
	snapshot = value
end

function OnboardingState.get(): Snapshot?
	return snapshot
end

-- The first unfinished step as one line, nil when there is nothing left (or no checklist)
function OnboardingState.nextLine(): string?
	local s = snapshot
	if not s then
		return nil
	end
	for _, row in s.rows do
		if not row.done then
			return row.text
		end
	end
	return nil
end

function OnboardingState.setDismiss(callback: () -> ())
	dismissCallback = callback
end

function OnboardingState.dismiss()
	local callback = dismissCallback
	if callback then
		callback()
	end
end

return OnboardingState
