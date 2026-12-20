# Uniforms

Kendrick gave these designs on 2026-12-19 and called the old uniforms garbage. The pictures in `docs/uniforms/` are the target: `design_gpd_ocso.png`, `design_cshp_sbi.png`, `design_fire_ems.png`. They replace the look in `src/shared/Outfits.luau` (flat body colors plus blocky parts). Locker rules, prices and unlocks don't change.

Order: one finished GPD officer, Kendrick looks at it, then the rest reuse the same parts.

## What each one wears
| Agency | Shirt | Trousers | Over it | Marks |
| --- | --- | --- | --- | --- |
| GPD | #0C1425 duty shirt, short sleeves | #000000 cargo | Black carrier, POLICE in gold front and back | GPD bridge and waves shield patch, gold shield badge, gold nameplate. No star, no "Ocean County" |
| OCSO | #233F70 duty shirt | #B1A080 khaki cargo | Navy carrier, SHERIFF in gold | OCSO shield patch, gold five-point star, gold nameplate |
| CSHP | #254D82 duty shirt | #41464E with a black side stripe | Black carrier, STATE TROOPER in white, campaign hat with silver cord and badge | Pines, sun and road shield, silver badge, silver nameplate |
| SBI | #0E2747 polo, gold SBI | #C9B08A khaki cargo | Black field vest, SBI FIELD VEST in gold on the back | ID card on a lanyard, gold badge on the belt, radio on the back of the belt |
| OCFD | Navy button shirt, two pockets | Navy | None. Separate tan turnout coat with lime and silver bands, tan helmet with a black OCFD FIRE front piece | Red and orange maltese cross on chest and sleeves, OCFD FIRE in white on the back |
| OCEMS | Royal blue polo | Navy cargo | None. Separate lime hi-vis vest with OCEMS | White star of life on chest and sleeves, OCEAN COUNTY EMS in white on the back |

Police gear: shoulder mic with coiled cord, body camera, magazine pouches, flashlight, black holstered pistol on the right hip, yellow holstered taser on the left, cuff case, belt pouches, black boots. Fire and EMS: shoulder mic, belt radio, belt with a silver buckle, EMS pouch.

## Notes
- The state sheet says "SCHP colors" under a Carolina State Highway Patrol header. The game uses CSHP, so patches and text say CSHP or the full name.
- Nameplates show the player's own display name, not the sample names.
- The hair in the pictures is the player's own avatar. Uniforms never change hair or face.
- EMS goes from orange to blue with this.

## GPD officer, third version (2026-12-20)
Kendrick said the gun placement, belt gear, taser and "everything else" looked bad, and asked for the Taser 10 design.
- Pistol is upright in a holster strapped to the outside of the right thigh, under the hand. It rides on the upper leg mesh. No cargo pocket on that side.
- Taser follows the Taser 10 shape (no brand name): yellow slab, black ribbed cartridge block, black loop grip. Low sheath, front left.
- Closed magazine pouches and cuff case on the belt, slimmer chest pouches and cargo pocket, smaller body camera.
- 8,862 triangles. **Seen in Blender only**, not in Studio yet. The Studio notes below are for the second version.
- Left to fix: the trousers picture still has the old pocket's shadow painted on the right thigh.
- Waiting for Kendrick's okay on the look before the other agencies.

## GPD officer (2026-12-19, second version)
- 8,316 triangles, 8 meshes, 3 texture sets. Build: `tools/blender/uniforms/gpd_officer.py`, output `assets/uniforms/gpd/`.
- **Seen in Studio Edit** on the plain R15 avatar, standing, two running poses and sitting (`docs/previews/uniforms/gpd_studio_*`). Shirt, trousers and gear line up, folds and knees bend fine.
- **Small clips:** the holster sinks into the thigh when sitting. Cargo pockets stick out a bit far.
- **Not tested:** in the game (locker, seats, real play), other body shapes and scales, downtown lighting. Gold went yellow-green in the test place's blue shade, so judge the color downtown.
- **Nameplate** is blank: the game writes the display name there (position in the manifest).
- **To wear it in game:** the shirt, trousers and gear need uploads. Shirt and trousers need Kendrick's yes, and asset read/write must be on in Studio.
- **Preview:** `node tools/studio/vehicle_preview.js <temp> assets/uniforms/gpd/gpd_gear.glb`, rojo build, then `UniformStage.show(CFrame, manifest.nodes, shirt, pants)` in Edit.
- **Other agencies:** add a config block in `gpd_officer.py`; each needs its own patch and badge drawing. Coats, hats and the hi-vis vest are not built yet.
