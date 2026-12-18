# Vehicle realism pass (plan, 2026-12-18)

Kendrick's ask (2026-12-18): the vehicles look too clean, polished and fake. They need real texture: tires with tread, lettering that looks printed on the body, not pasted on. He asked for textures, so vehicle texture uploads are a yes for this pass (still blocked by the Studio asset permission, see PROJECT_STATUS).

Applies to every finished vehicle: Danton Striker (GPD, CSHP, SBI, OCSO), Forge Medix, Keystone Guardian, then the Vanguard, Tahoe and Silverado as they get built.

## What's wrong now
- Paint, trim and rubber are flat single colors with SmoothPlastic. No grain, no roughness change, no wear. Reads as a toy.
- Tires are smooth cylinders. No tread blocks, no sidewall lettering.
- Lettering, crests and stars are SurfaceGuis on invisible flat parts. On curved doors they float, they ignore lighting, and they look like stickers.
- The Studio preview stage has flat light and a grey baseplate, which makes it look worse than in game.

## Plan, in order
1. **Printed liveries.** Stop drawing text with SurfaceGuis on the meshes. In Blender, UV-unwrap the body panels that carry livery (doors, box sides, trunk, roof) and bake one texture per livery: the door slab, stripes, lettering, crest and star, all in the image. Put it on the body with a SurfaceAppearance (ColorMap plus a light NormalMap and RoughnessMap) so the print takes the body's shading and reflections. Check if SurfaceAppearance tint (AlphaMode TintMask) lets the paint color stay a per-vehicle setting so GPD, CSHP, SBI and OCSO can share one Striker mesh with different texture sets. The roof unit number can stay code-drawn or come from a small set of baked numbers.
2. **Tires.** Model real tread blocks and grooves on the tire (a pursuit tire for cars, an all-terrain or highway tread for the trucks and ambulance), plus a NormalMap for sidewall lettering and fine rubber grain. Rims: slight brushed or painted-steel texture, lug nuts.
3. **Paint and materials.** SurfaceAppearance on Paint with a subtle roughness map (orange peel, not mirror shine) and very light grime near the sills, wheel arches and lower bumpers. Trim gets textured black plastic. Glass gets a faint tint gradient. Chrome stays clean but less mirror-like.
4. **Small real details** where they're missing: panel gap lines in the texture, door handle shadows, a fuel door, badges, antennas, a push-bar texture.
5. **Check in real light.** Look at each vehicle in the actual game map, daytime and night, not only on the stage. Update the preview stage lighting so screenshots match the game.

## Budget and rules
- Keep triangles under each model's current budget plus about 10% for tread.
- One texture set per livery, 1024 square unless the box trucks need 2048. Log every uploaded image id in `assets/vehicles/uploaded.json`.
- GPD never gets the county crest or a star (ART_RULES).
- Agree the look with Kendrick on one vehicle first (the sheriff Striker), then roll it out.
- Delegate the Blender work to Sonnet agents with a written spec; review renders and do the code here.

## Start here next week
1. Get the Studio asset permission on and upload the waiting ambulance and sheriff Striker meshes (`assets/vehicles/fbx/`).
2. Do step 1 and 2 on the sheriff Striker only, show Kendrick, then roll out.
