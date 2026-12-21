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

## Visual pass v2 (Kendrick, 2026-12-21): HUD only, nothing else gets the style until he approves screenshots
Verdict on v1: works, but reads as a developer interface. Too many separate rectangles, everything equally loud, speed is a bare number, minimap is blank, Tag/Stop sit on screen permanently, status plate is big for what it says, fleet menu is generic and shows a Purchase tab for free cars, phone dash covers the middle.

Target: one compact, integrated HUD that looks like a shipped game.
1. **One bottom-left cluster.** Minimap and status are one unit: round map with a thin ring, a slim strip tucked under or beside it (callsign and status dot, cash). Mic, REC and wanted are small icon badges on the ring or strip, not separate boxes. Nothing else lives in that corner.
2. **Minimap that navigates.** Draw streets from `MapData.streets` at their real widths, building footprints from `MapData.buildings` (tinted by kind), the river, street name labels along the nearest roads, icons for police, fire, hospital, dealer, jobs. North-up or rotating (pick rotating when driving, north-up on foot), player arrow, waypoint/objective pin with edge arrow when off-map, current street name under the map. Must stay cheap: build the map once into a canvas and move it, don't redraw every frame.
3. **Real vehicle dashboard, bottom-right.** Round speedometer (arc of ticks, needle or filled arc, big speed number, mph), gear letter, fuel gauge, condition (health) gauge, signal arrows, headlight and handbrake tells. Emergency vehicles add a slim icon row under it: lights (Off/Rear/All), siren, tone, scene, each an icon with its state lit, key chip on desktop. Exit is not a big bar: small icon, or rely on the F hold hint.
4. **Context only.** Tag and Stop appear only when a car is ahead of a patrol car within range (cheap cone check, not your own car, throttle 4 Hz). Request ID, Ticket, Cuff and the rest only when a valid target is near. Civilians get the same treatment for their actions. One context stack, max 3, near the bottom-center-right, small rows with icon plus label plus key chip.
5. **Icons, smaller controls.** Use icons where they read better than words (lights, siren, mic, cam, menu). No new image uploads without Kendrick's yes: draw icons from UI frames, strokes and gradients, or use glyphs, and list any icon you'd rather upload.
6. **Phone has its own layout,** not desktop shrunk. Map smaller top-left, dash a compact gauge above the jump button area, emergency icons as a short vertical strip on the right edge, nothing over the center third of the screen. Touch targets 44 px.
7. **Hierarchy.** One type scale (title, body, caption, numeric), one spacing scale, one corner radius family. Vital info (speed, wanted, objective) brightest; secondary text muted; containers subtle (translucent dark, thin border), not solid slabs. Accent county blue, sand for highlights, red only for danger.
8. **Fleet desk.** Agency fleet shows only what makes sense: no Purchase or Browse tab when every car is free; one list, a larger preview, livery picker, Take it out. Tabs only appear when there's something to buy.
Done when: Studio screenshots at 1920x1080, 1366x768 and phone landscape (on foot police, on foot civilian, driving patrol car with lights on, Menu open, fleet desk) are reviewed by Kendrick.
