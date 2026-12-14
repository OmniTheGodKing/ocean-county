# Changelog

## 2026-12-13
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
