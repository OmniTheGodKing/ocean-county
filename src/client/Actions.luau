--!strict
-- The action registry. Controllers register what the player can do; only the HUD draws it (HUD.client + HudHub).
-- Contract: docs/UI_SPEC.md "Action contract". Key handlers stay in the controllers and `run` calls the same
-- function the key calls. The polling callbacks (available, context, active, blocked, a label function) are
-- called about 4 times a second, so they must be cheap and must not yield. They are wrapped here: an action
-- that errors is warned about once and treated as unavailable, it never takes the HUD down with it.

export type Action = {
	id: string, -- "traffic_stop"
	label: string | () -> string,
	key: string?, -- shown to keyboard players, must match Shared/Controls
	section: "role" | "you" | "help",
	order: number, -- inside its section
	run: () -> (),
	available: () -> boolean, -- shown in the Menu at all (role, team, job)
	context: (() -> number?)?, -- nil = not now; a number = show on the HUD, higher first
	active: (() -> boolean)?, -- "on" state (body cam, mic)
	danger: boolean?, -- 911 and Panic only
	blocked: (() -> string?)?, -- reason text when it can't be used, never hidden state
	-- Optional, for actions the key HOLDS (cuffing). The HUD button calls holdBegin on press and holdEnd on
	-- release instead of `run` on tap, so touch players get the same hold. `run` stays the tap/Menu fallback.
	holdBegin: (() -> ())?,
	holdEnd: (() -> ())?,
	-- Added 2026-12-21 (visual pass v2), optional: a name from Icons ("mic", "cam", "lights", ...) drawn on the HUD row.
	-- Without it the HUD shows a letter tile. Nothing else reads it.
	icon: string?,
}

local SECTION_ORDER = { role = 1, you = 2, help = 3 }

local Actions = {}

local registry: { Action } = {}
local warned: { [string]: boolean } = {}
local changedEvent = Instance.new("BindableEvent")
local sorted: { Action }? = nil

-- Connect(callback) fires after a register / unregister / Actions.refresh()
Actions.changed = changedEvent.Event

local function warnOnce(id: string, what: string, err: unknown)
	if warned[id .. what] then
		return
	end
	warned[id .. what] = true
	warn(`[Actions] {id}.{what} errored, treated as unavailable: {tostring(err)}`)
end

function Actions.refresh()
	changedEvent:Fire()
end

function Actions.register(action: Action): () -> ()
	for i, existing in registry do
		if existing.id == action.id then
			table.remove(registry, i)
			break
		end
	end
	table.insert(registry, action)
	sorted = nil
	changedEvent:Fire()
	return function()
		local at = table.find(registry, action)
		if at then
			table.remove(registry, at)
			sorted = nil
			changedEvent:Fire()
		end
	end
end

-- Section, then order, then id. The list is cached until something registers or unregisters.
function Actions.list(): { Action }
	local cached = sorted
	if cached then
		return cached
	end
	local copy = table.clone(registry)
	table.sort(copy, function(a, b)
		local sa, sb = SECTION_ORDER[a.section], SECTION_ORDER[b.section]
		if sa ~= sb then
			return sa < sb
		end
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)
	sorted = copy
	return copy
end

-- Safe polling helpers (the HUD only calls these, never the raw callbacks) ---------------------------

function Actions.isAvailable(action: Action): boolean
	local ok, result = pcall(action.available)
	if not ok then
		warnOnce(action.id, "available", result)
		return false
	end
	return result == true
end

-- A number when the action belongs on the HUD right now (higher first), else nil
function Actions.contextScore(action: Action): number?
	local callback = action.context
	if not callback then
		return nil
	end
	local ok, result = pcall(callback)
	if not ok then
		warnOnce(action.id, "context", result)
		return nil
	end
	return if typeof(result) == "number" then result else nil
end

function Actions.isActive(action: Action): boolean
	local callback = action.active
	if not callback then
		return false
	end
	local ok, result = pcall(callback)
	if not ok then
		warnOnce(action.id, "active", result)
		return false
	end
	return result == true
end

function Actions.blockedReason(action: Action): string?
	local callback = action.blocked
	if not callback then
		return nil
	end
	local ok, result = pcall(callback)
	if not ok then
		warnOnce(action.id, "blocked", result)
		return nil
	end
	return if typeof(result) == "string" and result ~= "" then result else nil
end

function Actions.labelOf(action: Action): string
	local label = action.label
	if typeof(label) == "string" then
		return label
	end
	local ok, result = pcall(label :: () -> string)
	if not ok then
		warnOnce(action.id, "label", result)
		return action.id
	end
	return if typeof(result) == "string" then result else action.id
end

-- Runs an action's tap behavior. An error is reported once, not thrown into the HUD.
function Actions.run(action: Action)
	local result = table.pack(pcall(action.run))
	if not result[1] then
		warn(`[Actions] {action.id}.run errored: {tostring(result[2])}`)
	end
end

function Actions.hold(action: Action, down: boolean)
	local callback = if down then action.holdBegin else action.holdEnd
	if callback then
		local result = table.pack(pcall(callback))
		if not result[1] then
			warn(`[Actions] {action.id} hold errored: {tostring(result[2])}`)
		end
	end
end

return Actions
