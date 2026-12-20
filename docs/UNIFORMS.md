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

## GPD officer, fourth version (2026-12-20)
Kendrick's calls, for every police uniform. They beat the design sheets:
- Gun on the **right side** of the belt, grip back. Taser on the **left side**, grip forward for a cross draw, Taser 10 shape. Not on the leg, not on the front. Clipping into the arms is fine.
- Body camera copies the Axon shape and sits in the **center of the chest**, not the stomach.
- Magazines and cuffs on the belt in open holders where you can see them (check 09 and Rhino holsters, not looked at yet). No magazines on the vest when they are on the belt. No mystery pouches. No flashlight.
- No brand names on anything.

7,998 triangles. **Seen in Blender only**, not in Studio yet. Waiting for Kendrick's okay before the other agencies.

## GPD officer (2026-12-19, second version)
- 8,316 triangles, 8 meshes, 3 texture sets. Build: `tools/blender/uniforms/gpd_officer.py`, output `assets/uniforms/gpd/`.
- **Seen in Studio Edit** on the plain R15 avatar, standing, two running poses and sitting (`docs/previews/uniforms/gpd_studio_*`). Shirt, trousers and gear line up, folds and knees bend fine.
- **Small clips:** the holster sinks into the thigh when sitting. Cargo pockets stick out a bit far.
- **Not tested:** in the game (locker, seats, real play), other body shapes and scales, downtown lighting. Gold went yellow-green in the test place's blue shade, so judge the color downtown.
- **Nameplate** is blank: the game writes the display name there (position in the manifest).
- **To wear it in game:** the shirt, trousers and gear need uploads. Shirt and trousers need Kendrick's yes, and asset read/write must be on in Studio.
- **Preview:** `node tools/studio/vehicle_preview.js <temp> assets/uniforms/gpd/gpd_gear.glb`, rojo build, then `UniformStage.show(CFrame, manifest.nodes, shirt, pants)` in Edit.
- **Other agencies:** add a config block in `gpd_officer.py`; each needs its own patch and badge drawing. Coats, hats and the hi-vis vest are not built yet.

## GPD officer v5 (2026-12-20)
Safariland style duty holster (shell, hood, thumb release, belt drop) with a Glock 17 shape pistol on the right belt side, grip back. Open top double mag holder and open top cuff case with the cuffs showing. Taser left (cross draw), chest cam, no vest mags, no flashlight. 9,070 tris, Blender only, not in game, not uploaded. Previews in docs/previews/uniform_gpd_v5.
