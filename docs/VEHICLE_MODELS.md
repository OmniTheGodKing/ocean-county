# Vehicle models

Every vehicle is an original low-poly model built by code in Blender, then imported into Studio once. Real police and civilian vehicles are the reference for size and silhouette only. No real brand names, badges, logos or signature grille shapes.

## Status (2026-12-13)
**2026-12-21 upload:** Forge Regent (70630401264477), Danton Mesa (81284935937212), and new versions of Danton Striker (136666872549855) and Forge Medix (72046687358968) are uploaded and load in play. Seen in Studio play: GPD Regent, OCSO Striker, CSHP Mesa (driven to 71 mph), OCEMS Medix. Pictures in `docs/previews/vehicles_live/`. Live servers get them once the place is published. Old ids are kept under `replaced` in `assets/vehicles/uploaded.json`.

Kendrick rejected the look of the first 21 models. They're still in `assets/vehicles` but treat them as placeholders, don't import them. Vehicles now get redone one at a time, matched to real photos, and each one needs Kendrick's OK before the next starts.

**Danton Striker Pursuit is done and in the game (2026-12-14)**, modeled from `refs/charger` photos. New part names: `LampGlass` and `BarGlass` (clear covers over the lamps), `Fixed_<Name>` (a color from `fixed` in `STYLES`). Uploaded models load through `src/server/VehicleAssets.luau`, no Studio import needed.

**Keystone Guardian Pumper is done and in the game (2026-12-14)**, from `refs/pumper`. Trucks add `Plate` (Roblox diamond plate) and `WheelRear`, `WheelRimRear`, `WheelHubRear` (one finished dual per side, x set by `rearTrack` in `STYLES`).

**Forge Medix Type III is done and in the game (2026-12-14)**, from `refs/ambulance`.

**Forge Vanguard Utility is the first redo, OK'd "fine for now" in Blender.** Exported, not imported into Studio yet.
- Files: `tools/blender/forge_vanguard.py` (build script), `forge_vanguard.blend`, `patrol_suv.py` (shared helpers), `textures/` (original, from `make_textures.js`). Reference photos stay local in `refs/`, not in git.
- 39,688 tris, body 10,512, one wheel mesh used four times. White slick look only, no liveries yet.
- Rebuild: open the .blend, run `build_all()`, then `check()`.
- Export: run `tools/blender/export_vanguard.py` headless (same Blender command as below, with that script). It writes the FBX, metadata and preview, 37 parts, 32,259 tris with one wheel. The old under-6,000 tri rule doesn't apply to this model.
- Used by GPD_SUV (white, POLICE) and CSHP_SUV (black, STATE TROOPER), both `slick`. Navy band and silver top still to do.
- Grille is plain black until `grille_color.png` and `grille_normal.png` are uploaded.
- Extra part names: `SignalFL/FR`, `BrakeL/R`, `ReverseLight`, `SpotLens`, `LightRed_/LightBlue_` + `BarInner/BarOuter/Front/Rear`, `Silver`, `SilverDark`, `Gloss`, `Grille`, `LampHousing`, `TailLens`, `Reflector`, `MirrorGlass`, `WheelHub`. Light logic is in `src/shared/VehicleLighting.luau`, looks and plate fit in `VehicleDressing.luau` (`STYLES`).
- `OceanCountyVehicles.fbx` still has the rejected Vanguard. Don't import it. Rebuilding it with `--combined` leaves the Vanguard out.
- Known gaps: taillight outline more angular than the photo, clear lens is a flat panel, simplified bumper shapes, reflectors flush instead of inset, open underside.

The pipeline below is the old one, from the first 21.

## Pipeline
1. Specs: `tools/blender/vehicles/<model_id>.py`, one per model, using the `Vehicle` API in `tools/blender/ocv.py`. Units are meters off the spec sheet.
2. Build (headless, safe to run several at once):
   ```
   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup --python tools/blender/build.py -- <model_id ...|all> [--no-render] [--combined] [--luau]
   ```
3. Outputs: `assets/vehicles/fbx/<id>.fbx`, `assets/vehicles/previews/<id>.png`, `assets/vehicles/meta/<id>.json`. `--luau` regenerates `src/shared/VehicleModels.luau` (chassis numbers the server uses). `--combined` writes `assets/vehicles/OceanCountyVehicles.fbx` with everything.
4. Import (Kendrick, once per model or once for the combined file): Studio > Avatar tab > Import 3D (or File > Import 3D). Set file dimensions to **Studs**, keep "Import as Model". Drag each imported model into `ServerStorage > VehicleModels` (make the folder if it's missing). Model name must stay the model id (e.g. `calder_sentinel`). Save the place.
5. Until a model is imported the game uses the old code-built boxes, so nothing breaks.
6. Pilot first: import `calder_sentinel.fbx` alone, spawn GPD_SUV and OCSO_SUV, check the list in "Studio test" below, then import the rest (per file, or the combined FBX: the server ignores the `.001` name suffixes Blender adds there).

Models are built at 0.34 m per stud. The game shows them 4/3 bigger (`SCALE` in `src/shared/Vehicles.luau`, applied in `VehicleDressing.lookup`), so don't scale the files and don't re-import. Mass, top speed and turn radius stay the same. Origin is the wheelbase midpoint, ground at 0, front toward -Z in Roblox.

## Parts (one mesh per role, the name is what the server reads)
| Part | What the server does |
| --- | --- |
| `Paint` | config color, Mod Shop paint |
| `Livery_<name>` | kept only if the config's `livery` matches, colored with the config accent |
| `Glass`, `Trim`, `Chrome`, `Interior` | fixed colors and materials |
| `HeadLight`, `TailLight`, `LightWhite`, `LightAmber` | always-on neon |
| `LightRed`, `LightBlue` | emergency lights, flash in alternation (existing VehicleController code) |
| `DecalDoorL`, `DecalDoorR`, `DecalHood`, `DecalRear` | invisible, server writes livery text there |
| `Wheel`, `WheelRim` | cloned onto each physics wheel; Mod Shop wheels recolor the rim |
| `MarkFront`, `MarkRear` | alignment markers, removed on spawn |

## Liveries
- `bw`: accent doors and hood (black-and-white)
- `stripe`: body color with a side band in accent
- `twotone`: accent on the upper body (highway patrol black and silver)
- `slick`: no livery parts, unmarked
- Vehicle-specific ones are fine (`taxi`, `lifeguard`, `chevron` on plow trucks)

## Roster
| Model id | Name | Reference | Used by (config id) | Liveries |
| --- | --- | --- | --- | --- |
| `calder_sentinel` | Calder Sentinel PPV | Chevy Tahoe PPV | GPD_SUV, OCSO_SUV | bw, stripe, slick |
| `forge_vanguard` | Forge Vanguard Utility | Ford PI Utility | CSHP_SUV | bw, stripe, twotone, slick |
| `danton_striker` | Danton Striker Pursuit | Dodge Charger Pursuit | OCSO_Sedan, CSHP_Interceptor, SBI_Unmarked | bw, stripe, twotone, slick |
| `forge_marshal` | Forge Marshal | Crown Vic P71 | OCSO_Sedan | bw, stripe, slick |
| `calder_ridgeback` | Calder Ridgeback 1500 PPV | Silverado 1500 PPV | GPD_Truck (new) | bw, stripe, slick |
| `granite_2500` | Granite 2500 HD | Ram 2500 crew cab | OCSO_Truck (new) | bw, stripe, slick |
| `forge_trailhead` | Forge Trailhead | Bronco Sport | SUV (civilian), lifeguard later | lifeguard |
| `forge_volt` | Forge Volt-E | Mustang Mach-E | model only (community policing) | stripe, slick |
| `ironclad_bastion` | Ironclad Bastion | Lenco BearCat | model only (SWAT, no team yet) | slick |
| `brenner_rtp` | Brenner RT-P | BMW R1250RT-P | model only (needs bike physics) | police |
| `keystone_guardian` | Keystone Guardian Pumper | custom fire pumper | OCFD_Engine | stripe |
| `forge_medix` | Forge Medix Type III | E-450 ambulance | OCEMS_Ambulance | stripe |
| `cityline_40` | Cityline 40 | 40 ft transit bus | Bus | stripe |
| `forge_workline` | Forge Workline 26 | 26 ft box truck | BoxTruck | none |
| `granite_rollback` | Granite 5500 Rollback | rollback tow truck | TowTruck | stripe |
| `granite_plow` | Granite 7400 Plow | dump truck with plow | PlowTruck | chevron |
| `kaido_arc` | Kaido Arc | compact sedan | EconomySedan | none |
| `kaido_meridian` | Kaido Meridian | midsize sedan | Sedan, FamilySedan, Taxi | taxi |
| `valen_executive` | Valen Executive | luxury sedan | LuxurySedan | none |
| `forge_bolt` | Forge Bolt GT | sports coupe | Sports | stripes |
| `forge_hauler` | Forge Hauler 150 | full-size pickup | Pickup | none |

Fictional brands: Calder (Chevy-like), Forge (Ford-like), Danton (Dodge-like), Granite (Ram-like), Brenner (BMW-like), Ironclad (armored), Keystone (fire apparatus), Kaido (Japanese compacts), Valen (luxury), Cityline (transit).

## Agency looks (config colors)
| Agency | Look |
| --- | --- |
| GPD | white, navy side band (`stripe`), POLICE on the doors |
| OCSO | black-and-white (`bw`), gold SHERIFF and star on the doors |
| CSHP | black lower, silver upper (`twotone`), STATE TROOPER |
| SBI | dark grey `slick`, grille and deck lights only |
| OCFD | red with a white band, FIRE RESCUE |
| OCEMS | white with an ocean blue band, county seal, OCEAN COUNTY EMERGENCY MEDICAL SERVICES, AMBULANCE |

## Rules for spec authors
- Real dimensions from the reference sheet. `front_overhang` = front bumper to front axle.
- Keep livery bands and door panels clear of the wheel arches (axle x plus or minus tire radius + 0.1 m), or above the arch tops. Liveries aren't cut by the arches.
- Emergency lights go in `LightRed` / `LightBlue` only. Amber beacons and takedowns use `LightAmber` / `LightWhite` (static).
- Under 6,000 tris per vehicle, under 9,000 per part.
- Read the preview PNG and iterate until the vehicle reads at a glance from the three-quarter view.
- Don't edit `ocv.py` or `build.py`; write local helper functions in the spec file and report anything the library should grow.
- Shared truck helpers (roll-up doors, amber bar) live in `tools/blender/vehicles/_truck_helpers.py`; `build.py` skips files starting with `_`.

## Server side
- `src/server/VehicleDressing.luau` aligns the mesh with the markers (rescales if import units are off), colors parts by name, adds livery text, puts tire and rim visuals on the physics wheels and an invisible `Body` collision box.
- Config fields in `src/shared/Vehicles.luau`: `model`, `livery`, `decal = { text, color? }`, `altLight` (second flash color, white for fire and EMS).

## Studio test (not run yet)
1. Car sits on the ground, faces forward, wheels line up and spin and steer.
2. Livery and door text on the outside, readable, right side and left side.
3. L flashes red/blue (red/white on fire and EMS), H siren, X horn, plate text, all 4 seats.
4. Mod Shop paint and wheel color still work on civilian cars.
5. A config whose model isn't imported still spawns the old box car.

## Known weak spots (polish later)
- Danton Striker and Forge Bolt still read a bit 80s; Kaido Arc and Meridian look alike.
- Motorcycle is model only until there's bike physics. Ironclad Bastion and Forge Volt-E have no team yet.
- Tow and mechanic NPC cars (`TowService`, `MechanicService`) still use their own box cars.
