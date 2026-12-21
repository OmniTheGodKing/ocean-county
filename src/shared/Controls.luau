--!strict
-- Source of truth for every keybind, used by the Help panel and the onboarding card.
-- The controllers still own their own key handlers (each one has a comment pointing here).
-- Changing a key in a controller? Change it here too, or Help will lie.
--
-- who: which players the control is for. Tokens:
--   "all"          everyone
--   "law"          police agencies (GPD, OCSO, CSHP, SBI)
--   "fireems"      OCFD and OCEMS
--   "driver"       anyone in a vehicle
--   "agencydriver" police, fire or EMS in their emergency vehicle (lightbar cars)
--   "job:<id>"     civilians with that job (ids from Shared.Jobs)

export type Control = {
	key: string, -- shown to the player
	action: string,
	who: { string },
	note: string?, -- extra detail, shown under the action
}

export type Context = {
	isLaw: boolean,
	isFireEms: boolean,
	job: string?,
}

export type Tab = "basics" | "police" | "fire" | "jobs"

local list: { Control } = {
	-- Everyone
	{ key = "F1 or ?", action = "Open Help", who = { "all" } },
	{ key = "M", action = "Menu", who = { "all" }, note = "Everything you can do right now: Panic, 911, phone, vehicles, jobs (switch team or job), help. Opens the job picker by itself until you have a team." },
	{ key = "O", action = "Phone", who = { "all" }, note = "Bank, mail, your cars, jobs, 911 and your status." },
	{ key = ";", action = "Call 911", who = { "all" } },
	{ key = "'", action = "Surrender (hands up)", who = { "all" }, note = "Press again to put them down." },
	{ key = "N", action = "Radio mic on / off", who = { "law", "fireems", "job:PublicWorks" }, note = "On: your voice goes to your radio channel. Off: only people near you hear it." },
	{ key = "V", action = "Vehicles (your own cars wait at Greenville Motors)", who = { "all" } },
	{ key = "X", action = "Horn (hold)", who = { "driver" } },
	{ key = ", and .", action = "Left and right turn signal", who = { "driver" }, note = "Press again to turn it off. It also turns itself off after a turn." },
	{ key = "Z", action = "Hazard lights", who = { "driver" } },
	{ key = "[", action = "Headlights: Auto, Low, High, Off", who = { "driver" }, note = "Auto uses low beams at night and in heavy rain." },
	{ key = "Space", action = "Handbrake (hold)", who = { "driver" }, note = "Locks the rear wheels so the car slides at speed. In a car, Space no longer jumps you out." },
	{ key = "F (hold)", action = "Get out of the driver seat", who = { "driver" }, note = "Hold half a second, or tap the Exit button. A nearby F prompt wins." },

	-- Police
	{ key = "B", action = "Arrest", who = { "law" }, note = "Pick the charges and your cuffed suspect goes to jail." },
	{ key = "E (hold)", action = "Cuff the person in front of you", who = { "law" }, note = "Cuffs must be out. Faster if they're tased or have their hands up. Tap E on a cuffed person to let go or take hold." },
	{ key = "G", action = "Put a cuffed person in the patrol car", who = { "law" }, note = "Cuffs must be out." },
	{ key = "I", action = "Ask someone for ID", who = { "law" }, note = "They can say no unless you have a real reason." },
	{ key = "J", action = "MDT (records, dispatch, map, BOLOs, units)", who = { "law" } },
	{ key = "K", action = "Start a traffic stop", who = { "law" }, note = "The key always works. The on-screen Stop shortcut appears when a car is ahead of your patrol car." },
	{ key = "P", action = "Panic button", who = { "law" } },
	{ key = "Click", action = "Taser and baton", who = { "law" }, note = "Taser: 18 studs, 2 shots, then 12 seconds to reload. Baton: up close, a short stun." },
	{ key = "R", action = "Reload, or turn the item you're placing", who = { "all" }, note = "With a gun or placeable in hand." },
	{ key = "E", action = "Get a vehicle", who = { "law", "fireems" }, note = "Talk to the fleet officer at your station." },
	{ key = "Q (hold)", action = "Pick weapons", who = { "law", "fireems" }, note = "At your vehicle pads." },
	{ key = "F", action = "Open the store, pick up placed gear, work a cell door", who = { "law" } },
	{ key = "T", action = "Write a ticket", who = { "law" } },
	{ key = "Y", action = "Tag a car you're chasing", who = { "law" }, note = "From the driver seat of a patrol car. The key always works. The on-screen Tag shortcut appears when a car is ahead of you." },

	-- Police and Fire/EMS
	{ key = "C", action = "Open calls", who = { "law" }, note = "Opens the MDT on its dispatch list. Attach to a call for the details and a waypoint." },
	{ key = "C", action = "Calls board", who = { "fireems", "job:Tow", "job:Mechanic", "job:PublicWorks" }, note = "Respond to a call to get a waypoint." },
	{ key = "\\", action = "Radio panel", who = { "law", "fireems", "job:PublicWorks" }, note = "Pick a channel first. Send Location, VC Radio, Deafen and Panic live here too." },
	{ key = "U", action = "Body cam on / off", who = { "law", "fireems" } },
	{ key = "L", action = "Emergency lights: Off, Rear only, All", who = { "agencydriver" } },
	{ key = "H", action = "Siren (turns all lights on)", who = { "agencydriver" } },
	{ key = "]", action = "Scene lights (white floods and spotlight)", who = { "agencydriver" } },
	{ key = "Q", action = "Change siren tone", who = { "agencydriver" } },

	-- Fire and EMS
	{ key = "F (hold)", action = "Put out a fire, assess and treat a patient", who = { "fireems" }, note = "Hold F at the prompt." },
	{ key = "E (hold)", action = "Rescue a trapped fire victim", who = { "fireems" }, note = "Hold E at the prompt." },

	-- Civilian jobs
	{ key = "F (hold)", action = "Work a spot", who = { "job:Stocker", "job:Construction", "job:Farmer", "job:Logger" }, note = "Hold F at a work spot." },
	{ key = "V", action = "Spawn your job vehicle", who = { "job:Trucker", "job:Bus", "job:Taxi", "job:Tow", "job:PublicWorks" } },
}

local TOKEN_TABS: { [string]: { Tab } } = {
	all = { "basics" },
	driver = { "basics" },
	law = { "police" },
	fireems = { "fire" },
	agencydriver = { "police", "fire" },
}

-- Which Help tabs list this control
local function tabsOf(control: Control): { Tab }
	local tabs: { Tab } = {}
	local seen: { [string]: boolean } = {}
	for _, token in control.who do
		local found: { Tab } = TOKEN_TABS[token] or (if string.sub(token, 1, 4) == "job:" then { "jobs" :: Tab } else {})
		for _, tab in found do
			if not seen[tab] then
				seen[tab] = true
				table.insert(tabs, tab)
			end
		end
	end
	return tabs
end

-- Is this control for the player right now?
local function appliesTo(control: Control, context: Context): boolean
	for _, token in control.who do
		if token == "all" or token == "driver" then
			return true
		elseif token == "law" and context.isLaw then
			return true
		elseif token == "fireems" and context.isFireEms then
			return true
		elseif token == "agencydriver" and (context.isLaw or context.isFireEms) then
			return true
		elseif string.sub(token, 1, 4) == "job:" and context.job ~= nil and string.sub(token, 5) == context.job then
			return true
		end
	end
	return false
end

local function forTab(tab: Tab): { Control }
	local out: { Control } = {}
	for _, control in list do
		if table.find(tabsOf(control), tab) then
			table.insert(out, control)
		end
	end
	return out
end

return {
	list = list,
	tabsOf = tabsOf,
	appliesTo = appliesTo,
	forTab = forTab,
}
