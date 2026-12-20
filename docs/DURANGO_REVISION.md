# Durango revision brief

From Kendrick, 2026-12-19. This is the acceptance standard for the Danton Mesa Pursuit. Text below is as sent.

OCEAN COUNTY — DODGE DURANGO VEHICLE MODEL REVISION
Corrective art direction for Claude Code and Blender

The attached three renders show the current Dodge Durango police SUV. It is a reasonable first pass, but it is not ready to become a production vehicle or the standard for the rest of the Ocean County fleet. The primary problem is the model geometry, not lighting, scenery, or missing police decals. It currently reads as a generic SUV with Durango-like details attached to a soft, distorted body.

Revise the existing Blender model and generation workflow. Do not simply add more accessories, increase subdivision, change the camera, or produce a prettier render of the same incorrect mesh. Preserve useful existing work, but rebuild individual components where necessary.

1. REFERENCE ACCURACY AND PROPORTIONS

- Establish which Dodge Durango model year/generation the vehicle is intended to represent. Use the existing project references and choose a consistent police-package configuration. Do not combine incompatible generations of the headlights, grille, bumper and body.
- Obtain clear, preferably straight-on photographic references of the intended Durango from the front, side, rear, and front/rear three-quarter angles. Find side-profile or dimension references to establish wheelbase, overall length, height, width, wheel diameter and overhangs.
- Set up aligned reference planes in Blender. Match the silhouette in orthographic views before changing small details. Compare wheel centers, wheel arches, hood length, roofline, windshield angle, pillars, door proportions, beltline and rear hatch against the references.
- The current model looks unusually soft and elongated in side view, almost like a crossover/wagon rather than a muscular Durango. The cabin, hood, fenders, side profile and rear quarters need more deliberate, recognizable proportions. Correct the actual mesh rather than compensating with the camera.
- Preserve the fictional Ocean County identity and its original liveries. Do not use ripped or unlicensed meshes from existing games.

2. BODY SURFACE AND TOPOLOGY — HIGHEST VISUAL PRIORITY

- The white body looks melted or inflated, with uneven highlights, wavy surfaces and apparent dents along the doors, front fenders and rear quarters. These are visible in all three supplied renders, especially the broad side panels and front bumper.
- Replace amorphous transitions with controlled automotive surfacing: broad clean panel surfaces, deliberate shoulder and character lines, defined wheel-arch shoulders, and appropriately crisp transitions between the hood, fenders, doors and bumpers.
- Check the underlying mesh, normals, smoothing, subdivision/support loops, bevels and modifier order. Diagnose the cause of surface distortion rather than assuming smooth shading or additional polygons will fix it.
- Use clean topology appropriate to the shape, even edge spacing around openings and consistent curvature. Remove unintended pinching, ripples, shading artifacts, intersections and asymmetry. Use controlled supporting edges and suitable normals rather than indiscriminately smoothing everything.
- Inspect the base model in neutral clay and reflective materials under studio lighting. The reflections should flow smoothly across intentionally shaped panels without waves or accidental bumps.

3. WINDOWS, PILLARS AND DOORS

- The most obvious side-profile error is that the front and rear passenger windows appear to form one uninterrupted black sheet. The separation between the two doors does not continue through the glass. It makes the vehicle look unfinished.
- Build properly proportioned separate front and rear door glass, a clear B-pillar, the correct C-pillar and rear-quarter glass, and accurately shaped A/D pillars for the selected Durango generation. Use appropriate black window surrounds and trim.
- Match the shape, taper and thickness of the windshield, door windows and rear glass to the reference photos. The quarter windows should not look like arbitrary rounded holes in the body.
- Define the door openings and frames as consistent geometry. The current door gaps are thick, irregular black curves that snake around the body and sometimes appear to terminate awkwardly or continue into the wrong panel.
- Make panel seams narrow, consistent and physically plausible, following actual hood, door, fender, bumper and liftgate boundaries. They should read as shallow recessed gaps or appropriately modeled panel separations, not thick black lines drawn over the paint.
- Align the door handles to their respective doors and sculpt/recess them appropriately. Verify that the windows, seams, handles and body creases make sense together.

4. FRONT FASCIA

- The current nose has a broad featureless hood, simplified grille, cartoon-like projector circles and uneven outlines. The headlamps, grille, bumper and hood do not look like parts engineered together.
- Match the reference Durango's hood contours, grille proportions, headlight housing shape, bumper openings, lower intake, and front fender transitions for the selected generation.
- Replace the flat black headlight inserts and exposed-looking circular bulbs with properly recessed housings, coherent lens geometry, internal projector/reflector details and restrained LED accents. The lamps should look plausible when switched off, not only when emitting light.
- Recess the grille into the front structure and give it a credible frame, consistent mesh pattern, depth and backing. Ensure all light modules fit inside or onto their intended mounts rather than floating over openings.
- Correct the hood shut lines and the abrupt black line descending beside the headlight. Each seam should correspond to an actual panel boundary.

5. PUSH BUMPER AND POLICE EQUIPMENT

- The push bumper is disproportionately bulky, tall and rounded; the upright bars resemble large curved rubber tubes. It dominates the front of the SUV and makes it look toy-like.
- Reference real Durango-compatible police push bumpers for proportion and shape. Redesign it with appropriately sized structural uprights, crossbars, protective pads and mounting brackets; ensure its position makes sense relative to the front bumper, grille and headlights.
- Keep the lightbar, grille lights, spotlight, antennas and other equipment accurately scaled and mounted. The current roof lightbar looks like exposed colored rectangular blocks; give it a coherent housing, lens sections, mounts, and realistic unlit materials.
- Verify front/rear emergency light visibility and mount placement. Ensure the spotlight is properly attached adjacent to the driver's A-pillar and does not intersect the mirror or body.
- Keep equipment modular: marked, slicktop and unmarked variants should share one base body without forcing a separate vehicle rebuild. Preserve independent, manual in-game emergency light and siren controls.

6. WHEELS, WHEEL ARCHES AND STANCE

- The current tires look overly smooth and visually heavy, and the wheels lack convincing depth. The wheel arches, fender clearance and stance need to be checked against references.
- Correct tire diameter, wheel width, offset, axle positions and ride height relative to the chosen police-package Durango. Ensure realistic clearance when steering or moving through the intended suspension range.
- Improve tire sidewalls, restrained tread detail, steel wheel shape, hub centers, lug detail and recessed openings. Use materials and normal maps for fine details where full geometry is unnecessary.
- Correct rocker panel/side step geometry and underbody visibility. Wheels should neither intersect the body nor look artificially sunk into it.

7. REAR FASCIA

- The rear is more recognizable than the front because of the Durango-style continuous taillight motif, but its execution is still stylized and flat. The lamps resemble a thick glowing graphic applied to the body.
- Match the shape of the rear light housings, liftgate, rear glass, spoiler, plate recess, rear bumper and lower trim to the chosen model year. Make the lightbar motif part of a coherent lamp assembly with lens depth and separate brake/turn/reverse functions where appropriate.
- Reduce excessive emissive brightness in the unlit state. Use distinct unlit and lit render tests rather than treating the taillights as permanently glowing outlines.
- Rework the irregular rear quarter/bumper seam, hatch outline, lower valance and exhaust integration. Verify the rear hatch has a physically plausible opening and panel boundaries.

8. MATERIALS AND INTERIOR

- The current body paint and glass read more like shiny molded plastic than automotive surfaces. Use appropriate automotive paint roughness and controlled reflections, distinct matte/textured exterior plastics, rubber, glass, painted metal and chrome or steel where justified.
- Do not use very dark glass to hide a missing or badly aligned interior. Provide a coherent basic cabin with dashboard, seats, steering wheel, instrument cluster, center console and police partition as appropriate, scaled to the game's avatar and driving camera.
- Design materials for actual Roblox import and lighting, not just Blender's renderer. Keep mesh/material counts and texture sizes sensible for a multiplayer mobile-compatible game.
- Add original police liveries only after the body and equipment have been corrected. A livery cannot conceal inaccurate geometry.

9. REVISION AND VISUAL ACCEPTANCE WORKFLOW

Work in the following order:
A. Preserve the current model as a comparison checkpoint and inspect the existing .blend file, procedural scripts and modifiers.
B. Collect a consistent reference set and establish scale, wheelbase, body proportions and major component positions.
C. Fix the main silhouette and body surfacing in a neutral clay material. Do not add accessory detail until this stage is acceptable.
D. Correct glass divisions, pillars, panel gaps, front/rear fascia, wheel arches and wheels.
E. Refine modular police equipment, materials and interior.
F. Render and inspect the revised model. Correct problems found, then render again.
G. Verify the model's import and appearance in Roblox Studio, including A-Chassis integration where applicable.

For each revision, capture true orthographic front, side, rear and top views, plus front and rear three-quarter views with a reasonable focal length. Compare these to matching photographic references and the original renders. Also inspect close-ups of the window pillars, door seams, wheel arches and front fascia. Render with lights off and with emergency lights active. A flattering wide-angle render alone is not acceptance evidence.

Use Blender's existing tools and scripts, the configured LLM Council and image-capable review tools where available. Ask the Council to assess actual renders against the reference set, rather than reviewing only the script that generated the mesh. If the existing procedural modeling approach cannot produce clean automotive surfaces, change the modeling approach or consider a suitable properly licensed base mesh after reviewing its quality, license and suitability. Do not persist with an inadequate technique simply because it already exists.

For Roblox, preserve sensible geometry budgets, stable wheel pivots, correct axes/scale, separate chassis and visual systems, modular lighting and simple collision proxies. Do not sacrifice the correct silhouette to meet arbitrary polygon targets; optimize invisible parts and fine surface detail first. Keep edit-ready Blender files and reproducible generation scripts.

Acceptance criteria:
- Recognizably a Dodge Durango of a consistent generation from front, side and rear, not a generic police SUV.
- Clean automotive surfacing without unintended dents, ripples or melted-looking geometry.
- Correctly divided side windows, credible pillars and consistent panel gaps.
- Correctly proportioned fascia, lights, wheels, stance and police equipment.
- Convincing materials in neutral lighting and actual Roblox lighting.
- Properly scaled and optimized for the intended chassis, game characters and mobile/PC use.
- Verified screenshots of the revision from multiple angles, with remaining limitations documented honestly.

Do not stop at a critique or plan. Make the corrections, visually review the result and continue iterating until the model meets the art direction. This is a quality-control revision of the current asset, not a request to restart the game or rebuild unrelated systems.

---

# Claude's diagnosis and rebuild spec, 2026-12-19

**Checkpoint:** old body is commit `b85c463`, renders in `docs/previews/mesa_v2_checkpoint/`. It was accepted too early.

**Why the panels ripple:** `danton_mesa.py` builds the body as one distance-like field. `side()` adds the door scoop, rear haunch, front haunch and arch swell as overlapping Gaussian bumps, so the real surface is wavy. Normals are sampled from that same field, so they show the waves faithfully. More polygons or smoothing can't fix it. Seams, windows and lamps are outlines cut into the skin afterward, so they wander and don't follow panels. The old script stays until the new one passes.

**New method:** a fresh `tools/blender/danton_mesa_v3.py` plus a saved `.blend`.
1. Vehicle: 2021 to 2024 Durango Pursuit, one generation only. 5.10 x 1.92 x 1.80 m, wheelbase 3.04 m; check against a published spec.
2. One low-poly control cage per side, mirrored, modeled on the car's real feature lines: beltline, shoulder crease, sill, arch lips, A to D pillars, hood edge and creases, bumper breaks. Catmull-Clark subdivision with support loops and edge creases. Few control points, evenly spaced. No fields, no bumps.
3. Split the cage into real panels along real boundaries: hood, fender, front door, rear door, quarter, roof, liftgate, two bumpers. Each has a small return edge, so a 4 to 5 mm gap is real geometry over a dark backing.
4. Doors have frames. Front glass, rear door glass and quarter glass are three separate pieces, with a black B-pillar and body-colour C and D pillars.
5. Lamps, grille and intakes are recessed housings behind lenses, seated in openings modeled in the cage.
6. Police kit is modular objects on one base body: marked, slicktop, unmarked.

**Gates (stop and fix before moving on):**
- A. Orthographic side, front, rear, top silhouettes over photos: hubs, arches, roofline, pillars, belt within about 2 cm.
- B. Clay plus zebra-stripe reflection renders: stripes run smooth over every panel. No police kit yet.
- C. Glass, pillars, seams, fascias, wheels: close-ups.
- D. Kit, cabin, materials: lights off and lights on.
- E. Studio import, day and night, in our vehicle chassis.
Claude looks at every gate's renders itself, and runs the LLM Council on the renders at B and D.

**If gate B fails twice,** look for a properly licensed base mesh, check licence and quality, and bring the choice to Kendrick before using it.

## Progress
- **Gate A, proportions: passed 2026-12-19.** Panel edges drawn through solved cameras over 7 photos: 361 points, mean miss 0.83 cm, 91% within 2 cm, worst 6.3 cm. Many of those points also shaped the model, so it's a fit, not independent proof. No square-on photos were found. Renders in `docs/previews/mesa_v3/ortho_*.jpg`. Known misses: rocker and front lip hang too low. Tires are 255/60R18 per the Stellantis fleet sheet.
- **Gate B, surfaces: passed with conditions 2026-12-19** (lead review plus LLM Council on the clay and zebra renders). The clay is clean in front 3/4, rear 3/4 and side. Reflections on the game mesh still zigzag at the rear pillar, both bumper corners and the hood crease; they run clean on the finer copy. About 23,400 triangles for the body against a 12,000 target, 44,456 for the whole file. Width is 1 to 3 cm over published. The front lip still misses by up to 5 cm at its far end.
- **Council verdict:** go to gate C with the conditions below. Biggest risk: spending on smoothness nobody sees while the face of the car stays blank. The fascia, lamps and wheels decide whether it reads as a Durango. Dissent: the bumper bright spots could look like dents in gloss black, so check them in gloss before gate D.

### Gate C brief (next)
Continue `tools/blender/danton_mesa_v3.py`, same method, no booleans.
1. Conditions from B: bake a normal map from the fine surface onto the game mesh so highlights run clean, rather than adding triangles. Soften the rear bumper corner's two bright spots and the closed rings at the front corner. Fix the windshield's lower corner sliver, the spoiler ends and the tail lamp edge.
2. Budget: 45,000 triangles for the finished vehicle with police kit and cabin. Tires from 16,800 down to about 6,000 for all four, with tread depth in the normal map and the shoulder blocks kept in the outline. Cut hidden inward edges and seam backing.
3. Front: recessed black grille with real mesh depth and a surround, headlamps with housing, two projectors and the running light outline behind clear lenses, lower intake with bar and mesh, fog pockets with lamps. No Dodge name or logo.
4. Rear: full-width lamp bar with inner depth, plate recess, reflectors, exhaust tips.
5. Glass: separate panes with thickness, black edge band, rubber seals, dark pillars. Roof rails, mirrors, handles, wipers.
6. Wheels: black steel pursuit wheels with vents, lug nuts and a small center cap, seated properly in the tire.
7. Evidence: clay and gloss black, front 3/4, rear 3/4 and side, close crops of lamp, grille, wheel, tail lamp, beside Kendrick's k1 to k4 photos. Stop for review.
Blender rule: record each PID, stop only that one, time limit on every run. Never kill by image name (it closed Kendrick's own Blender on 2026-12-19).

### Gate C review, 2026-12-19: passed with fixes (lead looked at gloss front, rear and the photo sheet)
Reads as the real car from front and rear. 41,880 triangles. Not yet seen in Roblox.
Fix first in gate D:
1. Tires and wheels are the weakest part. Rim too small in a tall truck tire, big gap in the arches, so the car looks lifted. Match k1 and k3: larger rim, lower sidewall, road tread with small shoulder blocks, wide flat silver center cap, less arch gap.
2. Jagged highlights over the headlamp and the wavy line from headlamp to side marker. Rework that corner's surface. If the baked normal map causes the ragged edges, leave it off the paint.
3. Arch lips and sills are light grey and read as add-on trim. On the black car they are nearly body color.
4. Tail lamps: wider, brighter red bar, as in k2. DANTON letters readable.
5. Budget goes to 55,000 for the finished police car (Striker is the reference for parts and cost in game; check its count first). Save triangles in tires, hidden mesh and seals.
Then gate D as written: push bar, light bar, spotlights, cabin, see-through glass, CSHP paint, lights off and on, LLM Council on the renders. Then Studio.

### Gate C2, 2026-12-19: passed (lead looked at side, rear and the photo sheet)
Stance, wheels, front corner and dark trim fixed. 43,476 triangles; the finished Striker is 39,042. Carried into gate D: grey window bands, tail bar middle, ragged door and rear-corner highlights, no underbody. Still not seen in Roblox.

### Gate D, 2026-12-19: built, lead saw day front, rear, side and night front. Not in Roblox yet
54,669 triangles. Wiring notes: `docs/previews/mesa_v3/HANDOFF.md`.
Lead notes: tires are too dusty grey for a car this clean (darken, keep the tread). Fender HIGHWAY PATROL washes out in side sun (raise roughness on the lettering). Glass could be darker. Paint is satin, the photos are gloss.
Still to do, in order:
1. LLM Council on the renders, then those fixes.
2. `build.py -- --luau`, STYLES entry and CSHP_SUV row, look at it in Studio Edit with lights off and on.
3. Package rules. Lead's plan: keep the standard printed car plus Unmarked; K-9, Supervisor and Traffic get their own printed sheets later; hide Ghost on this car. Brighter `brakeOff` for this style only.
4. Upload once permissions are on, then drive test: wheel clearance, seat, frame rate.

### In Studio, 2026-12-20: look approved by the lead
Council verdict on gate D: go, surface fixes only. Done: black window surrounds and tires, darker glass, calmer lamps and center caps, glossier paint, metallic silver doors, roof bar as separate `Bar_` meshes. 54,645 triangles.
Seen in Studio Edit on a plain slab, Regular and Unmarked, day and night. The night lamps were forced on by hand, so flashing and beams weren't tested. `docs/previews/mesa_v3/studio_*.jpg`.
Left: upload (needs permissions), then drive test. The fender's HIGH is weak in direct side sun in Blender, fine in Studio.
