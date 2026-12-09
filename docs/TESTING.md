# Testing

## Static (every commit)
`bash scripts/check.sh`: Rojo build, Selene (0 errors), luau-lsp compared to `.tools/analyze-baseline.txt`.

Known luau-lsp noise in the baseline: `pcall` return-count false positives, `Instance | true` from seat tables in VehicleService, `LoadCharacter` deprecation, BillboardGui casts. None are runtime bugs.

## Runtime checks still owed (need Studio)
Run each in Studio with API Services on. Two-player items use Test > Clients and Servers > 2 players.

| # | Check | Expected | Status |
| --- | --- | --- | --- |
| R1 | Spawn a car, spawn again right away | "Wait Ns" message, second car not built | owed |
| R2 | Ticket the same civilian twice within 60s (2 players) | Second ticket refused; officer gets no money | owed |
| R3 | Book the same suspect twice within 20 min | First booking pays, second says no bonus | owed |
| R4 | Revive the same player twice within 15 min | Second revive gives no pay | owed |
| R5 | Respond to a call, clear it; as another officer, try to clear a call you're not on | First clears; second has no Clear button | owed |
| R6 | Stand still 5+ min until a paycheck | "No paycheck: you've been AFK" | owed |
| R7 | Get wanted, leave, rejoin | Still wanted with the time that was left | owed |
| R8 | Get jailed, leave, rejoin | Back in a cell with the time that was left | owed |
| R9 | Leave while cuffed, rejoin | 5 minutes of jail | owed |
| R10 | Old save (pre-v2) loads | No errors, cash and cars intact, `version` = 2 | owed |
| R11 | Call 911, respond, press On scene, clear | Board shows OC ref, P2, your status; clearing removes it | owed |
| R12 | Start a fire as admin (`:fire`), put it out | Fire incident P1 appears, disappears when out | owed |
| R13 | Down a player, revive with EMS | Person-down P1 appears, closes on revive | owed |
| R15 | Radio: send on GPD as GPD, check OCSO doesn't see it; Countywide reaches both | Channel isolation works, text filtered | owed |
| R16 | Respond to a call, get on scene, clear it | +XP toast, HUD XP rises; clearing again gives nothing | owed |
| R17 | Fail then pass the academy | Fail shows score, retake waits 60s; pass gives cert, +250 XP, promotion to rank 2 | owed |
| R18 | `:rank name Sergeant` as admin | Rank changes on HUD | owed |
| R19 | `:ban` an alt, rejoin; `:unban` | Kicked with reason, can't rejoin; unban lets them back; `:log` lists both | owed (needs live server, BanAsync may not work in Studio) |
| R20 | Watch a full day; `:weather heavy_rain`, `:time 21` | Day 45 min, night 15; rain follows camera, fades in over ~20s; clock jumps | owed, needs screenshots |
| R21 | As EMS, `:medical`, assess, treat, load into ambulance, drive to bay | Call on board, prompts in order, $150 + XP at handoff, patient gone | owed |
| R22 | Rob the bank, then shoot someone | Wanted 4 stars ~10 min, P1 alarm; a second bank/warehouse is blocked; rep title toast | owed |
| R23 | As GPD, press K near a civilian driving a car, write a ticket (T), press Citation; then stop another car and drive off >300 studs for 20s | Stop panel shows ref/plate; Citation needs a ticket first; driver record saved (`stops`); fleeing makes them wanted 1 star and resolves the incident | owed |
| R24 | As GPD in a patrol car, press Y behind a fleeing civilian car; check from another officer; tag again within 180s | Red TAGGED marker with distance and seconds shows for all law players; clears at 90s or when the call is cleared; second tag within 180s is refused | owed |
| R25 | As GPD or OCFD, press U to toggle the body cam; then sit in a patrol car and turn on the lights; then as admin run `:bodycam name` | U toggles a blinking REC plus clock top-left, other players see a red dot over your head within 60 studs; lights on in a car auto-starts it; `:bodycam name` lists on/off events with the call ref and reason; civilians can't turn it on | owed |
| R26 | Take Tow Operator, spawn a Tow Truck at the impound pad, wait for a wreck call (C board, HUD waypoint), hold F to hook, drive to the impound zone; leave a civilian car empty 5 min with owner 500+ studs away | +$250 and call resolves; abandoned car becomes a call and is impounded, owner toasted; agency cars never called; non-tow players can't hook; unhooked calls cancel at 10 min | owed |
| R27 | As OCFD: `:fire brush`, `vehicle`, `structure`, `dumpster`; second `:fire` while one burns; structure fire with and without the engine nearby; rescue the victim, then repeat without rescuing; leave a fire alone | Right text/priority/look per category, car prop removed after; second fire refused; large flames need the engine within 60 studs; "1 rescued" + $150 bonus, or after 45s "victim not rescued" at half pay; unattended fires spread (max+3) and burn-outs cancel; each firefighter paid once | owed |
| R28 | Rent an apartment at Realty, re-rent; buy a small house then a luxury one; rejoin; lock door, test stranger/guest/officer; spawn at home; spawn a car from your pad; fill all plots of one tier | $500 adds 7 days; replace confirm shows, plot swaps; plot re-claimed with your name on the sign; stranger gets "Locked.", guest and police get in, Leave works; home spawn only as Civilian, not jailed/cuffed; car spawns on your pad; extra owner gets "No free ..." | owed |
| R29 | Buy Economy, Family LX, Luxury Sedan; at the Mod Shop buy paint, wheels, plate; re-pick the current option; try from 30 studs, with no cash, bad/taken/filtered plates; respawn and rejoin | Right charges, car updates at once; re-pick free; far/broke refused; bad plates refused; mods persist (schema v6) | owed |
| R30 | 2+ players: down B, `:dmg B`; send a report, a second within 60s, same target within 10 min; `:reports`, `:money A`; down 3 players unprovoked; earn $5k+ | Damage entries with weapon/teams/DOWNED; report toasts to reporter and admins, limits enforced; RDM and money-spike flags appear in `:flags`, nobody kicked | owed |
| R31 | Clear a 911 call made by another player after 45s; clear a second one from the same caller within 10 min; resolve a traffic stop | +$100 once, second gives nothing, stop gives XP but no cash; paychecks are $400 for every agency | owed |
| R32 | Drive a Family Sedan until low/no fuel; refuel at Coastal Fuel; crash hard; repair at the Repair Bay; Recover from the V menu (own car and a police car) | Fuel bar drains, toast under 15, no throttle at 0; $50 refuel, free above 90; crash damage max 40/hit, limp under 35, wrecked at 0, normal braking no damage; $100/$300 repair; recovery $150 (free for agency cars), nearest free pad, fuel >= 25, 60s cooldown; police/taxi show no fuel or health | owed |
| R33 | Studio Test > Device, phone ~800x380 landscape, plus a 1280x720 window | Menu button bottom-center opens a 2-4 column grid of 44px buttons, tapping one closes it and opens its panel; every panel fits and scrolls; Cuff/Escort/Put in car show with cuffs out; Lights/Siren next to the speedo clear of the jump button; radio feed top-left, status top-right; desktop layout unchanged, bar scrolls sideways. Known risks: status card may overlap fuel block by ~15px, radio feed vs chat window, layout swap on resize | owed, needs screenshots |
| R34 | Two officers on duty 10 min: one patrols, one stands still at a post using the radio/MDT now and then; one goes fully idle; switch agency mid-shift | Both active officers get $400 per 5 min of duty, no bonus for arrests/calls/fires/revives; idle player gets one "Duty pay is paused" toast and no pay; switching keeps accumulated time, no double pay | owed |
| R35 | One EMS, one OCFD, one tow operator on duty, nobody else; watch `:director` for 15 min; place a 911 call while EMS is idle | Medical call ~5 min, fire ~8 min, wreck ~4 min, never more than one each open; `:director` lines show on-duty, open/target, cooldown; no generated spawn while a player call for that role is unassigned | owed |
| R36 | Rob a store, then as an officer MDT the robber by name before and after cuffing; run a plate; exploit-style check: read every player's attributes from a client (command bar) | Before grounds: same refusal as for an unknown name; after cuffing or a stop: wanted reason and record shown; plate shows owner only; no wanted data in any attribute; robber sees own WANTED on HUD; board text never names the robber | owed |
| R37 | New officer: pass academy, patrol 1h; then visit 4 checkpoints, set a radio status, attend 3 calls; play past 6h in a day; `:stats` and `:hours` | Rung 2 after academy + 1h, field training progress on HUD, rung 3 after cert + 5h; no XP anywhere; minutes stop counting toward rank after 6h (pay continues); stats show arrests/citations/calls etc. Checkpoint markers not inside buildings | owed |
| R38 | From a second client (command bar), read every vehicle's and player's attributes during a pursuit with a tag and an escort | No Owner/OwnerName/TaggedBy/TagUntil/EscortedBy; car names don't include usernames; officers still see tag markers; suspect sees none; escort button still toggles | owed |
| R39 | One officer alone 15 min with `:director`; then a player 911 call of the same priority as an open generated call | A routine call (noise, welfare, parking, etc.) appears after ~2 min idle; clears by standing on scene 20s or "Check area"; marker removed; board chips [911]/[AUTO]/[OFFICER]; 911 call sorts above the generated one; no cash or XP | owed |
| R40 | Get jailed, then from another client read the jailed player's attributes; check own HUD and jail timer | Only InCustody visible to others; own reason and timer shown; HUD rank and field training progress still update | owed |
| R41 | `:collision` with (a) only one officer on, (b) officer + EMS + tow, (c) nobody; ignore one part in (b) | (a) police scene incident + AI patient/wreck props removed after ~3 min; (b) three linked incidents (same scene), tow pays on impound; ignored part cancels as "Handled by county units" at 5 min; (c) props only, gone after 3 min; nothing left behind after 15 min | owed |
| R42 | Join with a v7 save that owns cars with a custom plate; spawn twice; `:camfine` 1, 3 and 5 times; MDT the plate; Pay all | Migration keeps cars, mods and custom plate; plate same every spawn; registration flips to FLAGGED at 3 and SUSPENDED at 5 (owner notified); MDT shows registration + unpaid count, nothing about the owner personally; Pay all takes the cash and resets to VALID | owed |
| R14 | Rob a register, get booked | Robbery incident closes on booking; spamming the prompt makes one alarm per 30s | owed |
