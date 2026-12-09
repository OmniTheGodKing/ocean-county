# Ocean County: Code Audit vs Blueprint v1

Date: 2026-12-08. Checked by reading every server file plus the shared configs (about 6,000 lines). Nothing here was tested in Roblox Studio.

Blueprint: `docs/Blueprint v1.txt`. Checklist: `docs/Checklist.md`.

## 1. What's actually built

Every system the blueprint lists under "Existing Systems" is in the code and matches its description.

| System | File(s) | Notes |
| --- | --- | --- |
| Teams, spawning | `TeamService`, `TeamConfig` | All 7 teams enabled. SBI whitelist list is empty (owner only). |
| Cuffs, escort, seat in car | `CuffService` | Has a per-officer action cooldown. Good. |
| Jail, booking | `JailService`, `Charges` | Jail time saves in its **own** DataStore (`JailTime_v1`), not ProfileStore. |
| Citations, taser, robbery, wanted | `CrimeService` | Wanted is a player attribute only. It doesn't save. |
| Economy | `Economy`, `DataService` | ProfileStore, session locked. Profile has no version number. |
| Jobs | `JobService`, `Jobs` | Route arrival is checked on the server. Good. |
| Pistols, downed, revive | `WeaponService` | The server does the raycast; the client only sends a direction. Good. |
| 911, dispatch board, panic, MDT | `DispatchService` | Calls are temporary, have no status, and priority is just on/off. |
| Fire | `FireService` | One kind of fire, every 5 min while OCFD is on. |
| Vehicles | `VehicleService`, `Vehicles` | Cars are built from parts in code. Lights, siren and flip work. No spawn cooldown. |
| Admin | `AdminService` | Bans use their own DataStore. Admin actions only go to `print`. |
| Placeholder map | `MapBuilder` | Already tags robbery, job, fire, dealer and stop locations. |

## 2. Exploits and security (fix first)

| # | Problem | Where | Fix |
| --- | --- | --- | --- |
| S1 | **Citation farming.** An officer earns $50 per ticket, every 10s per target, with no reason needed. Two friends can farm about $300/min. Officers can also drain any civilian's cash with fines. | `CrimeService.cite` | Remove officer pay (the blueprint says no citation money goes to officers). Add a cooldown per target. Later, require a traffic stop or an incident. |
| S2 | **Arrest farming.** Cuff a friend and book them for $200 to $350 every cycle. | `JailService.onBook` | Pay only once per officer and suspect pair every 20 min. Pay the full bonus only if the suspect was wanted or tied to an incident. |
| S3 | **Revive farming.** Down a friend and EMS gets $150 per revive. | `WeaponService.down` | Pay once per medic and patient pair every 15 min. |
| S4 | **Wanted dodge.** Leave and rejoin while wanted (but not cuffed) and you're clean. | `CrimeService` | Save wanted status in the profile and restore it on join. |
| S5 | **Dispatch spam and griefing.** No rate limit on `DispatchAction` or `MDTLookup`, and every action sends the whole board to every player. Anyone who can see a call can clear it. | `DispatchService` | Rate limits (MDT 2/s, actions 5/s). Only the assigned unit or a supervisor can clear. Only resend the board when it changes. |
| S6 | **Vehicle spawn spam.** No cooldown, and each spawn builds a whole car out of parts, so it can lag the server. | `VehicleService` | 20s spawn cooldown, plus a limit on `VehicleAction` overall. |
| S7 | **AFK paychecks.** Pay only needs a character to exist. | `DataService` paycheck loop | Count a player as on duty only if they moved or did something in the last 5 min. |
| S8 | **No shared rate limiter.** Each remote does its own thing, or nothing (Job, Vehicle, Dispatch, MDT). | All 14 remotes | Add one `RateLimit` module and use it in every `OnServerEvent` and `OnServerInvoke`. |
| S9 | **Three separate save stores.** Profile, jail time and bans. Jail time can drift from the profile, and it isn't session locked. | `JailService`, `AdminService` | Move jail time into the profile, with a one-time read of `JailTime_v1` to carry old sentences over. Move bans to Roblox's `Players:BanAsync`. |
| S10 | **No admin log.** | `AdminService` | Keep the last 200 admin actions in a log DataStore. |

Minor:
- Shooting someone makes the shooter wanted for a hard-coded 300s instead of `Economy.WANTED_TIME` (240s).
- Robbery needs only 1 cop online.
- Shared helpers (`teamIdOf`, `isLaw`, `rootOf`) are copied into 6 files. Move them to `shared/Util.luau`.

## 3. Gaps vs the blueprint

| Blueprint area | Status |
| --- | --- |
| Shared incident lifecycle (IDs, P1 to P3, statuses, completion records) | Missing. Dispatch calls are the closest thing. |
| Radio channels and unit status | Missing |
| XP, ranks, certifications, academy | Missing. No fields in the profile yet. |
| Traffic stop records | Missing (tickets are instant) |
| Dart-tag pursuit | Missing |
| Wanted levels 1 to 4 and robbery tiers with minimum officers | Partly there: one wanted level and a flat payout per register |
| Criminal reputation | Missing |
| Tow job | Missing |
| Housing | Missing |
| Vehicle customization, fuel, damage, more models | Missing |
| One-vehicle limit per player | Already works (`owned[player]`) |
| NPC medical calls, 90s downed window | Missing (60s now) |
| Fire categories and rescue objectives | Missing |
| Body cam | Missing |
| Weather and day/night | Missing (clock fixed at 9am) |
| K9 | Missing (post-launch in the blueprint anyway) |
| Mobile UI | Partly there: a vehicle button exists, other menus are untested on touch |
| Moderation reporting | Missing |
| Road system and real map | Missing (placeholder only) |

## 4. Architecture call

The blueprint suggests a new folder layout (`Services/`, `Controllers/`, `Config/`). **I recommend keeping the current flat layout.** It's 22 files, it already keeps config (`shared/`) apart from code, and moving everything would touch every `require` for no gameplay gain. New services go next to the old ones. The two new shared modules (`Util`, `RateLimit`) go in `shared/`.

Extend rather than replace:
- `DispatchService` becomes the dispatch view of a new `IncidentService`. Its remotes and the client board keep working.
- `DataService` gets a schema version and migrations instead of being replaced.
- `VehicleService` keeps ownership, permissions and spawning. Only `build()` gets swapped for A-Chassis later.

## 5. Proposed order (foundation)

1. `Util` and `RateLimit` modules, used by all 14 remotes. Vehicle spawn cooldown. (S6, S8)
2. Farming fixes and dispatch permissions. (S1, S2, S3, S5, S7)
3. Profile schema v2: `version`, wanted, jail time (moved in with migration), and empty `agencies` (XP, rank, certs), `jobs`, `settings`. (S4, S9)
4. `IncidentService`: unique IDs, P1 to P3, statuses, assigned units, resolution, and completion IDs to stop double rewards. Dispatch moves on top of it.
5. Unit status and radio channels.
6. `ProgressionService`: XP from incident completion, ranks per agency.
7. Certifications and academy.

Then vehicle abstraction, the road system, and so on, per the blueprint's weeks 9+.

## 6. Decisions that need Kendrick

1. **Salaries all $400?** That cuts GPD/OCSO from $450, CSHP from $500 and SBI from $550.
2. **Lower arrest pay?** $200 to $100, wanted bonus $150 to $50, and drop the $50 officer pay per ticket.
3. **Server size and map:** 40 players and 8,000 x 8,000 studs to start?
4. **Rank ladders:** use the blueprint's lists? GPD's comes from AMPD, which matches your notes.
5. **Folder layout:** keep it flat (recommended) or reorganize?
6. **Downed window:** 60s to 90s?
7. **Robbery minimum officers:** bank needs 5 cops online. Fine for 40-player servers, but it locks banks out in small test servers.
8. **Bans:** move to Roblox's built-in ban system (it also catches alt accounts)?
