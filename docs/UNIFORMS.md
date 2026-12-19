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

## GPD officer, first version (2026-12-19)
Seen by the lead in Blender renders only (`docs/previews/uniforms/gpd_vs_design.jpg`). Not in Studio, not in the game, waiting for Kendrick's look. 9,414 triangles, 6 meshes. Build: `tools/blender/uniforms/gpd_officer.py`, output `assets/uniforms/gpd/`.

Fix next:
- Black gear is greyer and flatter than the design; pistol and holster need some shine.
- Cargo pockets are painted on and nearly vanish. Give them real depth. Trouser cuffs are too thick.
- Boots: narrower toe, visible laces and heel.
- Sleeve patch a little smaller and lower. POLICE lettering bolder, no stripes in the gold.
- Right forearm brushes the pistol grip; holster touches the thigh when the leg swings.
- Coiled cord is 2,960 triangles. Cut it.
Then: Studio check of template alignment, walking and sitting, other body shapes. Clothing uploads need Kendrick's yes.
