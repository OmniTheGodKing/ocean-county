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
- Cars: Economy Sedan ($3.5k), Family Sedan LX ($5k), Luxury Sedan ($35k). Mod Shop by Greenville Auto Repair: paint ($250), wheels ($500), custom plate ($750), filtered and unique. Mods save per car (save schema v6). Motorcycle, interiors and accessories deferred.
- Basic housing: apartment ($500/week), small house ($12k), suburban ($25k), luxury ($60k). You own a house type and each server gives a free plot. Realty office, door lock with guest list (police always enter), spawn at home, private parking pad (save schema v5).
- Fire categories and rescue: brush, vehicle, structure, dumpster. One at a time every 8 min while OCFD is on. Fires spread if ignored. Big structure fires need the engine within 60 studs. Trapped victim rescue +$150. Admin `:fire [category]`.
- Tow job: Tow Operator job and Tow Truck. Wreck calls every 4 min, abandoned civilian cars become calls. Hook with F, drop at the impound lot for $250. Agency cars never towed.
- Moderation: Report button (player, category, note). Reports go to admins with a damage snapshot, plus damage and money logs and flags for unprovoked downs and money spikes. Never auto-punishes. Admin `:reports`, `:dmg`, `:flags`, `:money`.
- Economy pass: every agency paid $400, arrest bonus $100 (+$50 if wanted), $100 for clearing a call someone else made (anti-farming limits), traffic stops and pursuits give XP only, every money change logged with a reason.
- Money sinks: personal cars use fuel ($50 refill at gas pumps), hard crashes damage the car (limp mode, wrecked), repairs $100/$300 at the Repair Bay, stuck car recovery $150 (free for agency cars). Agency and job vehicles skip fuel.
- Everything since the baseline is **statically checked only** (Rojo build, Selene, luau-lsp). Nothing has been run in Studio yet.

## Blockers (need Kendrick)
1. **Roblox Studio MCP** not connected. Without it Claude can't playtest, read the console or take screenshots. Steps in `TOOLCHAIN.md` under "Setup checklist".

## Next task
Runtime testing in Studio: R1-R33, starting with joining, saving (schema v6 migration from older saves), dispatch and jail, since 30 commits are statically checked only. Fix what breaks before any new features. Then the vehicle abstraction (deliberately held: refactoring the most-coupled service blind would stack risk), the map blockout and art direction. All of it waits on Kendrick connecting the Roblox Studio MCP.

## Tests run this session
| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 39 known issues, all type-annotation noise, none new |
| Studio runtime | not run (blocked) |
