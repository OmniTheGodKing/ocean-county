# Design decisions

Claude's calls under the autonomy directive, plus deviations from the blueprint. Kendrick's own decisions are in the vault (`Claude/Logs/Decisions.md`).

| Date | Decision | Why | Council? |
| --- | --- | --- | --- |
| 2026-12-08 | Economy pass: agencies equalized at $400, arrest $100 + wanted $50, $100 per cleared police call; fire per-category pay kept; civilian job pay unchanged until run times are measured | Blueprint 11 + Council | Yes |
| 2026-12-08 | Call pay only for calls someone else made, 45s minimum age, once per officer/caller per 10 min, 12/hour cap; traffic stops and pursuits give XP only, pair-limited | Closes 911-friend and self-made-incident farming found by the Council | Yes |
| 2026-12-08 | Keep the flat `src/server`, `src/shared`, `src/client` layout instead of the blueprint's `Services/`, `Controllers/`, `Config/` folders | 22 files, config already separate; a move touches every require for no gameplay gain. Blueprint says adapt to the actual repo. | No |
| 2026-12-08 | Officers no longer earn money from tickets | Blueprint 11.3, and it was a farming exploit | No |
| 2026-12-08 | Arrest bonus paid once per officer/suspect pair per 20 min, revive pay once per pair per 15 min. Amounts unchanged for now. | Stops farming without changing the economy before the economy pass | No |
| 2026-12-08 | Salary equalization, lower arrest bonuses, robbery tiers: **deferred** to the economy pass | Those are balance calls that need real play data; Council review then | Planned |
| 2026-12-08 | Wanted time left freezes while offline instead of ticking down | Blueprint 8: disconnecting must not clear unresolved status | No |
| 2026-12-08 | Old `JailTime_v1` store is read once and left in place, not deleted | No destructive data operations; the flag in the profile stops double reads | No |
| 2026-12-08 | Every agency uses the same XP steps (0, 250, 1,500, 4,000, 8,000 ...); first three ranks automatic, rest appointed | Blueprint only gave GPD numbers; same steps keep agencies equally rewarding, no pay-to-rank | No (cheap to tune in `Ranks.luau`) |
| 2026-12-08 | Incident XP only if on scene (status or within 150 studs) | Stops clicking Respond on everything from spawn to farm XP | No |
| 2026-12-08 | Academy is a quiz, not a staff session | Blueprint 10.5: basic gameplay must work without scheduled sessions; staff field training can come later for specialties | No |
| 2026-12-08 | StyLua installed but not enforced | Reformatting every file now would bury real diffs | No |
| 2026-12-08 | Emergency pay is duty time only (addendum 5, owner confirmed): removed arrest/wanted bonuses, call pay, revive, medical and fire cash. $400 per 300s of eligible duty, time carries across agency switches | Owner decision; patrol pays the same as busy shifts, nothing to farm | No (confirmed by owner) |
| 2026-12-08 | Duty activity = movement, any remote action, or a client input ping within 10 min (5 min for Civilian) | Stationary duty must not be punished (addendum 5). A client ping can be faked, but so can any AFK macro; moderation money logs cover abuse | No |
| 2026-12-08 | Event director: central scheduler with registered generators, staged. First a behaviour-preserving port of Medical/Fire/Tow timers, a shared role resolver, incident source field, admin :director readout. Composite events and contracts later | Owner wants it early; port is safe without runtime tests, composites aren't | Yes |
| 2026-12-08 | Overhead WANTED tags removed (addendum 6) | Owner decision; information-driven policing | No (confirmed by owner) |
| 2026-12-08 | Wanted state server-only; owner gets it via PrivateStatus. MDT person lookup needs an identity grant (traffic stop, cuff + 5 min, booking 10 min); one refusal message for every no-grant case | Owner priority: suspect info stays server-side until police get it through gameplay; no yes/no oracle | No (owner rule) |
| 2026-12-08 | Progression: per-agency duty minutes, not XP. Auto ranks: rung 2 academy + 1h, rung 3 field training + 5h. Appointed eligibility 15/30/50/80/120/160/200h (SBI uses those in order). Law-to-law and fire-to-EMS time count 50%. 6h/day counts toward progression. Service stats recorded, never rewarded | Owner: no incident XP; Council set the rates, readable hours over abstract XP, humans decide appointed ranks | Yes |
| 2026-12-08 | Vehicle + identity records live in the owner's profile (schema v8): vehicle id and permanent plate per purchase, registration status, citations on the car; license status on identity. Camera fines go straight to the online owner (cars only exist while the owner is in the server). Global store only for custom plate reservations | ProfileStore session lock avoids cross-server conflicts; no offline queue needed | Yes |
| 2026-12-08 | Composite collision: one incident per role on duty, AI handles absent roles after 180s, unclaimed player parts cancel at 300s, scene max 15 min | Addendum 3: solo play, nobody stranded, nothing orphaned | No |
| 2026-12-09 | Signal vs detention: K always signals a stop; server marks it grounded (observed violation grant, suspended or flagged vehicle) or not. Citations, compulsory ID and flee penalties only on grounded stops. Emergency vehicle controls never gated | Owner rule: preserve freedom and manual control; restrictions stop unjustified enforcement, not RP | No (owner rule) |
