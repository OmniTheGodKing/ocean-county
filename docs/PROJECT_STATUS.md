# Project status

Updated: 2026-12-08

## State
- All systems from before the blueprint still in place (teams, cuffs, jail, tickets, jobs, robbery, guns/downed/revive, dispatch, fire, vehicles, admin, placeholder map).
- Foundation security pass done: rate limits on every remote, reward-farming fixes, AFK paychecks, 20s spawn cooldown.
- Save data v2 done: jail time and wanted status save in the profile and survive rejoining.
- Everything since the baseline is **statically checked only** (Rojo build, Selene, luau-lsp). Nothing has been run in Studio yet.

## Blockers (need Kendrick)
1. **Roblox Studio MCP** not connected. Without it Claude can't playtest, read the console or take screenshots. Steps in `TOOLCHAIN.md` under "Setup checklist".

## Next task
`IncidentService`: one incident model (ID, category, priority 1-3, status, assigned units, timestamps, completion ID) that dispatch, robberies, fires and medical calls all use. Dispatch board keeps working on top of it.

## Tests run this session
| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 39 known issues, all type-annotation noise, none new |
| Studio runtime | not run (blocked) |
