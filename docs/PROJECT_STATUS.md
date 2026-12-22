# Project status

> Lighting pass is done and committed locally: built, one independent QA round, then fixes checked by the lead on fresh builds. No second QA round. Open items (phone test, second player, audio by ear, wet-road headlights, materials other than asphalt) are in `docs/LIGHTING_STANDARDS.md`.

Updated: 2026-12-21

## Checkpoint: alpha milestone (read this first)
Goal: every playable team's loop works well enough for a closed alpha. Follow the BASE GAME PLAN at the top of `TASKS.md`.

**Commits**
- d0fef13 HUD v2: square minimap via ViewportFrame, dial dashboard, icon controls, context-only Tag and Stop.
- f4c6939 HUD rough spots, shared panel style, loop audit (`docs/LOOP_AUDIT.md`).
- 336df5a Loop fixes pass A/B: spot job markers, tow quit release, saved fuel and health (schema v16), fire victims to EMS, request units, duty activity, Studio test commands.
- 324e303 Fix round C: route teleport sampler, wrecked-car health floors, MDT tow limits and Tow button, duty activity corroboration, scene fire timer, abandoned-tow cap (1 per owner per hour), job vehicle condition, admin fixes.

**Studio-verified, solo (2026-12-21):** stocker, construction, farmer, logger, taxi and bus markers. Trucker pay and teleport refusal ($0 when teleported, +$107 on a normal stop). Tow wreck to impound +$250. Mechanic NPC +$195. Public Works pothole +$95. GPD routine call clears after respond plus 20 s on scene. Civilian duty pay +$40. Fire structure rescue on E. Team change mid-job clears the job and truck. Phone driving HUD. Server start clean.

**Studio-verified, solo (2026-12-20):** clean server start, GPD join, fleet officer, emergency lights, EMS to hospital, dumpster fire, store robbery sets wanted, wanted blocks going on duty.

**Not verified yet:**
- Anything that needs two players: arrest, jail, cuffed disconnect, fire victim to EMS hand-off, player tow to mechanic, tow cap, downed and revive.
- Persistence across rejoin (needs Studio API access on a published place).
- A6 save of fuel and health.

**Parked owner decisions (not to be built until Kendrick says so):** cash and bank split, evasion penalties, bank robbery numbers, arrest bonus, jurisdiction, SBI gate, live map choice. Kendrick said not now, which is not a yes to any suggested values.

**Next, in order:**
1. UI polish: phone label truncation, bus stop label.
2. Two-player test session (cuff, escort, arrest, jail, fire to EMS hand-off, tow to mechanic, downed and revive).
3. Persistence test on a published place (cash, car, jail time, fuel and health).
4. Closed alpha checklist.

Vehicle and uniform work below is deferred by the base game directive. Vehicle catalog and cosmetic work stay frozen until the loops pass.

## Deferred: vehicle and uniform order from 2026-12-20, 6:35 AM
1. **GPD holster.** Rebuild it as a Safariland style duty holster (6360 type: hood, thumb release, molded shell, belt drop) with a Glock 17 shape pistol. Right side of the belt, grip back. Compare the mag and cuff holders with Zero9 ("09") and Rhino holsters. Look at real photos first: image search in the browser pane works, wait longer than 6 seconds for the pictures to load. Reference photos stay out of the repo, no brand names on the model. Code: `build_holster`, `gun_shape`, `shell_shape` and `build_belt` in `tools/blender/uniforms/gear_parts.py`. Rules: `docs/UNIFORMS.md`. Send Kendrick pictures.
2. **CSHP Mustang**, before the Tahoe. Not started, no name yet.
3. **CSHP Tahoe**: `docs/previews/sentinel/REVIEW.md`.

Replaced by the base game push above.

## Handoff 2026-12-20, 4:35 AM (read this first)
- **Durango (Danton Mesa): finished up to the upload.** CSHP_SUV uses it. Seen in Studio Edit, marked and unmarked, day and night with lamps forced on. Not uploaded, not driven, so players still get the code-built car. Packages on it: Regular, Unmarked, Slicktop (`printed = true` hides the lettering ones until they get their own sheets).
- **Taurus (Forge Regent): finished up to the upload.** GPD_Sedan is back, now with this model. Seen in Studio Edit by day, marked and unmarked. Not checked: night in Studio, seat and head height in a real seat, driving. Small flaws: thin door-edge line across the navy band, no unit number, slight highlight kinks.
- **Tahoe (Calder Sentinel) for CSHP, in progress:** bare body built and committed (`tools/blender/calder_sentinel_v2.py`), but it did not pass review yet. Fix list and next steps: `docs/previews/sentinel/REVIEW.md`. Agent aa652b1dc6bec7aef can be resumed for it. Paused at 92% of the 5-hour limit (5:30 AM, resets 7:50 AM). Then the Mustang (Kendrick asked for it again 2026-12-20). GPD uniform fourth version is done in Blender and waits for Kendrick's look: `docs/UNIFORMS.md`.
- **Uniforms:** GPD officer done. The other five wait for Kendrick's okay on it.
- **Blocked on Kendrick:** asset read and write in Studio's MCP permissions (Taurus, Durango, Striker, ambulance uploads), a yes on ambient audio, the uniform look and clothing uploads.

## Handoff 2026-12-19, 11 PM
- **Uniforms (Kendrick's newest request):** GPD officer done and seen in Studio Edit, standing, running and sitting. Not in the game: needs uploads. Notes in `docs/UNIFORMS.md`. The other five wait for Kendrick's okay on this one.
- **Durango, NEXT:** gate D is built (police gear, cabin, CSHP paint, export). Follow the four steps at the bottom of `docs/DURANGO_REVISION.md`, starting with the council. Taurus after that.
- **Cars can't be put away** (Kendrick). Personal cars only at Greenville Motors. Tested solo. Traffic stop locks need two players.
- **Also done:** downtown shade variation, window lights on the glass (both seen in Studio), traffic stop reason text closed, Berkeley list in TASKS corrected.
- **Blocked on Kendrick:** asset read and write in Studio's MCP permissions, a yes on ambient audio.
- Paused at 80% of the 5-hour limit. Resets 2:40 AM Eastern Dec 20. A restart is set for 2:53 AM while the app stays open.

## Handoff 2026-12-19, early afternoon
- **Next:** Durango gate C. Brief is at the bottom of `docs/DURANGO_REVISION.md`. Gates A and B passed. Taurus waits for the Durango.
- **Committed and looked at in Studio:** fleet menu with the real car, trees and flags, fountain mist, quiet button bar. Plate rules tested on Studio memory only.
- **Not tested:** plates on the real DataStore, moving cuffs with two players, phones, rain sway and car gusts, placeholder map shading.
- **Blocked on Kendrick:** asset read and write in Studio's MCP permissions (Striker and ambulance uploads), a yes on ambient audio.
- **Tell Kendrick if they haven't seen it:** an agent force-closed their Blender at 11:41. Copy of the autosave: `refs/recovered-blender-2026-12-19/`. It matches `tools/blender/map/greenville.blend` in objects, positions and point counts.
- Paused at 79% of the 5-hour limit. It resets at 4:20 PM Eastern.

## Handoff 2026-12-19
- **Sheriff Striker, textured:** look approved by Kendrick, committed. Seen in Studio Edit by day and night. The last crest, tire and text tweak was seen in Blender only. Not driven.
- **Uploads are blocked** until Kendrick turns on asset read/write in Studio (Assistant settings, MCP Permissions). Waiting: ambulance, Striker. Check that the uploaded Striker keeps its SurfaceAppearance textures and cutouts.
- **FIRST: Durango revision.** Kendrick rejected the body on 2026-12-19. Follow `docs/DURANGO_REVISION.md` (the brief, the diagnosis, the new method and its gates). No livery, textures or Taurus until gate C passes.
- **Overnight wave:** see `docs/SWARM.md`.
- **Next:** Taurus (Forge Regent Interceptor) for GPD, then Tahoe and Mustang for CSHP, then textures on the ambulance, fire engine and Vanguard. Fleet list is in DESIGN_DECISIONS.
- **Lighting:** shadows and sky light are on. Only the sheriff's office was checked.

## Handoff (2026-12-18, weekly usage at 95%)
**Done since 12-15, committed, not in the game yet:**
- Ambulance livery redone from Kendrick's photo: black box, county blue cab and lower band, ghosted star of life, OCEAN COUNTY / EMS with a heartbeat line, crest on the cab doors. Kendrick: "Perfect".
- Sheriff sedan is now the Danton Striker: navy with white doors, gold door outline, OCEAN COUNTY / SHERIFF with a gold star holding the county crest, roof unit number, gold SHERIFF on the back. Crest only on vehicles with `crest = true`, never GPD.
- Pictures: `docs/previews/medix_black_blue_*`, `ocso_striker_*`.

**Blocked:** uploading the new ambulance and Striker meshes. Studio refused with "Scope asset:read has not been granted". Kendrick has to turn on asset read and write in Studio (Assistant settings, MCP Permissions). Until then the game loads the old meshes with the new colors, so the ambulance and sheriff car look wrong in play. After upload: new ids in `src/server/VehicleAssets.luau` and `assets/vehicles/uploaded.json`, then a solo play check.

**Kendrick's feedback (12-18):** vehicles still look fake: too clean and polished, bald tires, lettering looks pasted on. He wants them to look like real vehicles. Plan in `docs/VEHICLE_REALISM.md`. That's the next task.

**Tested:** Studio stage only (Edit mode) for both new looks. Not play tested in a server.

## Fleet officers, vehicle names, county ambulance (2026-12-14, evening)
Kendrick asked for all three. In `src/` and solo play tested.
- **Fleet officers** (`FleetService.luau`): one standing NPC per agency at its station. E or click opens the Spawn tab. The server only hands out agency vehicles within 22 studs of your own officer. The vehicle comes out on that station's first free pad and you're put in the driver's seat. Pads keep Select Weapons. Civilian pads, home pads, job vehicles and the repair bay work as before.
- **Where they stand:** GPD patrol garage, sheriff front desk, highway patrol front desk, fire station front desk, hospital front desk, SBI outside by its pad (no interior yet).
- **Names:** every vehicle is agency + make and model with its role under it. Ids didn't change, so saves are fine. Liveries have agency names (`LIVERY_NAMES` in `VehiclePackages`).
- **Ocean County crest** (2026-12-15, Kendrick picked it): ring with OCEAN COUNTY on top and CAROLINA STATE upright on the bottom, sun over waves inside. On the ambulance now, seen up close in play. Fire engine and sheriff cars still to get it, along with county buildings and uniforms.
- **Ambulance:** ocean blue (0, 98, 155), the county crest with OCEAN COUNTY EMERGENCY MEDICAL SERVICES on both sides and the rear doors. Drawn in code, no new upload. `docs/previews/medix_county_blue.jpg`.
- **Tested:** spawn and seat at GPD, OCSO, CSHP, OCFD, OCEMS. Refused away from the desk and at another agency's desk. A blocked pad sends the car to the next one. Civilian pad spawn unchanged.
- **Not tested:** SBI (locked behind hours and arrests for the test account), clicking instead of E, the repair bay, home pads, all pads full, two players.
- **Open:** EMS uniforms and the EMS team color are still orange. The fire engine and sheriff cars have no county name or seal yet. The dealer preview still shows the blocky stand-in. Uniform hats looked odd on the default head the officers use, so they wear short sleeves with no hat; check hats on real avatars.

## Wake-up briefing for Kendrick (2026-12-14, 1:40pm ET)
**Done:** the police sedan, fire engine and ambulance are modeled from real photos, uploaded to your account and drive in the game. Pictures: `docs/previews/striker_*`, `guardian_*`, `medix_*`. Nothing was published or pushed.

Answered by Kendrick: headlights good, Tahoe and Silverado next, ambulance must be county blue with county branding (done, see above).

**Known flaws:** the driver's forearm pokes through the sedan door, the dealer preview still shows the old blocky sedan, highway patrol has no silver upper half, rear amber lamps on the trucks don't blink.

**Not tested:** siren, passengers and two players on the new vehicles, the trucks at night.

**Next task:** put the finished Forge Vanguard patrol SUV (approved "fine for now") through the same check, upload and play test. It needs a .glb, `NEEDED` part names and a `STYLES` entry first.

**Usage:** 83% of the week at 1:35pm, resets Saturday 2am ET. Pause around 88% so there's some left.

## Emergency vehicles redo (started 2026-12-14 about 8:15am ET, three done)
Kendrick asked for the emergency vehicles to be modeled from real reference photos with several check passes: Charger-class for police, a fire engine for FD, an ambulance for EMS, then the rest. Finished models get uploaded without asking.
- **Photos:** all five sets done in `refs/` (charger, pumper, ambulance, tahoe, silverado), each with an INDEX.md of dimensions, best angles and notes. Photos stay out of git.
- **Check tool:** `tools/blender/photo_check.py` lines a render up with a photo.
- **Danton Striker sedan: done, uploaded and in the game** (asset 124691886667035, ids in `assets/vehicles/uploaded.json`, never upload again unless the .glb changes). 32,708 triangles with one wheel. Used by GPD_Sedan (white), CSHP_Interceptor (black) and SBI_Unmarked (grey). Build `tools/blender/danton_striker.py`, export `export_striker.py`, pictures `docs/previews/striker_*`.
  - Solo play tested 2026-12-14 (GPD only): loads at server start, spawns on the pad, sits on the ground, drives, reverses, steers, headlights, rear and full light modes, plate, door text. The black highway patrol car was spawned and lit in play (not driven); the grey SBI one was only seen in Edit mode.
  - Kendrick rejected the first headlights; the rebuilt ones wait on their opinion. No silver upper half for highway patrol yet (slick only). The driver's forearm pokes a little through the door.
- **Keystone Guardian fire engine: done, uploaded and in the game** (asset 82564576375231). 47,688 triangles with all wheels. Solo play tested as OCFD 2026-12-14: loads, spawns on the pad, drives about 150 studs, steers, stays upright, full light mode, plate, FIRE RESCUE text. Not checked: rear-only lights, siren, passengers, night. Plate position fixed and seen in a fresh build. `docs/previews/guardian_*`.
- **Lamp covers:** Roblox's Glass material hides see-through parts behind it, so flashing lamps need plastic covers. Trucks use `lampClear` in `STYLES`. The lightbar cover is plastic on every vehicle now (only seen on the fire engine).
- **Forge Medix ambulance: done, uploaded and in the game** (asset 111602825867933). 44,937 triangles with all wheels. Solo play tested as OCEMS 2026-12-14: spawns, drives, turns at speed, full light mode flashes, plate, AMBULANCE text, driver fits the cab. Not checked: siren, passengers, night. Rear amber lenses don't blink. `docs/previews/medix_*`.
- **Truck lights:** `dash` in `STYLES` places the dash light bars; trucks skip the code-built window lights (they floated outside the cab). Front turn lamps on trucks are amber (part attribute `Amber`), cars keep clear ones. Emergency glow is 0.2 now, seen on the fire engine in daylight only.
- **Next models:** Tahoe (`calder_sentinel`) and Silverado (`calder_ridgeback`), photos are in `refs/`. Each costs roughly 4 to 5% of the weekly limit.
- **Loader:** `src/server/VehicleAssets.luau` downloads uploaded vehicles into `ServerStorage.VehicleModels` at server start. New model: upload, add the id there and in `uploaded.json`, add a `STYLES` entry in `VehicleDressing`.
- **Look before uploading:** `node tools/studio/vehicle_preview.js <temp> <id>`, rojo build that folder, then `VehicleStage.show` in Edit mode. Caught dashed seams, blue trim and white windows on the sedan.
- **Studio pictures fail while the screen is off** (3 minute timeout): wake the display first.
- After each one passes: upload, import into the game through `VehicleDressing`, look at it beside a player, drive it.

## GPD rooms rebuild (2026-12-14)
Kendrick said the police station rooms were low poly. The lobby they approved and detailed furniture are now in the game, in all six interiors.

**In the game, uploaded with Kendrick's yes** (ids in `assets/map/blocks/gpd_assets.json`, never upload these again):
- The approved GPD lobby, refit around the station's working doors.
- Desks, chairs, filing cabinets, lockers, shelves, benches, vending machines, boards, carpet and tiled ceilings (`tools/blender/props/police_set.py`).
- Two of those went up twice. The first furniture file had smudged shading, and the first lobby had solid walls where the side doors are. The old ones are unused but still on the account.

**How it works:** `PropMeshes.luau` loads the models at server start and puts each one over its plain stand-in. The stand-in turns see-through and keeps the collision and seats. If a model doesn't load, the plain piece stays. Steps to add a set: MAP_MODELS.md, "Furniture and the GPD lobby".

**Play tested solo in Studio:** lobby, lockers, briefing, patrol office, sergeant, break room, hall and evidence looked at beside a player. Walked through all four lobby doors. Sat in lobby, briefing, office and break room seats.

- The second set, 15 pieces (`police_set2.py`, asset 105141756752581): gun rack, evidence table, radio charger, booking desk, height chart, interview table, cell bunk and toilet, tables, podium, sofa, kitchen, workbench, tool chest, extinguisher. Armory, booking, break room and garage looked at in play. Interview room and inside the cells were only seen in an Edit mode preview. 371 of 492 pieces now have a model.

**Upload rule changed (Kendrick, 2026-12-14):** finished models go up without asking. Details in `ART_RULES.md`.

**Not done:**
- The new furniture in the other five buildings hasn't been looked at in play.
- Walls are plain plaster, doors, window frames and cell bars are plain parts.
- Still plain: hospital gear, beds, dayroom tables, sinks and showers, gym, turnout racks, wall screens, the other buildings' front desks.
- The vending machine is 17,820 triangles, trim it.
- In Studio the console can say "Failed to upload TexturePack ... Rate limit exceeded" when many textured models load at once. Studio bundles textures on its own, and everything still showed up. Check textures on a published test server before relying on it.
- The console says "asset 203785492 type does not match". Source not found, nothing looks broken.

## Wake-up briefing, overnight build (2026-12-14)
All 8 systems from `Feature Spec v1.txt` are in the game, and six buildings have real rooms with working doors. Everything is committed locally. Nothing was pushed or published, and no live data was touched. The only uploads are the GPD ones above.

### What got built
- **Dispatch, MDT, radio (systems 2 to 4):** new MDT with Queries, Map, Bolos and Active Units. A 911 call reached an officer's screen in 66 ms in my test. Four radio channels, mic on N, so 911 moved to the ; key. Round minimap bottom left.
- **Arrests and less-lethal (5):** arrest anywhere with grounds, taser, baton, surrender.
- **Dealer (6):** browse, buy and spawn with packages (Regular, Unmarked, Ghost, Supervisor) and light options. V opens it.
- **Store and armory (7):** guns, cones, flares, radar, shields, spike strips. F at an armory counter.
- **Clothing locker (8):** 66 outfits with hats, vests, badges and belts. Clothing textures are drawn but not uploaded, so uniforms are solid colors plus gear for now.
- **Interiors:** GPD HQ, sheriff's office, a new Detention Center, hospital, highway patrol post, Fire Station 1. 90 rooms, 105 doors, furnished. Ground floors only.
- **Doors:** open by themselves if your team is allowed, stay shut if not, and anyone can always walk out. Cell doors need a key press from an officer.

### Decisions I made (reasons in `DESIGN_DECISIONS.md`)
Radio took N, booking zones are gone, furniture is stand-in parts until the detailed props are uploaded, doors open by proximity.

### Really tested in Studio, one player
Joining every agency and spawning a vehicle for each, firing and reloading the pistol, a spike strip flattening a car, a 911 call arriving, the MDT, buying and refusing items, how every tool sits in the hand, GPD outfits on a body, the dealer, spawning a sedan and an SUV, driving at top speed with a hard turn (held 60 fps on this PC), police doors (7 cases), and a walk through rooms in all six buildings.

### Bug worth knowing about
Several scripts remembered objects in weak tables, and Roblox was dropping those entries while the objects were still in the game. One click could send two shots, and doors and streetlights could lose their saved state. All of them now use `Shared/InstanceMap`, and there's a rule for it in `CLAUDE.md`.

### Still broken, half done or not tested
- **Two-player things, none tested:** voice, cuffing, tasing, arrest, jail cells, slowing someone with a taser, sharing a call. Voice has to pass a Team Test before any publish.
- Not tried: guns other than the pistol, cones and flares, radar, the cell door prompt, outfits saving after a respawn, phone screen sizes.
- **Cars are still code-built stand-ins.** They sit better now, but they aren't the look you want. Two detailed models (Danton Striker sedan, Forge Medix ambulance) were started and paused to save usage.
- **Furniture:** see the GPD section above.
- No upper floors. Other shops are still closed shells.

### Needs your yes
Uploads, all listed in `UPLOAD_QUEUE.md`: 85 clothing textures.

### Where the night stands
At about 3:15am ET the 5-hour usage window was at 87%, so I paused the big work until it resets at 7:20am ET. After that: the sedan and ambulance models, then phone screen checks.

### What I'd do next
1. Team Test with a second account: cuff, tase, arrest, jail, radio voice.
2. Say yes or no to the clothing textures. That's the biggest visual jump for the least work.
3. Finish the sedan and ambulance models, then props, then more buildings.

## State
- Berkeley County feature set (Kendrick's Dec 13 spec, 8 systems, order and status in `TASKS.md`). **System 1 is in:** Jobs menu (M) with live slot counts, 4-digit callsigns unique across the server, SBI locked until its requirements are met (the menu shows which ones are), and arrest pay ($100, same pair once per 20 min, 12 an hour) that also counts toward unlocks. Save schema v13 (`arrestCredits`). SWAT, SERT and ERT are outfits within GPD, OCSO and CSHP, not teams; their unlock rules wait in `TeamConfig.units` for the Clothing Locker. Play tested solo in Studio on PC and phone sizes. Owed: two real players booking, callsign clash, full slots (R71, R72).
- Admin chat used to drop most commands typed in chat (only 12 were forwarded). All of them go through now.
- All systems from before the blueprint still in place (teams, cuffs, jail, tickets, jobs, robbery, guns/downed/revive, dispatch, fire, vehicles, admin, placeholder map).
- Foundation security pass done: rate limits on every remote, reward-farming fixes, AFK paychecks, 20s spawn cooldown.
- Save data v2 done: jail time and wanted status save in the profile and survive rejoining.
- Incident system: every 911 call, robbery alarm, fire, person down and panic is an incident with a ref (OC-0001), priority 1-3, status and units. Fires close their incident when put out, revives close the person-down call, booking a robber closes their robbery. `onResolved` and `claimReward` are ready for XP.
- Radio: 7 channels, typed messages (filtered) and presets that set unit status. P1 incidents go out countywide. R key or action-bar button.
- Progression (addendum, Council): ranks by duty minutes per agency. Rung 2 = academy + 1h, rung 3 = field training (4 checkpoints, radio status, 3 calls) + 5h, appointed rungs eligible at 15-200h. 50% cross-agency credit, 6h/day cap. Service stats (arrests, citations, calls, treatments, fires, rescues, stops) recorded, never rewarded. Save schema v7.
- Academy: 8-question quiz per agency, 80% to pass, grants the academy cert.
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
- Fire categories and rescue: brush, vehicle, structure, dumpster. One at a time every 8 min while OCFD is on. Fires spread if ignored. Big structure fires need the engine within 60 studs. Trapped victim rescue (no cash). Admin `:fire [category]`.
- Tow job: Tow Operator job and Tow Truck. Wreck calls every 4 min, abandoned civilian cars become calls. Hook with F, drop at the impound lot for $250 (civilian job pay). Agency cars never towed.
- Moderation: Report button (player, category, note). Reports go to admins with a damage snapshot, plus damage and money logs and flags for unprovoked downs and money spikes. Never auto-punishes. Admin `:reports`, `:dmg`, `:flags`, `:money`.
- Pay (addendum 5): emergency services paid $400 per 5 min of active duty only. Arrests pay again since 2026-12-13; still no call, revive, medical or fire money. Activity = movement, any action, or input heartbeat (10 min window).
- Event director: one scheduler for generated work (medical, fire, tow wrecks, police routine calls). Player calls go first; `:director` shows state. Board tags each call 911 / AUTO / OFFICER / SERVICE.
- Hidden suspect state (addendum 6-7): wanted, jail reason, crime title and progress live server-side and go only to their owner (PrivateStatus). MDT person lookups need grounds (stop, cuff, booking). Vehicle ownership, pursuit tags and escorts are no longer replicated. No overhead WANTED tags.
- Money sinks: personal cars use fuel ($50 refill at gas pumps), hard crashes damage the car (limp mode, wrecked), repairs $100/$300 at the Repair Bay, stuck car recovery $150 (free for agency cars). Agency and job vehicles skip fuel.
- Patrol SUV redo (2026-12-13): Forge Vanguard rebuilt in Blender from real photos, 39,688 tris, Kendrick OK'd the look for now. Exported with separate lights, not imported or tested in Roblox. Other vehicles wait on Kendrick.
- Vehicle controls (2026-12-13, static only): signals, hazards, headlights with auto, brake and reverse lights, handbrake (Space), hold F to get out, round dashboard, rear-only and all light modes, scene lights, LED patterns. Original sounds made in `assets/audio` but not uploaded, so everything is still silent. Tests R54-R63.
- First vehicle batch (b02554e, 2af7aa2), **look rejected by Kendrick, placeholders only**: 21 original Blender models (`tools/blender`, outputs in `assets/vehicles`), `VehicleDressing.luau` dresses cars from `ServerStorage.VehicleModels.<id>` and falls back to box cars when missing. Agency liveries, GPD_Truck and OCSO_Truck. Details in `docs/VEHICLE_MODELS.md`.
- Map layout (2026-12-13): county and downtown drawings in `docs/map`, data in `tools/map/layout.js` and `downtown.js`, redraw with `node tools/map/draw.js`. Kendrick's own maps are in `refs/county-map-kendrick-*.png` (v2 is the current one, still subject to change).
- Downtown Greenville (2026-12-13, partly tested in Studio: loads clean, GPD spawn and SUV work, autopilot drove every street, bridge and driveway; see R64-R70 for what's owed): generated by `node tools/map/build_downtown.js` into `assets/map/downtown.model.json` (8,139 parts), which Rojo puts in `ServerStorage.Maps.Downtown`. `DowntownMap.luau` loads it and adds spawns, housing plots and river water. `MapConfig.luau` picks the map: Studio play tests get downtown, published servers stay on the old map, and a failed load falls back to the old map. Everything outside the 16 blocks (hospital, dealership, repair, fuel, OCSO, jail, CSHP, public works) is a stand-in until its district gets built. No highways or outer towns on this map yet. Preview without Studio: pass a json path to the build script, then `blender -b --factory-startup --python tools/map/preview.py -- <json> <outdir>`.
- Mesh downtown (2026-12-13): **in the game** (Studio play tests only, published servers still get the old map). 45 buildings, 12 blocks, 776,368 tris, 418 meshes. Uploaded to crazy_hair6578, ids in `assets/map/blocks/assets.json`. `MeshBlocks.luau` loads each block at server start, swaps out the Part buildings and keeps them if a block fails. Play tested: 12 of 12 blocks load, all 418 meshes within 0.002 studs, walls solid, power tags kept. Owed: the old buildings staying when a block fails to load, a published server, frame rate on a phone. GPD HQ, the town square, the outer lots and the south bank are still Parts.
- Scale x1.33 (2026-12-13, Kendrick's call, judged beside a player): buildings, blocks, sidewalks, lots, houses and vehicles are 4/3 bigger, road widths and speeds unchanged. Map: `S` in `tools/map/build_downtown.js` (also `PLOT_SCALE` and the river in `DowntownMap.luau`). Vehicles: `SCALE` in `Vehicles.luau`. Tested in Studio: downtown loads, river water and 12 houses in place, code-built GPD SUV spawns, drives straight, reaches its 110 cap, brakes and turns. Owed: the other vehicles, mesh vehicles under the new scale, rear seats and head room, towing, repair bay, ambulance loading, the full autopilot route, the old placeholder map with bigger cars.
- GPD HQ interior (2026-12-13, uncommitted, not in the game): the box-built version (`tools/map/gpd_interior.js`, facade changes in `downtown_places.js`) was **rejected on looks**, keep it as a floor plan only. **Front desk approved by Kendrick, it sets the standard for the whole station.** Lobby built around it to the same standard (`tools/blender/props/lobby.py`, shared tools in `propkit.py`): stone hall, walnut ceiling, floor seal, ring lights, waiting area, flags, staff door, glass entrance. About 118k tris with the desk, 29 mesh parts, 16 full texture sets and 2 shadow sheets. Seen in Studio from memory beside a player with `tools/studio` (nothing uploaded), under Realistic lighting (looks right) and the game's current lighting (holds up, but walls wash out too bright with shadows off). Kendrick likes the lobby; the badge became a GPD city shield (no star, no Ocean County, those are for the sheriff). Poly count gets trimmed later (Kendrick). The outside of the building still has the old star badge. Owed: collision parts, seats you can sit on, fitting it into the real building (door header height differs from the facade), play test, phone frame rate and texture memory, upload (needs an OK), a call on turning shadows on game-wide.
- Studio play testing started 2026-12-13. Anything not marked play tested above is statically checked only.

## Blockers (need Kendrick)
1. **Roblox Studio MCP**: solved, the tools work.
2. **Vehicle model import**: working, see the vehicles section at the top. Don't upload the first 21, they were rejected.
3. **Save to Roblox** (Kendrick OK'd creating the game on his account), then Security > Enable Studio Access to API Services for real DataStore tests.

## Next task
See the briefing at the top: two-player tests, then R73 to R84 in `TESTING.md`.

Older queue: Finish the x1.33 tests owed above, starting with the other vehicles. Studio runtime testing (R1-R70) is now the bottleneck: most of the addendum build order exists as static-checked code. Held until tested: supply chains, used car market, NPC traffic, performance tuning. Without Studio, only low-risk polish and fixes.

**Studio runtime testing is required** before anything is called working: R1-R49 in `TESTING.md`, starting with join, the v7-v11 save migrations, pay, dispatch, jail and the MDT.

## Tests run this session
Quality pass (2026-12-14, about 3:15am ET): checked every remote for rate limits, every place that adds cash, every attribute set on players, and em dashes in docs and code. All follow the rules. Emergency cash is duty pay and arrests only, and no suspect state replicates. Not checked: a read-back against the vault notes line by line.

Static integration audit (2026-12-09): no require cycles, every service started once, all injected hooks have safe defaults, 32 remotes match default.project.json, no stale attribute reads, migrate chain v1-v11 consistent, no keybind conflicts. Static only; not a substitute for Studio.
Second audit (after onboarding/keys/signals/evidence): still no cycles, new services wired once, remotes match; added a distance prefilter to the red-light check.

| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 30 known issues, none new (2026-12-14) |
| Studio runtime | one-player play tests 2026-12-14, see the briefing and R73 on |
