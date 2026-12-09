# Ocean County: Roblox Game Blueprint Request

Hey ChatGPT. I'm building a Roblox police roleplay game called **Ocean County**, and a good chunk of it already works. I want you to write the full design blueprint that takes it from where it is now to a launch-ready game.

Read all of this first. Don't stall with a list of questions: make the calls yourself, give concrete numbers (not ranges), and flag any assumption in one line so I can override it. I set the vision; you fill in the detail.

---

## 1. The pitch

Semi-serious police roleplay with casual patrol. Both sides are fully playable: police/fire/EMS and civilians (including criminals). Inspired by the feel of games like Berkeley County, but everything here is original: original map, names, agencies, vehicles and UI. No copied assets.

## 2. Setting

**Ocean County, Carolina State**: a medium-sized southeastern coastal county.

- **Greenville** is the main city, in the center of the county. Loosely based on Greensboro, NC. Dense downtown, suburban outskirts, mix of grid and organic streets.
- **Cape River** runs along Greenville's south edge and out to the coast on the east.
- **I-40** runs north-south and **US-74** runs east-west. They meet at an interchange west of Greenville.
- **Unincorporated communities:**
  - Millbrook (northwest, timber/logging)
  - Hardenville (southwest, farmland)
  - Pelican Cove (northeast coast)
  - Sandy Point (east coast, beach)
  - Dunmore (south)
- **OCSO HQ and the County Jail** sit south of Greenville, across the river on Main St.

## 3. Agencies

| Agency | Role | Special units |
| --- | --- | --- |
| Greenville Police Department (GPD) | City police, patrols Greenville | SWAT |
| Ocean County Sheriff's Office (OCSO) | County deputies, runs the county jail | SERT |
| Carolina State Highway Patrol (CSHP) | Troopers on I-40 and US-74 | ERT (open), SORT and PIT (whitelisted) |
| State Bureau of Investigation (SBI) | State investigators | Standalone, whitelisted |
| Ocean County Fire Department (OCFD) | Fire and rescue, with a Greenville sub-station | |
| Ocean County EMS (OCEMS) | Medical calls and transport, separate from fire | |

### GPD is built on my AMPD framework
I designed a fictional department called AMPD (Ashcroft Metropolitan PD). It isn't in the game, but GPD uses its structure. Adapt these ideas to Roblox gameplay where they fit:

- **Ranks:** Recruit, Police Officer I, Police Officer II, Corporal (senior FTO), Sergeant (squad of 6 to 8), Lieutenant, Captain, Major, Deputy Chief, Chief
- **Districts by terrain:** Downtown core, Midtown/residential, small towns, rural county roads. Each has its own main vehicle (Interceptor Utility style SUV downtown, Tahoe style SUV midtown, pickup in towns, 4WD on rural roads).
- **Special teams in tiers:** full-time elite unit above SWAT; part-time SWAT, K9, bomb squad, Pursuit Intervention Team; collateral duty traffic/motors, crisis negotiation, behavioral health co-response, Real-Time Crime Center (cameras, plate readers, drones), drone unit, bike patrol
- **Pursuit philosophy:** cars aren't faster than suspects. Instead, units tag fleeing cars with a GPS dart and back off, and the crime center and drones set up the stop. Motorcycles don't get chased unless the rider is an actual threat. No spike strips on bikes.
- **Policies:** use of force matched to the threat, duty to render aid, body cams turn on with lights and siren
- **Gear:** pistol, cuffs, OC spray, baton, taser, tourniquet kit, radio, body cam, patrol rifle racked in the car for certified officers, Narcan
- **Training:** academy, then field training with an FTO; every officer is expected to be both a de-escalator and capable in a fight

Turn this into in-game systems: how ranks are earned or assigned, what each special team unlocks, how the dart-tag pursuit tool works as a mechanic, etc.

## 4. Civilians

- **Open jobs:** trucker, bus driver, taxi driver, mechanic, construction worker, farmer, logger, store stocker, tow truck driver
- **Criminals:** free roam, no set roles

## 5. Look and feel

- Clean, semi-realistic Roblox style. Bright daytime lighting.
- Police SUVs with white bodies, bold decals and lightbars. Brick and concrete buildings with big signage.
- Vehicles I want: slicktop with interior lights, black and white sheriff sedan with a gold star, white unmarked SUV with grille lights, yellow lifeguard SUV for the beach.
- Officers wear vests and duty belts.

## 6. What's already built

Code is in Luau, kept in files and synced into Roblox Studio with Rojo. Save data uses ProfileStore. I plan to swap my code-built cars for A-Chassis once I have real car models from Blender.

**Working now:**
- **Teams and spawning:** team picker on join, all six agencies plus Civilian; SBI is whitelisted. Switch teams with M (10s cooldown), respawn after 5s.
- **Handcuffs:** cuff, uncuff, escort. Cuffed players walk at half speed, can't jump, use tools, reset or switch teams. Police can't cuff police.
- **Jail and booking:** book a cuffed suspect in a booking zone, pick charges, get a timed sentence (60s for trespassing up to 300s for murder, 10 min cap). Jail time saves if you leave; leaving while cuffed = 5 min.
- **Citations:** speeding $150, red light $100, careless driving $300, no headlights $75, parking $75, disorderly $200, loitering $100
- **Economy:** $1,500 starting cash. Paycheck every 5 min: GPD/OCSO $450, CSHP $500, SBI $550, Fire/EMS $400, Civilian $100. Arrest bonus $200, plus $150 if the suspect was wanted.
- **Civilian jobs:** route jobs (trucker $350/stop, taxi $220, bus $140) and hold-to-work spot jobs (stocker, mechanic, construction, farmer, logger, $60 to $95 each)
- **Crime:** robberies, wanted status (lasts 4 min), taser
- **Weapons:** pistols (police loadout or buy at a gun store). You go down instead of dying, and EMS has 60s to revive you.
- **Dispatch:** 911 calls, dispatch board for police/fire/EMS, officer panic button, MDT lookups
- **Fire:** random building fires while a firefighter is on duty, hold F to put out each flame
- **Vehicles:** free agency cars per team; civilian cars bought at the dealership and kept (pickup $6k, SUV $9k, sports coupe $28k). Lights (L) and siren (H).
- **Admin commands:** kick, ban, tp, bring, team, jail, release, money, unwant, start a fire, announce
- **Placeholder map:** blocky auto-built county with the right layout, used until the real map is built

---

## 7. What I want from you

Build the blueprint around what's already done. Don't redesign working systems unless something is broken by design; suggest upgrades instead.

1. **Pitch:** one paragraph
2. **Core loop per team:** what GPD, OCSO, CSHP, SBI, Fire, EMS, a civilian worker and a criminal each do minute to minute, and why they keep playing
3. **Map blueprint:** every area (Greenville districts, each community, highways, river, coast), what's in it, key buildings and stations, rough size in studs, and how it supports gameplay. Describe a top-down layout in text.
4. **Agency design:** ranks and how you move up, special teams and what they unlock, vehicles per agency, loadouts, how the AMPD ideas translate to gameplay
5. **Criminal gameplay:** robbery targets with payouts and cooldowns, heat/wanted levels, chases, hideouts, how to keep it fun for both sides without it turning into a deathmatch
6. **Civilian life:** housing, car ownership, customization, the tow truck job (not built yet), ways to spend money
7. **New systems:** full spec for each (how it works, what saves, what the client vs server handles). Include at least: dart-tag pursuits, traffic stops, radio/callouts, rank progression, K9, crash/medical calls for EMS, weather and day/night.
8. **Feature roadmap:** split into **Next up**, **v1 launch**, and **Post-launch**. Mark which items depend on others.
9. **Economy balance:** check my current numbers, flag anything off, and give exact replacements
10. **Monetization:** fair gamepasses and cosmetics, no pay to win
11. **Anti-exploit and moderation:** what the server must check, rate limits, handling RDM/VDM and fail-RP
12. **Asset list:** models, vehicles, sounds and UI art, split into "make in Blender" vs "get from the Creator Store"
13. **Week-by-week build plan:** assume I'm building mostly solo with AI help, a few hours a week

Format it with headers, tables and checklists so I can work through it step by step and paste pieces back to my coding assistant.
