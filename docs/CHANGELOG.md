# Changelog

## 2026-12-21 (lighting pass, QA round 1 fixes)
- `default.project.json` now opens as Realistic lighting (needed `Technology = Future`). Fake sky glow cut.
- Neutral shade, gray fog, visible rain, roads that look wet and dry back properly. No rain or snow indoors. Weather changes blend from what is on screen.
- Light leaks closed (houses, hospital, Fire Station 1, CSHP). Every powered sign goes dark in an outage. Agency buildings have lit windows. `PlayerFill` keeps people readable at night.

## 2026-12-21 (lighting pass, phase 2 and review fixes)
- Neutral grade, pink-multiplied atmosphere (no teal), stronger sun/shade, moon and outage floor, dusk fill, lamps on earlier, lighter asphalt (`WetRoads`).
- Windows rewritten: whole windows from baked `Shared/WindowData`, no runtime mesh reads; unpowered windows and signs go dark. New `InteriorLights` (distance limited ceiling lights). `EmergencyGlow` tidied. Thunder sound swapped to 9120015808; old private-uploader sounds removed from `DEPENDENCIES.md`.
- Docs: phase 2 findings, measurements and deficiencies in `LIGHTING_STANDARDS.md` and `LIGHTING_RESEARCH.md`. Previews reorganized by topic.

## 2026-12-21 (lighting pass, phase 1)
- New: `LightingProfiles`, `LightState`, `GraphicsQuality`, `StreetlightController`, `WindowLights`, `WetRoads`, `EmergencyGlow`, `AmbienceController`. `WeatherController` rewritten as the only lighting writer.
- Server: weather publishes `WeatherPrev`, `WeatherChangedAt`, `Storm`; power publishes `PowerOut`, `PowerBackup`; `:weather thunderstorm`. Weather odds and outage logic unchanged.
- Docs: `LIGHTING_RESEARCH.md`, `LIGHTING_STANDARDS.md`, audio rows in `DEPENDENCIES.md`, previews in `docs/previews/lighting/`.

## 2026-12-21 (alpha milestone: loops)
- HUD v2: square minimap with streets, dial dashboard, icon controls, Tag and Stop only show when they apply. Rough spots fixed, shared panel style added.
- Loop audit written (`docs/LOOP_AUDIT.md`). Fix passes A, B and C done (336df5a, 324e303).
- Spot jobs (stocker, construction, farmer, logger) show a marker on the nearest open spot. Route jobs refuse teleported legs. Bus stops go in a repeatable order.
- Personal car fuel and health are saved (schema v16). Wrecked cars come back drivable from impound.
- Tow: MDT requests only take wrecks or suspended cars, Tow button added, one paid abandoned-car tow per owner per hour, quitting the job releases the hook.
- Fire: rescued victims go to EMS as a medical case. Vehicle fires can start at collisions. Fire crews are counted as on duty when they fight a fire.
- Duty pay: emergency staff only paid when moving, on a call, acting or at a desk or car. Standing still in the open counts as idle.
- Public Works: Plow Truck despawns when the job is quit. Request Units no longer lists Public Works.
- Studio-only admin commands for solo tests (`:towcall`, `:customer`, `:policecall`, `:pwtask`, `:want`, `:crash`, `:fuel`, `:fire structure victim`).
- Solo Studio checks passed for the job loops, tow, mechanic, Public Works, GPD routine calls, civilian duty pay, fire rescue and team change. Two-player checks still open.

## 2026-12-20 (base game push)
- Server: grounds for pursuit tags and tickets, wanted can't go on duty, cuffs survive death, stranded cuffs release, DeathService respawn path, bleed-out tokens, server-checked robbery and job holds, no criminal rep, leave hooks once, AFK duty pay closed, rescue on E, 911 hint text.
- HUD: Menu on M, context actions, driving panel with light/siren buttons, no bottom strip, one panel at a time, toast queue, phone layout, reset blocked while cuffed or wanted, radio panel on \.

## 2026-12-20
- GPD uniform, fourth version: gun on the right side of the belt, Taser 10 style taser on the left, Axon style camera on the chest, visible magazines and cuffs. Blender only, not in the game yet.
- Highway patrol Tahoe (Calder Sentinel v2): bare body modeled, rear corners and arches still need fixing. Not in the game yet.
- GPD has a patrol sedan again: the Forge Regent (Taurus), white with a navy band, POLICE and the city shield. Checked in Studio Edit by day. Waiting on upload.
- Highway patrol's SUV is now the Danton Mesa (Durango): marked, unmarked or no roof bar. Checked in Studio Edit day and night. Waiting on upload, so the game still shows the old stand-in.
- Unmarked and no-bar versions can drop the whole light bar housing (`Bar_` meshes). Models can set their own unlit lamp colors.

## 2026-12-19
- Highway patrol Durango (Danton Mesa Pursuit) modeled with police gear, cabin and livery. Not in the game yet.
- GPD officer uniform, second version, checked on an avatar in Studio Edit. Not in the game yet.
- New uniforms started from Kendrick's designs: first GPD officer modeled, not in the game yet.
- Nobody can put a car away any more. Personal cars come out only at Greenville Motors (or the repair shop after a tow there). Job vehicles still use their pads, agencies their fleet officer. Homes don't hand out cars. Greenville Motors has a second pickup pad.
- During a traffic stop you can't switch team, take out another car or use recovery.
- Downtown trees are brighter and no two look quite the same; sidewalks, parking lots and roofs vary a little.
- Side window lights lie flat on the sheriff car's glass.
- A traffic stop always shows the standard reason; the client can no longer send its own text to the driver.
- Nearby trees sway, more in rain, and rustle when a fast car passes. GPD's flags move. The fountain has mist.
- Calmer button bar: red is only for 911 and Panic.
- The placeholder map has softer grass and building shades and darker road verges.
- The fleet and dealer menus show the real car in 3D. Drag to turn it.
- Custom plates are unique across every server.
- Officers can cuff a moving suspect from beside or behind; getting out of range breaks the hold. Not play tested yet.
- The arrest count now follows the same farming guards as arrest pay.
- Shadows and sky light are on across the game. Seen at the sheriff's office only.
- GPD no longer has the Charger. Started the Danton Mesa Pursuit (Durango).
- The vehicle loader can keep textures baked into a model (untested until the sheriff Striker is done).

## 2026-12-18
- Wrote docs/VEHICLE_REALISM.md: plan for printed liveries, real tire tread and textured materials after Kendrick said the vehicles look fake.

## 2026-12-15
- Sheriff Striker details: gold outline round the white doors (`LiveryTrim_<livery>`, trim colour per vehicle), random roof unit number, gold SHERIFF on the back, push bar split out as `Fixed_PushBar` (black). Not uploaded yet.
- Sheriff sedan is now the Danton Striker: navy (0,40,85) with white doors (new `Livery_sheriff` door slab), "OCEAN COUNTY / SHERIFF" in navy with a gold edge across both doors and a gold star with the county crest in it. Crest spots are per vehicle (`crest = true`), so GPD never gets it on the shared model. Not uploaded yet.
- Ambulance livery redone from Kendrick's reference: black box, county blue cab and lower band with angled kicks, ghosted star of life, grey rear chevrons, "OCEAN COUNTY / EMS" with heartbeat line, PARAMEDIC, crest on the cab doors. Model re-exported, not uploaded yet (game still loads the old mesh until it is).
- Ocean County has its own crest: a sun over the waves with the county name around it. It's on the ambulance first.

## 2026-12-14
- Agency vehicles come from the fleet officer at your station now. Talk to them, pick one, and you're in the driver's seat outside.
- Every vehicle has a real name, like GPD Danton Striker or OCFD Keystone Guardian, and each agency has its own livery names.
- New ambulance, modeled from real photos: white and ocean blue with the Ocean County seal, warning lights all around, side compartments and rear doors.
- New fire engine, modeled from real pumper photos: gauge panel, ladders, hoses, diamond plate, double rear wheels, red and white lights.
- New police sedan, modeled from real patrol car photos: proper headlights, lightbar, push bumper, spotlight, prisoner cage and steel wheels. GPD, highway patrol and SBI all drive it.
- Emergency lights no longer turn the whole car pink at night.
- Police HQ has its real lobby, with the front desk, seal, flags and waiting area.
- The armory, booking, cells, break rooms and garage got detailed furniture: gun racks, a booking desk, bunks, kitchens, tool benches.
- Detailed desks, chairs, lockers, cabinets, shelves and vending machines in every building you can walk into. Police HQ offices got carpet and tiled ceilings.
- New MDT: look up people and plates, live map, BOLOs and active units. 911 calls show up right away.
- Radio has four channels with voice. Hold N to talk. 911 is on the ; key now.
- You can arrest someone anywhere if you have grounds. New taser, baton and a surrender pose.
- Vehicle Dealer (V): browse in 3D, pick a package (Regular, Unmarked, Ghost, Supervisor) and choose your light setup.
- Armories and a store with guns, shields, radar, flashlights, cones, flares and spike strips. Spike strips flatten tires.
- Clothing lockers with 66 outfits across the agencies. SWAT, SERT and ERT outfits unlock by playing.
- Police HQ, the sheriff's office, the hospital, the highway patrol post and Fire Station 1 have real rooms you can walk through. There's a new Detention Center with cells.
- Doors open on their own if your team is allowed in. Garage and bay doors roll up.
- Police HQ wears the Greenville city shield instead of a star.
- Round minimap with your call and your agency's units.
- Getting in a car uses the door you're standing at, so the driver's door always drives.
- Cars sit lower, with wheels inside the body.
- The button bar always fits the screen, and the speedometer no longer covers it.

## 2026-12-13
- New Jobs menu (M): every agency, special unit and civilian job in one list with live player counts. Pick one, set your callsign, hit Choose This Job.
- Callsigns: four digits, and nobody else on the server can have yours. Your last one is remembered.
- SBI unlocks with an academy, duty hours and arrests now instead of being whitelisted. SWAT, SERT and ERT outfits will unlock the same way once the Clothing Locker is in.
- Valid arrests pay the officer $100 and count toward those unlocks. Booking the same person over and over doesn't.
- Admin commands typed in chat all work now (most were being ignored).
- Everything is a third bigger next to the player: downtown buildings, blocks, sidewalks, parking, houses and all vehicles. Road widths and top speeds are the same. Main St sidewalks went from 10 to 24 studs.
- The rest of downtown is built as mesh buildings: 45 buildings across 12 blocks, with new pieces for the garage, fire station, City Hall and the courthouse. They show up in Studio play tests; published servers stay on the old map for now. GPD HQ and the town square keep their own custom builds.
- Help (F1) now credits OpenStreetMap, where the building footprints come from.
- Street corners are paved now instead of showing grass.
- New map direction: mesh buildings from a modular kit instead of blocky Parts. First block done, Main/Cedar (Cedar St, Main St, College Ave, Market St): 7 buildings built from OpenStreetMap footprints, 103,360 tris. Builds in a Studio review place only, not in the game yet. Studio screenshots pending. Waiting on Kendrick's review before the rest of the map.
- First Studio test of downtown. Fixed steps across both bridges, driveways that stopped short of their lots, ramps poking into lanes, and home parking with no pavement. Streetlights now only glow at night, and floating labels show from closer up.
- New downtown Greenville: 16 blocks of real streets with curbs, crosswalks, traffic lights on arms, street signs, streetlights, a town square, a riverfront park and two bridges over the Cape River. Greenville Police HQ has a full exterior with a patrol lot and sally port. Other buildings are simple for now. Shows up in Studio play tests only until it's tested.
- Every car now has turn signals (, and .), hazards (Z), headlights ([) that come on by themselves at night, brake lights and reverse lights.
- Handbrake on Space. To get out of the driver seat, hold F or tap Exit.
- New round dashboard: speed, gear, signal arrows, lights, siren, fuel and health.
- Emergency vehicles: L cycles rear lights only, then all lights. ] turns on white scene lights. New flash patterns.
- GPD and Highway Patrol SUVs are set to use the new patrol SUV once it's imported.
- Patrol SUV (Forge Vanguard) remade from scratch to match real photos: new front end, lights, roof spoiler, bumpers, mirrors and wheels. Not in the game yet. The first batch of vehicle models is being replaced one at a time.

## 2026-12-09
- Real-looking vehicles: 21 original models (police SUVs, sedans and trucks, fire engine, ambulance, bus, tow, plow, box truck, civilian cars). Each agency has its own livery: GPD white with a navy band, OCSO black and white with gold SHERIFF, CSHP black and silver, SBI unmarked. Fire and EMS lights flash red and white. New GPD and OCSO patrol trucks. Shows up once the models are imported in Studio; until then cars look the same as before.
- Investigations: robberies and shootings leave evidence (store footage, shell casings, witnesses) that officers can collect to identify suspects and get warrants.
- Traffic lights at the main Greenville intersections. They flash red when the power's out. Officers who see you run a red can pull you over.
- Rain and snow make roads a little slicker, and crashes happen more often in bad weather.
- New players get a welcome card and a short checklist for their path. Press F1 for help, including a page on your rights.
- Lend your car keys to up to 3 friends from the V menu or phone.
- The county reacts to weather: storms knock out district power and drop branches on roads, winter snow slows cars until it's plowed. New Public Works job (with a plow truck) fixes it; county crews step in if nobody does. Hospitals and stations have backup power.
- New phone (O): bank, mail, fines, your cars, jobs, 911 and your status.
- Mechanic job: fix customer cars from repair orders. Civilian job pay rebalanced so jobs earn more than emergency duty pay.
- Towing is a real job: request a tow from the V menu, police can impound cars when they have a reason, and county tow covers it when no operator is around.
- MDT: officers can post BOLOs for a plate or a description and request warrants tied to a real call. Records now show convictions and cleared warrants separately.
- Officers can ask for ID (I). You only have to show it if they have a real reason; otherwise you can say no and nothing happens.
- Siren tones (Q: wail, yelp, phaser, hi-lo for fire and EMS) and a horn for every car (hold X). Silent until sound files are picked.
- Speed cameras on the highways mail tickets to the car's owner. Officers who see you speeding can pull you over and write a ticket.
- Officers can signal any car to pull over. If they had no reason, you're free to drive off with no consequences.
- Every car you own now has its own permanent plate and registration. Unpaid camera fines can flag or suspend it. Pay fines from the V menu.

## 2026-12-08
- Car crashes now happen around the county: police secure the scene, EMS treats the driver, tow hauls the wreck. Any job nobody's doing gets handled by county units.
- Officers get routine calls (noise, welfare checks, parking, alarms) when it's quiet, so solo patrol has work.
- The calls board shows where each call came from: 911, AUTO, OFFICER or SERVICE. Player calls go above generated ones.
- Why you were jailed and how long is now private to you.
- Ranks now come from time on duty plus training: academy, then a field training run (checkpoints, radio, 3 calls). No more XP for arrests or calls; those show up as service stats instead.
- Car ownership and pursuit tags are no longer visible to other players' clients.
- Wanted status is private now: only you see yours. Officers can run someone on the MDT only after a stop or detention.
- Generated medical, fire and tow work now comes from one county scheduler, and player calls go first.
- Emergency services are now paid for time on duty only: no more arrest, call, revive or fire bonuses. Standing at a post still counts as long as you're playing.
- No more WANTED tags floating over players.
- Money sinks: personal cars use fuel, refill for $50 at the gas pumps. Hard crashes damage your car: limp mode, or wrecked. Repairs are $100 or $300 at the Repair Bay. Recover a stuck car for $150 (free for agency cars). Agency and job vehicles skip fuel.
- Moderation: Report button on players (pick a category, add a note). Reports go to admins with a damage snapshot. Admins get damage and money logs, plus flags for unprovoked downs and money spikes. Nothing is punished automatically. Admin `:reports`, `:dmg`, `:flags`, `:money`.
- Economy pass: every agency paid $400, smaller arrest bonus, $100 for clearing a real call, money log shows where cash comes from.
- Cars: Economy Sedan ($3.5k), Family Sedan LX ($5k) and Luxury Sedan ($35k). Mod Shop at Greenville Auto Repair: paint ($250), wheels ($500), custom plate ($750). Mods save to each car.
- Housing: rent an apartment ($500 a week) or buy a small house ($12k), suburban ($25k) or luxury ($60k). Own a house and each server gives you a free plot. Realty office sells them. Lock your door and add guests. Police can always get in. Spawn at home, and there's a private parking pad.
- Fires: brush, vehicle, structure and dumpster fires. One at a time, every 8 min while OCFD is on. Fires spread if ignored. Big structure fires need the engine within 60 studs. Rescuing a trapped victim pays $150. Admin `:fire [category]`.
- Tow job: Tow Operator job and Tow Truck. Wreck calls come in every 4 min, and abandoned civilian cars become calls. Hook up with F, drop at the impound lot for $250. Agency cars never get towed.
- Body cam: press U or the action bar button to turn it on. Lights and siren start it automatically. Turns off on death or team change. REC light for you, red dot over others who are recording. Admin `:bodycam [name]`.
- Dart-tag pursuit: officers driving a patrol car tag the car ahead with Y. Tag lasts 90s, 180s cooldown, one per officer. Law players see a TAGGED marker. Clears when the call ends.
- Traffic stops: officers stop the nearest civilian driver with K. Logged as a P3 incident. Resolve as a warning, citation (needs a ticket), assist or close. Tickets get CT- ids. Record saves to the driver. Driver 300+ studs away for 20s counts as fled, wanted level 1.
- Internal cleanup: shared Util module replaces 20 copies across 14 services. No gameplay change.
- Wanted levels 1-4 with stars on the HUD; four robbery tiers (store, commercial, warehouse, bank); one big job at a time; criminal rep titles (cosmetic).
- NPC medical calls for EMS (assess, treat, transport to the ambulance bay); downed window now 90s.
- Day/night (45 min day, 15 min night) and weather (clear, cloudy, rain, fog). Admin :weather, :time.
- Bans use Roblox's ban system; every admin command is logged (:log).
- Academy quiz per agency unlocks rank 2.
- XP and ranks for all six agencies; HUD shows rank; admin :rank, :xp, :cert.
- Radio with channels and presets; P1 calls announced countywide; arriving at a call marks you on scene.
- Incident system: refs, priorities, statuses, units. Dispatch runs on it. Fires, revives and robbery bookings close their incidents. Board shows P level, ref and unit status, with an On scene button. Robbery alarm throttled to one per register per 30s.
- Local Git with baseline commit. Pinned dev tools with Rokit. `scripts/check.sh` for static checks.
- Rate limits on every client-to-server remote. 20s vehicle spawn cooldown.
- Farming fixes: officers don't earn from tickets, one ticket per person per minute, arrest and revive pay once per pair per window.
- Only responders can clear dispatch calls.
- Paychecks skip AFK players.
- Save data v2: jail time and wanted status saved in the profile and kept across rejoins; leaving while cuffed works regardless of handler order.
- Project docs: CLAUDE.md, status, tasks, toolchain, architecture, decisions, testing, dependencies.
