# Project status

Updated: 2026-12-08

## State
- All systems from before the blueprint still in place (teams, cuffs, jail, tickets, jobs, robbery, guns/downed/revive, dispatch, fire, vehicles, admin, placeholder map).
- Foundation security pass done: rate limits on every remote, reward-farming fixes, AFK paychecks, 20s spawn cooldown.
- Save data v2 done: jail time and wanted status save in the profile and survive rejoining.
- Incident system: every 911 call, robbery alarm, fire, person down and panic is an incident with a ref (OC-0001), priority 1-3, status and units. Fires close their incident when put out, revives close the person-down call, booking a robber closes their robbery. `onResolved` and `claimReward` are ready for XP.
- Everything since the baseline is **statically checked only** (Rojo build, Selene, luau-lsp). Nothing has been run in Studio yet.

## Blockers (need Kendrick)
1. **Roblox Studio MCP** not connected. Without it Claude can't playtest, read the console or take screenshots. Steps in `TOOLCHAIN.md` under "Setup checklist".

## Next task
Radio channels (GPD, OCSO, CSHP, SBI, Fire, EMS, countywide) with filtered text and preset status messages for mobile. Then `ProgressionService` (XP from `IncidentService.onResolved`, ranks per agency).

## Tests run this session
| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 39 known issues, all type-annotation noise, none new |
| Studio runtime | not run (blocked) |
