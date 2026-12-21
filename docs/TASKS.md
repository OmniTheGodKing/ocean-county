# Ocean County: Tasks

Ordered backlog. Statuses: **impl** (code written), **static** (build + lint + type check pass), **runtime** (tested in Studio), **visual** (screenshots reviewed), **multi** (tested with 2+ players), **blocked**.

Plan: `Blueprint v1.txt`. Findings: `Audit.md`. State: `PROJECT_STATUS.md`.

## BASE GAME PLAN (2026-12-20, beats everything below)
Goal: one playable loop per role, proven in Studio, on the downtown map. No new vehicles, uniforms, map or props until it passes. Done = the checklist in `Base Game Directive v1.txt` section 5.

| Wave | Work | Owner | Status | Passes when |
| --- | --- | --- | --- | --- |
| 1a | New HUD, menu, driving controls, phone layout (`UI_SPEC.md`) | UI/UX | done: HUD v2 (d0fef13), rough spots and shared panel style (f4c6939), solo Studio checked | Studio shots at desktop and phone sizes, every old button reachable |
| 1b | Custody, grounds, robbery checks, respawn, shutdown fixes (12 items from the 2026-12-20 audit) | Backend | done (8e4b88b), QA reviewed and fixed; solo checked: robbery pays, wanted can't go on duty, wanted reset respawn | QA review, then solo Studio checks |
| 1c | Vault notes: blueprint, alignment matrix, roadmap, decisions, backlog | Docs | done, in the vault | Lead review |
| 2 | Independent review of 1a and 1b, try to break them | QA | done for passes A, B and C (`docs/LOOP_AUDIT.md`), fixes applied | Findings fixed |
| 3 | Role walkthroughs in Studio, start to finish: GPD patrol and call, fire, EMS patient to hospital, tow, mechanic, trucker, Public Works, stocker | Lead, World for map faults | solo parts done (2026-12-21); two-player parts open | Each loop finishes without admin commands |
| 4 | Panels onto the new UI pattern: jobs, MDT, phone, store, locker, dealer | UI/UX | shared panel style done (f4c6939); per-panel layout pass open | Same checks as 1a |

## Alpha milestone (2026-12-21)
Goal: every playable team's loop working for a closed alpha. Mirrors the Next list in `PROJECT_STATUS.md`.
- [ ] UI polish: phone label truncation, bus stop label
- [ ] Two-player test session (cuff, escort, arrest, jail, fire to EMS hand-off, tow to mechanic, downed and revive)
- [ ] Persistence test on a published place (cash, car, jail time, fuel and health)
- [ ] Closed alpha checklist
| 5 | Live map choice: move published servers from the placeholder to downtown | World, Kendrick's OK | todo | Loops pass, frame rate and memory measured |
| 6 | Two-account test: cuff, escort, seat, arrest, jail, stops, ID, tickets, shared calls, voice | Kendrick plus a second account | todo | Steps in the vault testing checklist |
| 7 | Cash and bank split, then losing what you carry on death, evasion penalties, bank robbery losses, jurisdiction | Backend | parked: values not decided, Kendrick said not now (2026-12-20) | |

Seen working in Studio 2026-12-20 (solo): clean server start, joining GPD, fleet officer, patrol car, emergency lights, EMS assess/treat/load/hospital handoff, dumpster fire, store robbery, wanted blocked from duty, new HUD on desktop and phone. Not yet seen: structure fire rescue on E, cuffs surviving death (needs 2 players), stranded cuff release.
Map note: downtown has one civilian spawn, so a wanted reset still lands at that spawn.

## Foundation
| Task | Status | Commit |
| --- | --- | --- |
| Code audit (`Audit.md`) | done | 3c7355d |
| Local Git, pinned tools (Rokit), `scripts/check.sh` | static | bc3c107 |
| `RateLimit` module on every client-to-server remote | static | bc3c107 |
| 20s vehicle spawn cooldown, purchase limit | static | bc3c107 |
| Farming fixes: no ticket pay, arrest and revive pair cooldowns | static | bc3c107 |
| Dispatch: only responders clear calls, MDT limit | static | bc3c107 |
| AFK check on paychecks | static | bc3c107 |
| Save data v2: jail and wanted in profile, migration, load/leave hooks | static | 0412980 |
| **Runtime test of everything above in Studio** | blocked: Studio MCP not connected | |
| `IncidentService` (IDs, P1-P3, statuses, completion IDs); Dispatch on top | static | d33a706 |
| Unit status (en route / on scene) on the board | static | d33a706 |
| Radio channels + presets | static | 1c668ed |
| `ProgressionService` (XP, ranks per agency) | static | a1e98d4 |
| Academy quiz + cert | static | 6c3dcb2 |
| Bans to `Players:BanAsync`, admin action log | static | 7d1699a |
| Shared `Util` (teamIdOf, isLaw, rootOf copied in 6 files) | static | 7e4782f |
| Vehicle abstraction (A-Chassis ready) | todo (models done, code-built chassis kept) | |
| Road layout drawing, county + downtown (`tools/map`, `docs/map`) | done, Kendrick OK'd downtown | ed64db1 |
| Downtown Greenville: streets, 10 signals, 2 bridges, riverfront, GPD HQ exterior, plain block buildings (`tools/map`, `DowntownMap.luau`) | part tested in Studio, rest of R64-R70 owed | |
| Mesh downtown, 45 buildings in 12 blocks (Blosm, modular kit, Buildify assembly, `tools/blender/map`, `MeshBlocks.luau`) | uploaded, runtime + visual in Studio play test | |
| Scale x1.33 for downtown and all vehicles | part tested in Studio (GPD SUV drive), rest owed in PROJECT_STATUS | |
| Rest of the county: highways, districts, towns | todo, one district at a time | |
| Art direction guide, references, asset inventory | todo (before map art) | |

## Overnight build, 2026-12-14
| Task | Status | Commit |
| --- | --- | --- |
| Systems 2 to 4: MDT and dispatch, radio and voice, minimap | runtime solo, voice needs multi | df874ee, 9460183 |
| System 5: arrest anywhere, taser, baton, surrender | static, needs multi | df874ee |
| Systems 6 to 8: dealer, store, locker | runtime part (R77 to R80) | 2a9da92 |
| Interiors: GPD, OCSO, jail, hospital, CSHP, Fire Station 1 | runtime + visual part (R81, R82) | c682def |
| Detailed sedan and ambulance models | started, paused for usage | |
| Detailed furniture props, and a service that swaps them in | todo | |
| GPD lobby and detailed furniture (`PropMeshes.luau`, `police_set.py`) | runtime + visual in GPD HQ, other buildings owed | this commit |
| Second furniture set: armory, custody, break room, garage (`police_set2.py`) | uploaded, runtime + visual in GPD HQ (4 rooms) | this commit |
| GPD outside badge to the city shield | runtime + visual | this commit |
| Save the VC Radio switch (save v15) | static | this commit |
| Interiors for shops, City Hall, courthouse; upper floors | todo | |

## V1 launch
- [ ] Greenville roads, highways, five communities, core facilities (vertical slice first: downtown + GPD HQ)
- [ ] Original fleet + dealership expansion
- [x] Traffic stops (static, 3f536fb)
- [x] Wanted levels 1-4, robbery tiers, criminal reputation (static, 0fed5de)
- [x] Dart-tag pursuit (static, a887736)
- [x] Tow job (static)
- [x] Housing (basic) (static)
- [x] Vehicle customization: paint, wheels, plates, 3 new cars (static)
- [x] Fuel, crash damage, repairs, recovery (static)
- [ ] Motorcycle, interiors/accessories
- [x] NPC medical calls, 90s downed window (static, ebdf82f)
- [x] Fire categories + rescue (static)
- [x] Body cam (static, a03d8e7)
- [x] Weather + day/night (static, 1cd82f9)
- [x] Mobile UI pass (static, needs visual review)
- [x] Moderation reports + logs (static; VDM and interaction hooks later)
- [x] Economy pass (static, Council). Outcome pay parts superseded by addendum 5
- [ ] Closed multiplayer test

## Addendum phases (docs/Addendum v1.txt; confirmed rules vs proposals in the vault Roadmap note)
### Phase 1: shared foundations
- [x] Duty-time payroll, remove all emergency outcome pay (static)
- [x] Remove overhead WANTED tags (static)
- [x] Event director step 1: roles, incident source, generators (Medical/Fire/Tow port), :director (static)
- [x] Police routine call generator (static)
- [x] Event director step 2: composite collision with per-role AI fallbacks (static)
- [ ] Service requests on IncidentService (source player/environment/NPC, roles, assignment, fallback)
- [x] Identity + vehicle records, schema v8: per-car id, permanent plate, registration, citations, owner fines UI (static)
- [ ] Global custom-plate reservation: built (`PlateRegistry`, Plates_v1), rules tested in Studio on the memory fallback, real DataStore path not tested
- [ ] Authorization grants (source, scope, expiry) used by stops, ID, detention
### Phase 2: information-driven policing
- [x] Hidden suspect state: wanted server-only, PrivateStatus to owner, MDT person lookup needs a grant (stop/cuff/booking), board never names suspects (static)
- [x] Leak pass 2: vehicle owner, pursuit tags, escort moved server-side (static)
- [x] Leak pass 3: jail reason/time and progress moved to PrivateStatus; public InCustody only (static)
- [x] Progression: duty minutes per agency, academy + field training, appointed eligibility hours, service stats, no XP (static, Council)
- [x] Board source tags + player-first sort (static)
- [x] MDT: BOLOs (plate/description), warrant requests tied to incidents, convictions, cleared history (save v9) (static)
- [x] Traffic: observed speeding grants, cameras mail fines to owner, ALPR ping, suspended-registration charge; K signals freely, enforcement only on grounded stops (static)
- [x] Siren tones (Q) + horn (hold X), always manual (static; silent until Kendrick picks audio IDs)
- [x] Vehicle controls: signals, hazards, headlights, brake/reverse lights, handbrake, dashboard, light modes, scene lights (static; R54-R63 owed)
- [x] ID requests (I): compulsory only with grounds, voluntary decline has no effect; cuffing free, MDT/booking need grounds; warrant counts only once identity is legitimately known (static)
### Phase 3: civilian services
- [x] Tow contract queue: roadside requests, grounded police impounds, generated wrecks, county fallback, impound release (save v10) (static)
- [x] Mechanic job: repair orders, county shop fallback, NPC customer generator (static)
- [x] Civilian phone (O): bank, mail (save v11), fines, vehicles, jobs, 911, status (static)
- [x] Civilian earnings retuned to addendum 5 targets (big cut from old values; verify in playtest)
### Phase 4: living county
- [x] Living county pass 1: districts, weather-driven outages/debris/snow, Public Works job + Plow Truck, county fallbacks, maintenance generator (static)
- [x] Living county pass 2: traffic signals (flash red in outages), observed red-light violation, wet-road handling, weather collision cadence (static)
### Phase 5-6
- [x] Onboarding: path picker, auto-ticking checklist, F1 help with rights page, Controls.luau key list (save v12) (static)
- [x] Car keys and lending, up to 3 holders, session-only (static)
- [x] Vehicle models: 21 original Blender models, VehicleDressing loader with box-car fallback, agency liveries, GPD_Truck/OCSO_Truck (static; FBX import into Studio pending) b02554e 2af7aa2
- [x] Danton Striker police sedan rebuilt from photos, uploaded, loaded at server start (solo play tested as GPD; dark versions seen in Edit only)
- [x] Keystone Guardian fire engine from photos, uploaded, solo play tested as OCFD
- [x] Forge Medix ambulance from photos, uploaded, solo play tested as OCEMS
- [ ] Calder Sentinel (Tahoe) and Ridgeback (Silverado) from photos
- [x] Fleet officer NPCs, spawn outside and seat the driver, vehicle and livery names (play tested solo; SBI owed)
- [x] Ambulance in county blue with county branding (play tested solo)
- [x] Ocean County crest designed with Kendrick and drawn in game (on the ambulance, play tested)
- [ ] County crest on the fire engine and sheriff cars, EMS uniforms off orange (ask Kendrick first)
- [ ] Siren, passengers and night look on the three new vehicles; two-player check
- [x] Dealer preview and package browser show the real car (solo play test as CSHP; phone size and fast flipping not checked)
- [x] Side window lights (`LightRed_Side`, `LightBlue_Side`) floated off the Striker's leaning glass; now measured per model (`sideGlass` in STYLES). New leaning cars need their own numbers
- [ ] Dealer preview can't show SurfaceGui lettering, only printed liveries
- [ ] Silver upper half for the highway patrol sedan
- [ ] Waiting on Studio tests: supply chains, used car market
- [x] Investigations: scene evidence (footage, casings, witness), suspect links, BOLO from evidence, warrants from evidence links (static)
- [ ] **next** Businesses, supply chains, used cars, recreation; investigations, NPC population, onboarding

## Berkeley County feature set (Kendrick's spec, 2026-12-13)
One at a time, each checked in Studio before the next.
- [x] 1. Jobs menu, callsigns, SBI unlock, arrest pay and count (save v13) (runtime + visual solo; multi owed, R71-R72)
- [ ] 2. MDT: Queries (Records + Dispatch), Map, Bolos, Active Units: built, part tested (R73)
- [ ] 3. Crime-to-call pipeline: built (toast, MDT entry, Public Works radio lines for power and signal faults). R73 owed in part
- [ ] 4. Radio and proximity voice on one key (N): built. Two-account voice test owed, must pass before publishing (R74)
- [ ] 5. Arrest flow: built (cuff on the move from beside or behind, locked escort, Arrest straight to jail). Needs a two-player test
- [ ] 6. Clothing locker: built, part tested (R80). Including the locked SWAT, SERT and ERT outfits (rules in `TeamConfig.units`)
- [ ] 7. Vehicle dealer: Browse, Purchase, Spawn, packages, light options: built, real car preview added 2026-12-19
- [ ] 8. Weapon and equipment store: built, part tested (R78). Monetization tiers are Kendrick's call

## Vehicle realism (Kendrick, 2026-12-18)
- [ ] Upload the waiting ambulance and sheriff Striker meshes (needs Studio asset permission)
- [x] Realism pass on the sheriff Striker (look approved, seen in Studio Edit only; crest fix seen in Blender only; not uploaded or driven)
- [ ] Roll it out to every vehicle after Kendrick approves
- [ ] Danton Mesa Pursuit (Durango), CSHP: model, look and wiring done, seen in Studio Edit. Left: upload, then drive test
- [ ] GPD Ford Taurus police sedan: Forge Regent. Model, look and wiring done, seen in Studio Edit. Left: upload, then drive test and seat height
- [ ] CSHP Mustang and Tahoe
- [ ] SBI unmarked civilian cars (Honda types), later
- [x] GPD no longer gets the Charger (Kendrick, 2026-12-19)
- [ ] Check the new lighting in the other interiors and on a weak device

## Post-launch
- [ ] Specialties, K9, drone/RTCC, SBI cases
- [ ] Expanded housing, businesses, coastline
- [ ] Seasonal events, more vehicles, bigger county
- [ ] Streetlight glow through lighting (bloom), not particles
- [x] Downtown shade variation: trees, sidewalks, lots, roofs (2026-12-19). Grass is still one color
- [ ] Two-player test: during a traffic stop the driver (and the owner of a lent car) can't switch team, take out another car or use recovery. Leaving the game still ends the stop with no penalty
- [ ] Measure wind and mist on a phone; check a car's gust and rain sway by eye
