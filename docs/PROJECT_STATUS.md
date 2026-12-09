# Project status

Updated: 2026-12-08

## State
- All systems from before the blueprint still in place (teams, cuffs, jail, tickets, jobs, robbery, guns/downed/revive, dispatch, fire, vehicles, admin, placeholder map).
- Foundation security pass done: rate limits on every remote, reward-farming fixes, AFK paychecks, 20s spawn cooldown.
- Save data v2 done: jail time and wanted status save in the profile and survive rejoining.
- Incident system: every 911 call, robbery alarm, fire, person down and panic is an incident with a ref (OC-0001), priority 1-3, status and units. Fires close their incident when put out, revives close the person-down call, booking a robber closes their robbery. `onResolved` and `claimReward` are ready for XP.
- Radio: 7 channels, typed messages (filtered) and presets that set unit status. P1 incidents go out countywide. R key or action-bar button.
- Progression: XP per agency from resolved incidents (on scene only, once each) and bookings. Ranks for all six agencies; first three rungs automatic (second needs the academy), the rest by staff appointment (`:rank`). HUD shows rank and XP.
- Academy: 8-question quiz per agency, 80% to pass, unlocks rank 2 and 250 XP.
- Admin: bans through `Players:BanAsync`, admin command log (`AdminLog_v1`, `:log`).
- Weather and day/night: 60-min cycle, weather rolls every 15 min, rain/haze scale with graphics quality.
- EMS: NPC medical calls every 5 min while EMS is on, full assess/treat/transport loop; 90s downed window.
- Crime: 4 robbery tiers, wanted levels 1-4, rep titles. Save schema v4.
- Traffic stops: K stops the nearest civilian driver. P3 incident, resolve as warning, citation, assist or close. Record saves to the driver (save schema v4). Fleeing drivers get wanted level 1.
- Dart-tag pursuit: officers in patrol cars tag the car ahead (Y). 90s tag, 180s cooldown, one per officer.
- Body cam: U key or action bar. Lights and siren start it. REC indicator, session event log with call refs, admin `:bodycam`.
- Shared `Util` module replaces 20 copies across 14 services. No behavior change.
- Everything since the baseline is **statically checked only** (Rojo build, Selene, luau-lsp). Nothing has been run in Studio yet.

## Blockers (need Kendrick)
1. **Roblox Studio MCP** not connected. Without it Claude can't playtest, read the console or take screenshots. Steps in `TOOLCHAIN.md` under "Setup checklist".

## Next task
Tow job (in progress). Then fire categories and rescue, then housing, then the mobile UI pass. Map work (vehicle abstraction, roads, terrain) waits on Studio screenshots.

## Tests run this session
| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 39 known issues, all type-annotation noise, none new |
| Studio runtime | not run (blocked) |
