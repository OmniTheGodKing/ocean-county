# Art rules

Kendrick's rules for anything modeled, gathered from chat on 2026-12-14 because most of it was never written down. If an older doc disagrees, this wins.

## The bar
- Low-poly or box-built art is not acceptable as final. Rejected twice: the first 21 vehicles and the box-built GPD interior.
- Approved and the standard to match: the GPD front desk and lobby (`tools/blender/props`), and the Forge Vanguard ("fine for now", `tools/blender/forge_vanguard.py`).
- Get the look right first. Triangle counts get trimmed in a later pass (Kendrick, 2026-12-13).
- Judge size beside a Roblox player (5.2 studs tall, 4 wide), never in real metres. Game scale is 4/3 of the layout units.
- Look at renders and compare with real photos after every pass. Fix what's off before moving on. List what you couldn't fix.

## Who models
Opus agents do the modeling. Cheaper models do small things around it (Kendrick, 2026-12-13).

## Mesh rules
- Clean quads. No voxel remesh, no booleans left unapplied, no n-gons on curved panels.
- Vehicle bodies are one half plus a Mirror modifier.
- A real edge loop wherever a color changes, then material on whole faces. Borders straight and clean.
- Sharp edges stay sharp (holding loops or crease). Only round what the real thing rounds.
- Normals outside, Shade Auto Smooth on, no doubled faces, no loose verts.
- Panel seams are shallow inset gaps, never black outline lines.
- Fine detail (grille mesh, lens texture) comes from normal maps.
- Separate, clearly named objects.
- Only things meant to be lit get emissive material. Reflectors and unlit lenses are plain.
- Every mesh under 20,000 triangles (Roblox limit). Vehicles: body under 15,000, about 30,000 to 40,000 total, one wheel mesh used four times.

## Vehicles
- All pillars black so the side glass reads as one dark band. Glass leans inward, the roof is narrower than the beltline, slight bulge over the arches, tires flush with the arches.
- Lights are set into the body. Headlights: dark housing, thin LED strip, lamps under it. Taillights: dark red lens with an LED outline, no solid glowing slab, and no blue lights in them.
- Lightbar low on short mounts. Mirrors on a sail, not floating.
- Fictional brands, no real badges or signature logos.

## Emblems
- Ocean County crest (Kendrick, 2026-12-15): sun over waves in a blue ring, OCEAN COUNTY on top, CAROLINA STATE upright on the bottom. County blue is (0, 98, 155). Master: `docs/previews/crest_a.svg`. County agencies only (OCSO, OCFD, OCEMS); never GPD.
- GPD is a city agency: shield, "Greenville Police Department", no star, no "Ocean County".
- Stars belong to the sheriff (OCSO).

## Interiors
- Working doors (Kendrick's overnight brief, 2026-12-14). This replaces the "just walk-through" note from 2026-12-13.
- Real room layouts and furniture, not shells.

## Never
- No uploading anything unfinished: uploads are permanent. **Finished models go up without asking** (Kendrick, 2026-12-14). Finished means it passed its review passes and was seen in the real room or beside a player. Upload once, log the id, tell Kendrick what went up. Clothing textures and audio still need a yes, and so does publishing the game.
- No copied or ripped assets. Log anything third party in `DEPENDENCIES.md`.
