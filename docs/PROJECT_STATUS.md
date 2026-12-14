# Project status

Updated: 2026-12-13

## State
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
- Pay (addendum 5): emergency services paid $400 per 5 min of active duty only. No arrest, call, revive, medical or fire money. Activity = movement, any action, or input heartbeat (10 min window).
- Event director: one scheduler for generated work (medical, fire, tow wrecks, police routine calls). Player calls go first; `:director` shows state. Board tags each call 911 / AUTO / OFFICER / SERVICE.
- Hidden suspect state (addendum 6-7): wanted, jail reason, crime title and progress live server-side and go only to their owner (PrivateStatus). MDT person lookups need grounds (stop, cuff, booking). Vehicle ownership, pursuit tags and escorts are no longer replicated. No overhead WANTED tags.
- Money sinks: personal cars use fuel ($50 refill at gas pumps), hard crashes damage the car (limp mode, wrecked), repairs $100/$300 at the Repair Bay, stuck car recovery $150 (free for agency cars). Agency and job vehicles skip fuel.
- Patrol SUV redo (2026-12-13): Forge Vanguard rebuilt in Blender from real photos, 39,688 tris, Kendrick OK'd the look for now. Exported with separate lights, not imported or tested in Roblox. Other vehicles wait on Kendrick.
- Vehicle controls (2026-12-13, static only): signals, hazards, headlights with auto, brake and reverse lights, handbrake (Space), hold F to get out, round dashboard, rear-only and all light modes, scene lights, LED patterns. Original sounds made in `assets/audio` but not uploaded, so everything is still silent. Tests R54-R63.
- First vehicle batch (b02554e, 2af7aa2), **look rejected by Kendrick, placeholders only**: 21 original Blender models (`tools/blender`, outputs in `assets/vehicles`), `VehicleDressing.luau` dresses cars from `ServerStorage.VehicleModels.<id>` and falls back to box cars when missing. Agency liveries, GPD_Truck and OCSO_Truck. Details in `docs/VEHICLE_MODELS.md`.
- Map layout (2026-12-13): county and downtown drawings in `docs/map`, data in `tools/map/layout.js` and `downtown.js`, redraw with `node tools/map/draw.js`. Kendrick's own maps are in `refs/county-map-kendrick-*.png` (v2 is the current one, still subject to change).
- Downtown Greenville (2026-12-13, partly tested in Studio: loads clean, GPD spawn and SUV work, autopilot drove every street, bridge and driveway; see R64-R70 for what's owed): generated by `node tools/map/build_downtown.js` into `assets/map/downtown.model.json` (8,139 parts), which Rojo puts in `ServerStorage.Maps.Downtown`. `DowntownMap.luau` loads it and adds spawns, housing plots and river water. `MapConfig.luau` picks the map: Studio play tests get downtown, published servers stay on the old map, and a failed load falls back to the old map. Everything outside the 16 blocks (hospital, dealership, repair, fuel, OCSO, jail, CSHP, public works) is a stand-in until its district gets built. No highways or outer towns on this map yet. Preview without Studio: pass a json path to the build script, then `blender -b --factory-startup --python tools/map/preview.py -- <json> <outdir>`.
- Mesh downtown (2026-12-13): Kendrick approved the Main/Cedar block, so the rest is built. 45 buildings in 12 block files, 776,368 tris, 418 meshes, largest 19,498 (limit 20,000). Output in `assets/map/blocks`, pipeline in `docs/MAP_MODELS.md`. All of it loaded and looked at in a Studio review place. Review place only: not uploaded, the game still shows the old block buildings. GPD HQ, the town square, the outer lots and the south bank are still Parts.
- Scale x1.33 (2026-12-13, Kendrick's call, judged beside a player): buildings, blocks, sidewalks, lots, houses and vehicles are 4/3 bigger, road widths and speeds unchanged. Map: `S` in `tools/map/build_downtown.js` (also `PLOT_SCALE` and the river in `DowntownMap.luau`). Vehicles: `SCALE` in `Vehicles.luau`. Tested in Studio: downtown loads, river water and 12 houses in place, code-built GPD SUV spawns, drives straight, reaches its 110 cap, brakes and turns. Owed: the other vehicles, mesh vehicles under the new scale, rear seats and head room, towing, repair bay, ambulance loading, the full autopilot route, the old placeholder map with bigger cars.
- Everything since the baseline is **statically checked only** (Rojo build, Selene, luau-lsp). Nothing has been run in Studio yet.

## Blockers (need Kendrick)
1. **Roblox Studio MCP**: Studio side done (MCP server on, shows MCP Ready; Rojo serving) and `Roblox_Studio` is in `~/.claude.json` pointing at StudioMCP.exe. The server answers by hand but the tools didn't load in the old chat; a new Claude session should pick them up.
2. **Vehicle model import**: on hold. Don't import the first 21. The new Forge Vanguard (`assets/vehicles/fbx/forge_vanguard.fbx`) is the pilot: importing uploads its meshes to Kendrick's account, so it needs a yes first.
3. **Save to Roblox** (Kendrick OK'd creating the game on his account), then Security > Enable Studio Access to API Services for real DataStore tests.
4. **Mesh building upload** (in progress, Kendrick approved all 12 GLBs to crazy_hair6578): `main_cedar.glb` was uploaded once on 2026-12-13, operation `033c8512-32e1-438b-8588-c137da3f5c52`, still processing when the session stopped. **Do not upload it again**: poll `GET /assets/v1/operations/<id>` for the asset id. Then insert it, check scale, rotation and colors against the review place, and only then upload the other 11 and wire the ids into DowntownMap. Uploads only work from a Studio window with "Ocean County: Prototype V1" open (place 84191191789298); local files can't hold MCP permissions. `assets/map/blocks` is an approved folder there.

## Next task
Kendrick looks over full downtown at the new scale, then okays the mesh upload so it can go in the game. Studio runtime testing (R1-R70) is now the bottleneck: most of the addendum build order exists as static-checked code. Held until tested: supply chains, used car market, NPC traffic, performance tuning. Without Studio, only low-risk polish and fixes.

**Studio runtime testing is required** before anything is called working: R1-R49 in `TESTING.md`, starting with join, the v7-v11 save migrations, pay, dispatch, jail and the MDT. Blocked on the Studio MCP.

## Tests run this session
Static integration audit (2026-12-09): no require cycles, every service started once, all injected hooks have safe defaults, 32 remotes match default.project.json, no stale attribute reads, migrate chain v1-v11 consistent, no keybind conflicts. Static only; not a substitute for Studio.
Second audit (after onboarding/keys/signals/evidence): still no cycles, new services wired once, remotes match; added a distance prefilter to the red-light check.

| Check | Result |
| --- | --- |
| `rojo build` | ok |
| Selene | 0 errors, 0 warnings |
| luau-lsp analyze | 39 known issues, all type-annotation noise, none new |
| Studio runtime | not run (blocked) |
