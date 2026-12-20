# UI spec: gameplay HUD and interaction system

Status: lead's prototype spec, 2026-12-20. Final look waits for Kendrick's review of Studio screenshots (blueprint section 16, open item 9). "Before" pictures: `docs/previews/ui/before_*`.

## What was wrong (seen in Studio, 2026-12-20)
- 14 buttons always on screen for an officer on foot, 15 while driving, all the same weight.
- The bar is a shared frame that 16 scripts push TextButtons into, so nothing decides what matters now.
- Phone: the checklist covers the player, MIC OFF sits on top of the status card, the Menu button is under the checklist.
- Driving: two lines of grey key hints and a big dial stacked under the status card.
- Fleet menu: "Take it out" is below the fold, after livery and light options.

## Rules
1. The world is the main thing. On foot with nothing nearby, the screen shows the map, one status plate and the menu key. Nothing else.
2. An action appears when it can be used now (role, vehicle, tool, target nearby). Everything else lives in the Menu.
3. Manual emergency controls always work from their keys and always have a touch button in an emergency vehicle. Never hidden because of grounds.
4. The server still decides. The UI shows only what the server already told this player. No hint when a hidden lookup fails.
5. Never rely on color alone: text or a shape goes with it.
6. Nothing under 14 px text on phones, 44 px touch targets, inside the safe area, clear of the thumbstick and jump button.

## Layers
| Layer | What | Where (desktop) | Where (phone) |
| --- | --- | --- | --- |
| Persistent | Round map, status plate (agency or job, callsign, unit status, cash, wanted for yourself) | bottom left, plate to the right of the map | top left, small |
| Persistent | Menu key chip (`M`) | bottom right corner | 48 px button, top right |
| Context | Up to 4 actions, key chip plus label, most useful first | bottom right, stacked upward above the menu chip | right edge above jump, up to 3 |
| Driving | Speed, fuel, health, gear, signals, plus emergency row (Lights, Siren, Tone, Scene) as real buttons that show their state | bottom right, replaces the context stack's spot; context actions stack above it | bottom center cluster |
| Objective | One card: current call or job stop or the next onboarding step, with distance | top center | top center, one line |
| Transient | Toasts, 911 alerts | under the objective card | same |
| On demand | Menu (hub), MDT, phone, jobs, dealer, store, locker, radio | center panel, one at a time | full width |

## Menu (hub)
Opened with M or the chip. One panel with sections: **Role** (actions for your team or job), **You** (Phone, Vehicles, Home, Jobs), **Help** (Help, Report, Academy, checklist). Each row shows its label, key and, if it can't be used now, why. Choosing a row runs it and closes the menu. Jobs opens straight away when the player has no team yet, as now.

## Action contract (frozen for this wave, changes go through the lead)
`src/client/Actions.luau`, a client module. Controllers register what they can do. Only the HUD draws it.

```lua
export type Action = {
	id: string,            -- "traffic_stop"
	label: string | () -> string,
	key: string?,          -- shown to keyboard players, must match Shared/Controls
	section: "role" | "you" | "help",
	order: number,         -- inside its section
	run: () -> (),
	available: () -> boolean,        -- shown in the Menu at all (role, team, job)
	context: (() -> number?)?,       -- nil = not now; a number = show on the HUD, higher first
	active: (() -> boolean)?,        -- "on" state (body cam, mic)
	danger: boolean?,                -- 911 and Panic only
	blocked: (() -> string?)?,       -- reason text when it can't be used, never hidden state
	holdBegin: (() -> ())?,          -- hold actions: runs on press (added 2026-12-20)
	holdEnd: (() -> ())?,            -- hold actions: runs on release; run stays the tap fallback
}
Actions.register(action: Action) -> () -> ()  -- returns unregister
Actions.list() -> { Action }
Actions.changed: RBXScriptSignal-like (Connect)
Actions.refresh()  -- ask for a redraw after a state change
```
- Key handlers stay in their controllers. `run` calls the same function the key calls.
- `available`, `context`, `active` and `blocked` are polled 4 times a second by the HUD, so they must be cheap and must not yield.
- `PlayerGui.Dispatch.ActionBar` and `UI.dockInBar` go away once every caller has moved.

## Panels
`UI.openPanel(frame)` and `UI.closePanel(frame)`: one big panel at a time, B on gamepad and the X button close it, keys don't fire while a text box has focus. Escape belongs to Roblox, so it isn't used. The main action of a panel stays pinned at the bottom, outside the scrolling part.

## Look
Ocean County's own: deep navy-slate surfaces, thin county blue (0, 98, 155) edge on the active thing, one warm sand accent for money and objectives, red only for danger, wanted and Panic. Montserrat (what the game already renders). Type sizes: 12 caption (desktop only), 14 body, 16 action, 20 title, 28 speed. Spacing 4, 8, 12, 16. Corner radius 6 for controls, 10 for panels. Motion: 0.12 s fade or slide only when something appears or changes state.

## Input
`UserInputService.PreferredInput` decides key chips (keyboard), button glyphs (gamepad) or touch buttons, and it updates live. Moving every key to the Input Action System is a later task: it touches 20 controllers and isn't needed for this wave.

## Done means
Screenshots at 1920x1080, 1366x768 and a phone in landscape for: on foot police, on foot civilian, driving a patrol car, menu open, at a fleet desk. Every action that was on the bar is reachable and does the same thing. No new script errors. Text typed in a box triggers nothing.
