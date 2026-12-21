# Gameplay loop audit (2026-12-21)

Read-only audit of `src/` against the Core Game Design Blueprint v1.0 and the base game milestone: every playable team can join, get gear and a vehicle, find work solo, do it, get paid and repeat. Static review only: nothing here was run. "needs Studio" means the code path looks complete but only a play test can say it works. Line numbers are as of the working tree on 2026-12-21 (UI agent has uncommitted changes in `src/client`, server untouched).

Map note: Studio builds downtown (`MapConfig.luau` STUDIO_MAP), published servers build the placeholder county (LIVE_MAP). Everything below is judged on downtown. Downtown carries every tag the loops need (checked in `assets/map/downtown.model.json`): JobBoard 1, WorkSpot 15 (Construction 4, Stocker 3, Farmer 3, Logger 5), DropPoint 6, BusStop 6, VehicleSpawn 18, Hospital 1, FireSpot 8, PoliceCallSpot 10, PatrolCheckpoint 7, Robbable 4, RepairBay/RepairStation/RepairDesk 1 each, Impound 1, FuelPump 3, Dealership 1, Realty 1, Streetlight 303, RoadSegment 178. No MedicalSpot (patients fall back to DropPoints), no DisplayName attributes on stops.

## 1. Teams and jobs

Teams come from `shared/TeamConfig.luau:59-139`, civilian jobs from `shared/Jobs.luau:24-35`, both merged into the Jobs menu by `shared/JobList.luau`. Joining goes through `TeamService.onChooseTeam` (`server/TeamService.luau:121-193`): rate limited, refuses cuffed/downed/jailed, refuses agencies while wanted (`:146`), checks callsign, requirements and slots, then `assign` respawns the player (`:104-119`).

Status key: **W** works (code complete, seen in Studio where noted), **P** partial, **B** broken, **M** missing, **S?** code complete, needs Studio.

| Team / job | Join | Gear | Vehicle | Finds work solo via | Do work | Paid | Repeat |
| --- | --- | --- | --- | --- | --- | --- | --- |
| GPD | W (seen 12-20) | W loadout + Armory/Locker | W fleet desk (seen 12-20) | `police_routine` generator, collision scenes, player 911 | P: routine call = drive to marker, hold F | W duty pay + arrest pay | W |
| OCSO | S? | S? | S? desk at (227,1374) | same as GPD | P: same as GPD, no county/jail role | W | W |
| CSHP | S? | S? | S? desk at (-155,1711) | same as GPD | P: same as GPD; traffic work needs other players | W | W |
| SBI | B for new players: needs 25 arrests + 10 h (`TeamConfig.luau:115`) | S? | S? | same as GPD | P: no SBI-only work | W | W |
| OCFD | S? | none needed (prompt-based) | S? engine from desk | `fire_random`, one fire, 480 s cooldown | W dumpster fire seen 12-20; structure rescue not seen | W duty pay | P: long idle gaps |
| OCEMS | W | none needed | W ambulance (seen) | `medical_npc` 300 s, collision scenes, person-down calls | W assess/treat/load/handoff seen 12-20 | W duty pay | W |
| Civilian (no job) | W | none | W free Sedan, dealer cars | none needed (free roam) | n/a | W $40 per 5 active min | W |
| Trucker | S? | none | S? BoxTruck at any civilian pad within 50 studs | route marker (JobTarget) | S? dwell 8 s at DropPoint | S? per-leg pay | S? |
| Bus | S? | none | S? Bus | route marker | S? | S? | P: stop order not guaranteed (see 5) |
| Taxi | S? | none | S? Taxi | route marker | S? | S? | S? |
| Tow | S? | none | S? TowTruck | wrecks every 100 s, abandoned cars, player requests, impounds; board (C) + waypoint | S? hook, drive to Impound/RepairBay | S? $250 generated, requester price | P: quit mid-tow strands the call |
| Mechanic | S? | none | none needed | NPC customers every 95 s, player car orders, towed-in orders | S? diagnose (F) + repair (G) | S? | S? |
| Public Works | S? | none | S? PlowTruck (job-locked) | routine potholes/streetlights (20 s cooldown, cap 3), outages, debris, snow | S? hold prompts | S? per task | S? |
| Stocker / Construction / Farmer / Logger | S? | none | none | **M: no marker, no map icon** ("Find the work spots", `JobService.luau:129`) | S? hold F, per-spot cooldown 25 s | S? $15-23 per task | S? |
| Crime (any civilian) | W | store guns | own car | Robbable registers (4) | W store robbery seen 12-20 | W cash on completion | P: live needs 2-5 police online (`CrimeService.luau:314`) |

Evidence per loop:

- **Police (GPD/OCSO/CSHP/SBI).** Gear: Cuff, LessLethal, Weapon and Equipment services each fill `ServerStorage.Loadouts[teamId]`, given on spawn by `TeamService.giveLoadout` (`TeamService.luau:80-96`). Vehicle: fleet desk only (`VehicleService.luau:797-804`, desks hardcoded at downtown coords in `FleetService.luau:20-27`, built only if a team pad is near, `:176-180`). Work: `PoliceCallService` (`:17-24`: cooldown 240, idle 120, max 2) cleared by standing 20 s on scene or the Check area prompt (`:233-249`); `CollisionService` scene every 600 s (`:35-37`); player 911 (`DispatchService.luau:203-241`); robbery alarms. Pay: duty loop `DataService.luau:700-745` ($400 per 5 min, `Economy.luau:9-16`), arrest pay `ProgressionService.luau:207-229` (parked decision). Agencies are functionally identical: no jurisdiction code anywhere (parked), OCSO detention/transport has no mechanic (arrest teleports the suspect to a cell from anywhere, `JailService.luau:2`), SBI has no case source of its own.
- **OCFD.** `FireService.startFire` (`FireService.luau:68-335`), one fire server-wide (`fireActive`, `:29,87`), generator cooldown `Fire.INTERVAL = 480` (`shared/Fire.luau:29`). Hold F per flame, Large flames need an engine within 80 studs (`:160`). Trapped victim rescue on E (`:248-285`). No cash for outcomes (correct per addendum).
- **OCEMS.** `MedicalService` (`:216-271`): assess, treat, load into an ambulance within 40 studs, drive within 40 studs of the Hospital part (`:332-336`) or release on scene. One case server-wide (`active`, `:53,217`). Downed players: revive prompt for EMS and fire (`WeaponService.luau:141-165`), 90 s bleed-out.
- **Route jobs.** `JobService.take` (`:99-132`) picks a stop; arrival loop (`:262-296`) pays `base + perStud x leg` after the dwell. Job vehicles have no `job` lock except PlowTruck (`shared/Vehicles.luau:59-63`), any civilian pad within 50 studs (`VehicleService.luau:832-840`).
- **Tow.** `TowService` header (`:1-33`) matches code: wreck generator (`:1189-1200`), abandoned scan (`:561-605`), requests (`:667`), impounds (`:752`), complete pays once via `claimReward` (`:829-884`), County tow fallback (`:886-959`).
- **Mechanic.** `MechanicService` header (`:1-29`); scan opens car and towed-in orders (`:820-857`); NPC customer generator (`:976`). Pay = what the owner paid (`:473-530`).
- **Public Works.** `PublicWorksService` shared prompt and pay (`:43-90`); routine generator in `RoadService.luau:780` (cooldown 20, cap 3); outages `PowerService.luau:301`; debris/snow `RoadService.luau:355,402`.
- **Spot jobs.** `JobService.setupSpot` (`:136-179`): job check, real hold (`HoldCheck`), per-spot cooldown, `addCash`.
- **Crime.** `CrimeService.setupRobbable` (`:224-344`): alarm on hold start, payout on completion, wanted, evidence. Criminal reputation is no longer awarded (no `.rep` writes), `profile.rep` kept for legacy.

## 2. Cross-role hand-offs

| Hand-off | State | Evidence |
| --- | --- | --- |
| 911 -> police / fire / EMS | W: incident on the right board, toast, caller position | `DispatchService.luau:203-241`, `receives` `:47-67` |
| 911 -> tow | W via phone/V menu tow request (separate remote) | `TowService.luau:667`, `client/Phone.client.luau:295-300` |
| Responder "Request units" -> police / fire / EMS | P: linked call opens; nothing to do on arrival unless players made the scene | `DispatchService.luau:466,593-616` |
| Request units -> Public Works | **dead end**: linked PW incident has no work object and never pays, sits until expiry | `:466`; PW pays only env tasks (`PublicWorksService.luau:44`) |
| Request units -> tow | **missing**: tow not in `SERVICE_AUDIENCE`; officers use impound-by-plate instead | `:466`, `TowService.luau:1136-1148` |
| Generated collision -> police + EMS + tow | W design: per-role incidents with AI fallback | `CollisionService.luau:1-19`; seen? no, needs Studio (`:collision`) |
| Collision -> EMS when a medical case is already open | **gap**: `MedicalService.spawnAt` returns nil if any case is active, scene has no patient | `MedicalService.luau:217` |
| Fire rescue -> EMS | **dead end**: rescued victim is moved 10 studs and deleted with the fire folder; no medical case | `FireService.luau:240-285,188` |
| Fire -> police (scene) / tow (burnt car) | missing (props only) | `FireService.luau:56-66` |
| Downed player -> EMS | W: person-down call, revive | `WeaponService.luau:132-165` |
| EMS -> hospital | W seen 12-20 | `MedicalService.luau:325-337` |
| Player crash -> tow -> mechanic | S?: request to RepairBay sets `towedTo = "repair"`, mechanic gets a stored order if health < 90 | `TowService.luau:815-827`, `MechanicService.luau:844-855` |
| Police -> tow (impound) -> owner release | S?: grounds-checked order, County tow fallback, release fee at Impound | `TowService.luau:752-813,1069-1108` |
| Police -> jail | W design: book from anywhere with grounds, cuffs required; needs 2 players | `JailService.luau:224-303` |
| Criminal -> wanted -> arrest | W: robbery sets wanted, alarm subject gives grounds, booking resolves the warrant | `CrimeService.luau:333-334`, `JailService.luau:283-290` |
| Robbery -> evidence -> warrant (investigations) | S?: footage, casings, witness; warrant needs assignment + identity grant | `EvidenceService.luau:1-19`, `BoloService.luau:1-12` |
| Weather -> outages / signals / debris -> PW | S? | `PowerService`, `SignalService`, `RoadService` |
| Robbery completion -> bank deductions | missing (parked): `onRobberyCompleted` exists, nothing subscribes | `CrimeService.luau:200-202` |

## 3. Economy and vehicles

**Pay sources** (all through `DataService.addCash`, server side):
- Duty pay: $400 per 300 s active for all six agencies, $40 for Civilian (`Economy.luau:7-16`, loop `DataService.luau:700-745`). Activity = moved 4+ studs in 10 s or a `DutyPing` within 600 s (emergency) / 300 s (civilian).
- Arrest pay $100, 12/h cap, 20 min per pair (`ProgressionService.luau:207-229`). Parked decision.
- Jobs: spot $15-23 (`Economy.luau:45-50`), route base + per stud capped at 2,200 studs (`:57-63`), tow $250 / requester price (`:68,95-100`), mechanic ~$115-290 (`:106-117`), PW $60-115 per task (`:126-133`).
- Robbery $450-2,500 (`shared/Crime.luau:17-22`). Parked numbers.
- Refunds (store, plates) only after a failed save.

**Sinks:** fuel $50, self repair $250/$450, recovery $150, tow request $250/$325, impound $300, mechanic orders, dealer $3,500-35,000, packages, gear, housing, plates, fines.

**Vehicles.** One spawned vehicle per player (`owned[player]`); spawn despawns the old one (`VehicleService.luau:885`). Agency cars from the fleet desk, personal cars only at the dealership or the repair bay, job vehicles at civilian pads (`:777-841`). Despawn on leave and team change (`:1419-1427`), not on job change. Fuel and damage only on personal cars (`shared/Vehicles.luau:84-92`, `VehicleCareService`). Fuel/health survive despawn but live in a session table (`VehicleService.luau:45`, cleared on leave `:1421`), so **rejoining gives a full tank and a repaired car**.

**Persistence.** ProfileStore `PlayerData_v1`, schema v15 (`DataService.luau:19,128`): cash, owned vehicles and records (plate, citations, `impounded`, `towedTo`), jail, wanted (frozen offline), agencies/progression, home, gear, outfits, packages, mail, tutorial. Not saved: job, fuel/health, incidents, tow/repair bills in flight, keys. Banking: single `cash` ledger, phone shows it (parked split).

**Remotes.** Every `OnServerEvent`/`OnServerInvoke` checks `RateLimit` (inline or first line of its handler); AdminService uses its own 0.3 s throttle plus `isAdmin`. Types are checked in each handler read.

**Exploits found:**
1. **Route job teleport farming.** The driver's client owns the truck's physics; the server only checks "inside 22 studs, slower than 12 studs/s, for dwell seconds" (`JobService.luau:269-290`). A client that moves its truck between stops earns ~$170 per 9 s (Trucker leg cap). No minimum travel time per leg.
2. **AFK duty pay.** Any keypress every <10 min (or an exploit firing `DutyPing`) keeps $4,800/h flowing (`DataService.luau:680-683,694-697`; client `DutyPing.client.luau:14-19`). Rate limit 1 per 20 s does not stop it.
3. **Free repair and refuel by rejoining** (above). Undercuts the mechanic, tow and fuel loops.
4. **Abandoned-car tow farming (2 players).** A free Sedan left 500+ studs away for 300 s becomes a generated tow paying $250 from nowhere; generated tows do not impound or bill the owner (`TowService.luau:561-605,869-874`). Capped by MAX_VEHICLE_CALLS 4 and the 600 s recall delay; modest.
5. **Robbery + arrest collusion (3 accounts on live).** Robber gets the payout, friend gets arrest pay. Bounded by store cooldowns and pair cooldowns; depends on parked robbery/arrest numbers.
6. Crash damage is computed from server-side velocity samples of a client-owned car, so an exploiter can avoid it. Low priority.

## 4. Failure conditions

| Case | What happens | Clean? |
| --- | --- | --- |
| Disconnect, route job | state dropped (`JobService.luau:252-258`), truck despawned | yes |
| Disconnect, tow driver mid-tow | target put back, call reopened (`TowService.luau:1154-1162`) | yes |
| Disconnect, tow requester | their car despawns, call cancels "Vehicle gone", operator unpaid | yes, harsh on operator |
| Disconnect, medic mid-transport | ambulance despawns, case cancelled "Ambulance lost" (`MedicalService.luau:326-330`) | yes |
| Disconnect, mechanic | order released after ASSIGN_GRACE | S? |
| Disconnect cuffed | `LEFT_WHILE_CUFFED` 300 s jail on rejoin, not on shutdown/kick (`JailService.luau:381-394`) | yes; severity parked |
| Disconnect wanted | wanted frozen, restored on rejoin (`CrimeService.luau:442-462`) | no penalty yet: parked |
| Disconnect jailed | time saved and restored | yes |
| Death mid-job | job, vehicle and incident kept; respawn after 5 s | yes |
| Death while wanted/cuffed | wanted continues, cuffs restored on respawn, reset button blocked client side (`ResetGuard.client.luau`), server keeps state | yes |
| Death carried cash/items | cash kept (parked split); tools lost with the character | parked |
| Team change mid-job | car despawned, cuffs on the target cleared, escort stopped, job cleared (`JobService.luau:232-238`) | mostly; incident units are **not** unassigned on team change |
| **Quit Tow job mid-tow** | team unchanged so the truck stays; `complete` needs `isTow(driver)` (`TowService.luau:1005`) so the call never finishes; the target sits hidden at Y -300 until the truck despawns | **no** |
| Quit PW job | PlowTruck stays out | minor |
| Server restart | ProfileStore saves on BindToClose; incidents, fires, cases, tow calls vanish (fine); leave reason "shutdown" skips the cuff penalty | yes |

## 5. Repetitive or disconnected mechanics

- **Fire loop is thin.** One fire at a time, 480 s cooldown counted from spawn, fires never in collision scenes. A solo firefighter waits 6+ minutes between ~2 minute fires.
- **Police routine calls have no content**: drive to a neon marker, hold F, random outcome text (`PoliceCallService.luau:233-249`). Fine as filler, but it is most of solo patrol. CSHP has nothing highway-specific solo (no NPC traffic by design).
- **SBI** has no investigation work of its own, and is gated (parked).
- **OCSO** jail/transport role does not exist in code (arrest teleports).
- **Spot jobs** have no waypoint and two descriptions name towns that are not on downtown (`Jobs.luau:33-34`, "Hardenville", "Millbrook").
- **Bus route order** sorts stops by `GetFullName()`; all six are `Map/Props/BusStop`, so the order rests on unsorted tie behavior (`JobService.luau:45-49` sort, `:58-62`). Stops have no DisplayName, so the waypoint reads "BusStop" / "DropPoint".
- **Patients and wrecks spawn on freight DropPoints** (no MedicalSpot on downtown): they can block Trucker/Taxi stops.
- **Nothing calls:** `CrimeService.onRobberyCompleted` (bank deductions hook, parked), `CrimeService.clearWanted`, `DispatchService.createCall`, `JailService.jailInfo`, `VehicleService.enter/spawnFor`, `PowerService.isOut`, `WeatherService.isRaining/isSnowing`, `EquipmentService.isFlat`. Harmless except the robbery hook.
- **Notify toasts are rendered by `CuffController.client.luau:373`**, an odd owner for a global UI path; worth moving when the UI agent rebuilds notifications.
- `Police` attribute equals `lightbar`, so ambulances and engines count as police cars: any officer can drive them (`VehicleService.luau:483-494`), and they are free to recover.
- Job notices name vehicle ids ("Spawn the BoxTruck", `JobService.luau:121`).

## 6. Fix list

Owners: **backend** = `src/server` + `src/shared`; **UI** = `src/client`; **world** = map. Parked owner decisions are listed at the end and are not fix items.

### Backend pass A (one agent, P0 plus critical P1; no file in `src/client`)
| # | Pri | Fix | Files | Size |
| --- | --- | --- | --- | --- |
| A1 | P0 | Spot jobs: set `JobTarget`/`JobTargetName` to the nearest spot of the player's job that is off their cooldown; refresh after each task and on take | `server/JobService.luau` | S |
| A2 | P0 | Spot job descriptions: drop Hardenville/Millbrook (or name the downtown site); job notices use `Vehicles.byId[job.vehicle].name` | `shared/Jobs.luau`, `server/JobService.luau` | S |
| A3 | P1 | Route jobs: minimum leg time (leg distance / vehicle MaxSpeed x margin) before a stop can pay; refuse and log otherwise | `server/JobService.luau` | S |
| A4 | P1 | Bus route: sort stops by position (or an Order attribute), never pick the stop you are at | `server/JobService.luau` | S |
| A5 | P1 | Tow: if the hooker is no longer a Tow worker (job quit), `release` the call; same check in tickCall each second | `server/TowService.luau` | S |
| A6 | P1 | Persist personal car fuel/health in the vehicle record (schema v16 + migrate step), read it on spawn instead of the session table | `server/DataService.luau`, `server/VehicleService.luau` | M |
| A7 | P1 | Fire rescue hand-off: when a victim is rescued and EMS is on duty, open a medical case at the rescue spot (`MedicalService.spawnAt` with sceneId); if a case is already open, queue it or keep the victim for EMS until the fire closes | `server/FireService.luau`, `server/MedicalService.luau` | M |
| A8 | P1 | MedicalService: allow one case per scene plus one generated case (or a small cap) so collisions and fires are not starved by an open call | `server/MedicalService.luau` | M |
| A9 | P1 | Request units: drop `publicworks` from `SERVICE_AUDIENCE` (or have it spawn a real PW task at the scene); add `tow` as a request that opens a tow contract only with impound grounds | `server/DispatchService.luau`, `server/TowService.luau` | S |
| A10 | P1 | Unassign a player from their incident on team change and on job quit | `server/IncidentService.luau` | S |

### Backend pass B (after A, same agent)
| # | Pri | Fix | Files | Size |
| --- | --- | --- | --- | --- |
| B1 | P1 | Duty activity: stop counting `DutyPing` alone as active for emergency teams; require movement, a seat in a moving vehicle, an incident assignment or a server-seen action in the window (keeps stationary posts working via assignment) | `server/DataService.luau` | M |
| B2 | P1 | Generated abandoned-car tows: no pay when the owner is online and the car is a free vehicle, or charge the owner like an impound; at least log owner/operator pairs to ModerationService flags | `server/TowService.luau` | S |
| B3 | P1 | Fire generator: count cooldown from when the last fire ended; add a fire part to the collision scene (vehicle fire) so OCFD gets combined calls | `server/FireService.luau`, `server/CollisionService.luau` | M |
| B4 | P2 | Separate `Police` (law car) from `Emergency` (lights) on vehicles; canDrive and abandoned scan use the right one | `server/VehicleService.luau`, readers of `Police` (grep) | M |
| B5 | P2 | Despawn a job-locked vehicle (PlowTruck) when its job is quit | `server/VehicleService.luau` or `JobService.luau` | S |
| B6 | P2 | Medical patients prefer PoliceCallSpot/FireSpot over DropPoint until the map has MedicalSpot | `server/MedicalService.luau` | S |
| B7 | P2 | Admin test commands for solo checks: `:towcall`, `:customer`, `:policecall`, `:want name level` (Studio only) | `server/AdminService.luau` | S |

### UI (after the HUD review; no server files)
| # | Pri | Fix | Files | Size |
| --- | --- | --- | --- | --- |
| U1 | P1 | Minimap POIs for job sites (Job Center, work spot clusters by job, Repair Bay, Impound, fuel) | `client/Minimap.client.luau` | S |
| U2 | P1 | Move the Notify toast listener out of CuffController into the shared toast/HUD module | `client/CuffController.client.luau`, `client/Toast.luau` | S |
| U3 | P2 | Show the active job, current target and per-task pay in the HUD objective card for every civilian job (route, spot, tow, mechanic, PW) | `client/HUD.client.luau`, `client/Objective.luau` | M |

### World
| # | Pri | Fix | Size |
| --- | --- | --- | --- |
| W1 | P2 | DisplayName on BusStops and DropPoints; a few MedicalSpot parts off the freight stops | S |
| W2 | P2 | Confirm a civilian pad sits near the Job Center and the PW depot; job vehicles need one within 50 studs | S |

### Blocked on parked owner decisions (not fix items)
- **SBI gate** (`TeamConfig.luau:115`): SBI loop closed to new players.
- **Live map choice**: published servers still get the placeholder; every loop above is only checked on downtown.
- **Cash/bank split** and death cash loss: death keeps cash, phone bank is a view of `cash`.
- **Evasion penalties**: wanted disconnect has none, cuffed disconnect = 300 s.
- **Bank robbery numbers**: no deductions, `onRobberyCompleted` unused.
- **Arrest bonus**: $100 still paid.
- **Jurisdiction**: none in code; OCSO, CSHP and GPD loops are identical.
- **Robbery availability**: live needs 2-5 police online, so crime is not playable on a quiet server (blueprint accepts this, numbers are parked).

## 7. Studio playtest script (lead, solo unless marked)

Setup: Studio, downtown map, Game Settings > Security > Enable Studio Access to API Services (needed for persistence checks). Play solo. Admin commands go in chat with ":" (AdminChat forwards to `Remotes.AdminCommand`; everyone is admin in Studio). Use your own name as the target, e.g. `:money Player1 5000`. Do not drive state through `require()` from the command bar or MCP: that gets a separate module copy, not the running server's. Read state instead: `player:GetAttribute("Job")`, `"JobTarget"`, `"Cuffed"`, `"Downed"`, vehicle attributes `Fuel`, `Health`, `Towing`, `Patient`. `:director` shows every generator's duty count and cooldown. Filter Output for `[Main]`, `[EventDirector]`, `[TowService]`, warnings.

1. **Start-up.** Play. Expect "[Main] Ocean County server ready", no "failed to start". Jobs menu opens with no character. `:director` lists fire_random, medical_npc, police_routine, collision, tow_wreck, mechanic_customer, publicworks_maintenance.
2. **GPD patrol.** Pick GPD, accept the suggested callsign. Check loadout tools. Walk to Sgt. Mercer, take a patrol car (seated on spawn). Lights, siren, horn. Wait for a routine call (up to ~6 min; `:director` shows the countdown) or `:collision`. Respond on the board (C), drive there, hold F on the marker or stand 20 s. Expect the call resolved, no cash. After 5 active minutes: "Paycheck +$400". Stand still 11 minutes without input: "You're idle. Duty pay is paused."
3. **OCSO and CSHP.** Repeat 2 at each desk. Check the desk spawns a car on its own pad and refuses at another agency's desk.
4. **SBI.** Jobs menu shows locked. `:hours Player1 600`, `:arrests Player1 25`, `:cert Player1 academy` while on a law team, then join SBI and take the unmarked car. Record that this is admin-only for now.
5. **OCFD.** Join OCFD, take the engine. `:fire dumpster` then `:fire structure`. Extinguish small flames on foot; try a Large flame without the engine (refused), then park within ~80 studs. If a victim appears, hold E to rescue. Expect "fire out, 1 rescued", no cash, paycheck later. Note the victim is deleted (dead end A7).
6. **OCEMS.** Join OCEMS, take the ambulance. `:medical`. Assess (F), Treat (F), pull the ambulance within ~40 studs, Load, drive to the hospital. Expect "Patient handed off". Also try Release on scene. Then `:collision` with EMS on duty: patient appears unless a medical call is already open.
7. **Downed and revive.** Needs 2 players, not verifiable solo: one shoots the other (civilian), victim downed, person-down call, EMS revives within 90 s; shooter becomes wanted.
8. **Unemployed civilian.** Pick Civilian. Take the free Sedan at a civilian pad. Drive to Greenville Motors, buy a car with `:money Player1 10000` first. Refuel at a pump. Check the phone (O): bank shows cash, mail, vehicles.
9. **Trucker.** Jobs > Trucker. Marker appears. Spawn the Box Truck at a civilian pad. Drive to the marker, stop 8 s. Expect "Stop done: +$N" and a new marker at least 300 studs away. Do three stops. Repeat for Taxi (5 s) and Bus (7 s): for Bus, write down the stop order over two laps (A4).
10. **Spot jobs.** Jobs > Stocker. Note there is no marker (A1). Find Quik Mart shelves, hold F 6 s: +$15. Same spot again within 25 s: "Already done here". Repeat Construction, Farmer, Logger; note where each site is so W1/U1 can mark them.
11. **Tow, generated.** Jobs > Tow, spawn the Tow Truck. Wait ~100 s for a wreck (or `:collision`). Respond on the board, drive within ~27 studs, hold F to hook, drive to the Impound. Expect +$250 and the wreck gone. Then hook a second wreck, quit the job (Jobs > Quit) and drive to Impound: expect nothing happens (A5 bug).
12. **Tow request -> mechanic.** Needs 2 players for the player-operator version. Solo: as Civilian with a bought car, damage it (crash hard a few times, Health under 90), park it, phone > request tow. With no tow on duty, County tow comes in 90 s: expect "-$325" and the car at Greenville Auto Repair. Switch to Mechanic: a stored order appears on the board; hold F (diagnose) and G (repair) at the workstation; the order completes but pays you nothing (own car refused or owner = you). Real check: needs 2 players, not verifiable solo.
13. **Mechanic NPC.** Jobs > Mechanic. Wait ~95 s for a customer car at the bay. Diagnose F (7 s), Repair G (9 s). Expect ~$115-290.
14. **Public Works.** Jobs > Public Works. Wait ~20 s: pothole or streetlight task on the board. Accept, follow the waypoint, hold F. Expect $85-95. Then `:outage`, `:debris`, `:snow` (take the Plow Truck and drive the marked segment). `:clearweather` after.
15. **Store robbery and wanted.** As Civilian, hold Rob at a register (Studio skips the police minimum). Expect cash, wanted, a police alarm on the board. Try to join GPD: refused. Reset button disabled. Leave and rejoin: "still wanted", time frozen. Wait it out or `:unwant Player1`.
16. **Arrest and jail.** Needs 2 players, not verifiable solo: grounds, cuff, escort, seat, book with charges, $100 arrest pay once, jail cell, release, records on the MDT.
17. **Cuffed disconnect.** Needs 2 players: cuffed suspect leaves, rejoins into 300 s jail. Shutdown (stop the server) must not jail.
18. **Impound by plate.** Needs 2 players for grounds (stop or suspended registration). Solo: `:camfine Player1 50` five times on your spawned car to suspend it, then as GPD order an impound by plate from the MDT; County tow impounds it; as Civilian pay $300 at the Impound and respawn it.
19. **Role change mid-job.** Hook a tow, switch to GPD: truck gone, call reopened. Load a patient, switch to Civilian: case cancelled "Ambulance lost". Trucker with a marker, switch to OCFD and back: marker gone, new job needed.
20. **Persistence.** With API access on: note cash, buy a car, get towed to repair, get jailed (`:jail Player1 120`), leave and play again. Expect same cash, car owned, `towedTo` respawn at the bay, jail time restored. Also crash the car to 40% and rejoin: it comes back at 100% (A6 bug until fixed).
21. **Exploit spot checks.** Route teleport (A3) and DutyPing (B1) need an exploit client: not verifiable in normal Studio play; verify by code review after the fix.

## Pass A/B results (backend, 2026-12-21)

Static only: `bash scripts/check.sh` passes (rojo ok, selene ok, luau-lsp no new issues). Nothing below has been run in Studio yet. No money value, penalty, arrest bonus, jail time, robbery number, jurisdiction or SBI rule was changed. Schema is now v16. Studio setup and chat-command rules are in section 7. All commands below take your own name where a name is shown, e.g. `:want Player1 2`.

### B7 new admin commands (Studio only, refused on live servers even for admins)
`:towcall` (generated wreck tow call), `:customer` (NPC mechanic order), `:policecall` (routine police call), `:pwtask` (routine pothole/streetlight task), `:want name [1-4]`, `:crash [health]` (sets your own spawned personal car's Health, default 40), `:fuel [amount]` (your car's Fuel, default 10). Existing `:fire`, `:medical`, `:collision`, `:outage`, `:debris`, `:snow` cover the rest, so no `:firecall` was added. Files: `server/AdminService.luau`, plus tiny exports `MechanicService.spawnCustomer` and `RoadService.spawnRoutine`. Verify: run each as the matching job, expect a toast and a call on the board (C). On a published server these answer "That test command only works in Studio."

### Pass A
| # | Result | Files | Verify in Studio |
| --- | --- | --- | --- |
| A1 | done | `JobService` | Jobs > Stocker: a marker (JobTarget) appears on the nearest spot. Do one task: marker jumps to the next spot that is off cooldown. Walk away, wait 5 s: marker updates. Repeat for Construction, Farmer, Logger. Whether the client draws the marker for spot jobs is the UI agent's side: check `player:GetAttribute("JobTarget")` if no marker shows. |
| A2 | done | `shared/Jobs.luau`, `JobService` | Farmer and Logger descriptions no longer name Hardenville or Millbrook. Take Trucker: notice says "Spawn the Forge Workline", Tow says "Granite Rollback". |
| A3 | done | `JobService` | Needs an exploit client to hit it. Minimum leg time = (leg studs minus 22) / (vehicle MaxSpeed x 1.5). Too fast: no pay, "That stop didn't count", logged to the ModerationService interaction log, then the route moves on. No punishment. Normal driving still pays: do 3 Trucker stops, expect pay each. |
| A4 | done | `JobService` | Bus stops sort by an optional `Order` attribute, then X, then Z (no Order attributes exist on the map yet, so it is west to east). First stop is the nearest stop you are not standing at; the next target is never within 40 studs of where you are. Take Bus, ride two laps, write down the order: it must repeat. |
| A5 | done | `TowService` | Hook a wreck, Jobs > Quit. Within 1 s: "You're no longer a tow operator", target returns to where it was, call reopens on the board. Same with a team switch to GPD. |
| A6 | done | `DataService` (v16), `VehicleService` | `:crash 40` then `:fuel 20` in your Sedan, leave and rejoin, spawn the Sedan: Health 40 and Fuel 20 (before this it was 100/100). Existing saves migrate to 100/100. Also try spawning at the repair bay and with the mechanic repair (health returns to 100). |
| A7 | done | `FireService` | Join OCFD with a second account on OCEMS (or `:team Player2 OCEMS` on a second client). `:fire structure` until a victim appears, rescue with E. Expect a medical call at the victim ("fire rescue, smoke inhalation") even if another medical call is open. No EMS on duty: victim behaves as before. |
| A8 | done | `MedicalService` | `:medical` then `:collision` with EMS on duty: collision still gets its patient. Up to 3 open cases: one standalone plus one per scene. |
| A9 | done | `DispatchService`, `TowService` | `publicworks` is no longer a Request Units service ("That service can't be requested from here"; the UI button should be removed by the UI agent). `tow` request works for law only: attach to a call, request units tow; it opens an impound contract only for a nearby vehicle with grounds (suspended registration, abandoned 300 s, health 0), otherwise "No vehicle at the scene has grounds". Try `:camfine Player1 50` x5 to suspend your car, then request tow from an attached call near it. |
| A10 | done | `IncidentService` | Take any call, switch team or quit/change job: unit status goes back to available and you vanish from the call's units. |

### Pass B
| # | Result | Files | Verify in Studio |
| --- | --- | --- | --- |
| B1 | done | `DataService` | Emergency teams: a DutyPing no longer counts as active. Active = moved (driving included), assigned to an incident, or a server-seen action (`DataService.noteDutyAction`, API added but only incident assignment is wired; services can call it for other legit stationary posts). Civilians unchanged. Verify: GPD, stand still 11 minutes with no incident: "You're idle". Then attach to a call and stand still: pay keeps ticking. Parked-in-a-car with no call also pauses (flag if the lead wants desk or station posts to count). |
| B2 | done | `TowService` | Generated abandoned-car tow with the owner online and the free Sedan: delivery completes and impounds, no pay, driver toast "No fee: the owner is online and this is a free starter car", logged with the owner. Bought cars still pay. Needs 2 players (owner online). Wrecks and officer/request tows are untouched. |
| B3 | partly | `FireService`, `CollisionService` | Done: collisions get a vehicle fire beside the wreck 60% of the time when OCFD is on duty (`:collision` always, no AI fallback for it), and the generator waits `FIRE_REST` = 90 s after a fire ENDS before the next one. Not done as written: the cooldown is NOT counted only from the end of the last fire. That would lengthen the wait between fires (480 s plus fire time) and make the thin solo OCFD loop worse. Decision for the lead if the literal reading is wanted. Verify: OCFD on duty, `:collision` shows a fire call plus police, EMS, tow parts. |
| B4 | skipped | - | Per instructions. |
| B5 | done | `VehicleService` | Public Works, take the Plow Truck at the depot, Jobs > Quit: the truck despawns. |
| B6 | done | `MedicalService` | `:medical` several times: patients appear at police call and fire spots first, never on DropPoints/BusStops while those exist. |

### Risks for QA
- Duty-pay change (B1) is the biggest behavior change: any emergency player sitting parked without a call now stops earning. By design, but watch for complaints.
- A6 persists fuel/health: a car saved at Fuel 0 or Health 0 comes back that way (needs a pump, recovery, tow to repair, or a mechanic). A broke player with an empty Sedan can still afford the $50 fuel from the starting cash and $40 civilian pay, but test it.
- A10 listens to every Team and Job attribute change; check a civilian taking a job right after a team change does not drop a call they should keep.
- B3 fire in collision scenes uses `startFire` with an offset 18 studs from the PoliceCallSpot: check it does not land inside a building or on the scene marker.

## Fix round C results (backend, 2026-12-21)

Static only: `bash scripts/check.sh` passes (rojo ok, selene ok, luau-lsp no new issues). Not run in Studio. No money value, fee, penalty, jail time, arrest bonus, robbery number, jurisdiction or SBI rule changed. No schema change.

| # | Result | Files | Verify in Studio |
| --- | --- | --- | --- |
| C1 route teleport | done | `JobService` | MaxSpeed is studs/s (the client turns wheels at MaxSpeed / wheel radius). A 0.5 s server sampler of the player's root (moves with the vehicle) voids the leg on a jump over max(maxSpeed x 0.5 x 2, 60) studs: logged, and the next stop pays nothing with "Stop not counted." Min-leg-time check stays as layer two. Vehicle Recovery and flip set `GraceUntil` on the car, which the sampler skips; respawn clears the sample. Trucker, accept a stop, then from the command bar move the Box Truck 800 studs (server-side `PivotTo`, no GraceUntil): expect no pay. Normal driving and a Recovery mid-leg still pay. `routeFrom` was not touched (recovery doesn't alter it). |
| C2 wrecked car loop | done | `VehicleService`, `TowService` | Normal spawn floors saved Health at 1 (Limp, not Disabled). `VehicleService.impound` (impound delivery, repair-bay tows) floors Health at 35. Impound release floors record Health 35 and Fuel 10 (`applyImpoundFloor`). `abandonedOrWrecked` ignores Health 0 for 120 s after spawn (`SpawnedAt` attribute) and while the online owner is within 40 studs. Test: `:crash 0`, wait, get impounded, pay the release: car comes back drivable. |
| C3 MDT tow | done | `TowService` | MDT request now accepts only wrecked or suspended-registration cars, never "abandoned", skips cars whose online owner is within 60 studs, and logs the plate and owner. Officer-ordered impound (non-MDT) keeps abandoned grounds. |
| C4 duty activity | done | `DataService`, `CuffService`, `TrafficStopService`, `MedicalService`, `FireService` | `noteDutyAction` is module level. Called on cuff, stop start, citation, medical assess/treat/load, extinguish and rescue. Emergency staff are active if moved > 4 studs, assigned to an incident, a duty action within the window, or a DutyPing corroborated by sitting in an agency vehicle of their team, or a `FleetDesk` within 120 studs. Test: GPD standing at a desk 11 min: stays paid. Standing in the open: "You're idle". |
| C5 collision fire | done | `FireService`, `CollisionService` | The first extinguished flame assigns the firefighter to the fire incident if they have none. `FireService.recentlyFought(id, 60)` stops the unclaimed cancel. Test: `:collision` with OCFD, fight the fire for 5+ min: not cancelled. |
| C6 abandoned-tow alt farming | done | `TowService` | One paid generated abandoned-car tow per car owner id per hour, then the tow still impounds but pays $0 with "No contract pay for this car right now", logged. Needs 2 players. |
| C7 agency/job vehicle condition | done | `VehicleService` | Session-only map (player, vehicleId) keeps Fuel/Health for record-less cars and restores on respawn this session. Test: `:fuel 20`, store the patrol car, respawn: Fuel 20. |
| C8 Admin double message | done | `AdminService` | Studio-only commands are checked up front: live servers get one "only works in Studio" message. |
| C9 rescue sceneId | done | `FireService` | The fire's own scene id is passed to the medical case when present. |
| C10 `:fire structure victim` | done | `FireService`, `AdminService` | Studio only; forces a trapped victim on a structure fire. On live servers: "only works in Studio". |

For QA to re-check: C2 floors apply to every `VehicleService.impound` caller (county tow, repair requests); C4 corroboration uses `Police` (lightbar) cars whose `teams` include the player's team; `FleetDesk` tags exist only if FleetService built them.
