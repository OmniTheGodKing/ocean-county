# Map models

The new map is mesh buildings from a modular kit, replacing the blocky Part buildings in `tools/map/kit.js`. Downtown is done: 45 buildings in 12 blocks, 776,368 tris, 418 meshes, largest 19,498. GPD HQ and the town square are custom Part builds and stay that way for now.

## Scale

Judged beside a Roblox player, not in real metres. Everything is laid out in the original units (12-stud module and floor) and grows 4/3 on the way out, so a module and a floor are 16 studs in the game. Road widths don't grow. The scale is `S` in `tools/map/build_downtown.js`, which writes `tools/blender/map/cells.json` (scale plus the shift of each block) for `assemble.py`. After changing it: run the generator, run the assembly, then update `PLOT_SCALE` and the river numbers in `DowntownMap.luau`, and `SCALE` in `Vehicles.luau` if cars should follow.

## Pipeline

1. **OpenStreetMap streets and footprints.** Blosm 2.9.0 imports downtown Greensboro NC (bbox -79.7965,36.0690,-79.7875,36.0762). Blender's Allow Online Access is off, so the extract was downloaded separately and imported as a file. Raw file is in `.tools/blosm/osm` (gitignored).
2. **Kit.** `tools/blender/map/kit.py` builds 30 pieces, module 12 studs wide, floor 12 studs.
   ```
   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup --python tools/blender/map/kit.py -- --check
   ```
3. **Block layout.** `block_main_cedar.py` and `blocks_downtown.py` (the other 11 blocks) in `tools/blender/map` pick which real footprint goes where (or let `assemble.py` match an unused one of the right size), floors, street sides and colors. Widths are the real ones snapped to modules. Depths are trimmed.
4. **Assembly.** `tools/blender/map/assemble.py` runs Buildify's `building` node group to place modules, then a facade pass picks street, alley and party-wall pieces and drops hidden ones. Run it on `greenville.blend`, which holds the OSM import and Buildify:
   ```
   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b tools/blender/map/greenville.blend --python tools/blender/map/assemble.py
   ```
   The street grid stays the one from `tools/map/downtown.js`. The real streets only guided block sizes.
5. **Output** in `assets/map/blocks/`:
   - `kit.json`
   - `<block>.json` (placements, colors, collision boxes, signs)
   - `<block>.glb` (the export for upload)

## Module rules

- Module is 12 studs wide, floor is 12 studs.
- Buildify settings that matter:
  - Offset from pillar 0.
  - Randomize floor numbers on, with min = max.
  - Floors + 1, because Buildify counts the roof edge.
- Each building gets a simple invisible box for collision.

## Adding a block

1. Add an entry to `BLOCKS` in `blocks_downtown.py`, in layout units: lots, floors, street sides, colors.
2. Run the kit check and the assembly again.
3. It writes the block's `.json` and `.glb` to `assets/map/blocks/`.
4. Review it in Studio (below).

Upload it only after Kendrick has reviewed it (below).

## Getting a block into the game

1. Ask Kendrick first: uploads are permanent, on his account. Check `assets/map/blocks/assets.json` so nothing goes up twice.
2. Upload the `.glb` with `open_cloud_invoke` (assetType Model) from a Studio window with "Ocean County: Prototype V1" open (place 84191191789298). Local files can't hold MCP permissions. `assets/map/blocks` is an approved folder there.
3. Put the asset id in `assets.json`, then run `node tools/map/build_mesh_blocks.js`. It writes `src/server/MeshBlockData.luau`.
4. Play test and look for "12 of 12 mesh blocks in place" in the output.

If a `.glb` changes, it needs a new upload and a new id. The loader rejects a block whose mesh sizes don't match the data.

The importer turns the whole model, stores every mesh facing backwards (180 degrees) and drops the colors. `MeshBlocks.luau` fixes all three.

## Reviewing in Studio

`tools/map/studio/preview.project.json` builds a separate review place with the current downtown plus the mesh blocks. Always build it to a temp path, never to a game file:

```
rojo build tools/map/studio/preview.project.json -o <temp path>.rbxlx
```

In that place, run this from the command bar:

```
require(game.ServerStorage.BlockPreview).build()
```

It makes the meshes in memory, all 12 blocks in about 12 seconds. Pass `{ only = "main_cedar" }` for one. Nothing is uploaded and nothing is saved in the place.

Checked in Studio on 2026-12-13: triangle count matches Blender, no building overlaps a road or sidewalk, and the whole area was looked at from above, with street-level shots on Main St, at City Hall, the fire station, the garage and the courthouse. Shots are `docs/map/downtown_x133_*.jpg`. The older `block_main_cedar_*.png` are Blender renders at the first scale.

## Known limits

- Upper floors have three window types, so there is little variety.
- Colors are flat.
- Offices alone is 44,280 tris.
- `window_bay`, `window_pair` and `window_wide` are slightly over the tri targets I set: 252, 312 and 212 against 220, 260 and 200.
- Buildify's license terms are not checked yet. Only its node group is used, and its sample meshes are not exported.
- The OpenStreetMap credit is at the bottom of Help (F1) > first tab. Keep it: the data license needs it.
- Players see the old Part buildings for a moment at server start while the meshes download.

Licenses are listed in `docs/DEPENDENCIES.md`.

## Furniture and the GPD lobby

Stand-ins are made by `tools/map/furniture.js` and tagged with a `PropId`. `PropMeshes.luau` covers them with uploaded models.

1. Model and bake: `blender -b --factory-startup --python tools/blender/props/police_set2.py -- <bake folder> render bake`. Front faces -y in Blender, origin on the floor in the middle, and anything off center has to sit where the stand-in has it.
2. Write a `scene.json` in the bake folder listing the pieces (`{ "groups": { "sofa": { "tex": "Rest", "at": [[0,0,0,0]] } } }`).
3. `node tools/studio/export_props.js assets/map/blocks/<set>.glb <bake folder>`. 20 MB at most per file.
4. Add the PropId to `RULES` in `PropMeshes.luau`.
5. Look before uploading: `node tools/studio/preview_swap.js <temp folder> <bake folder> <set>`, build that folder with rojo, run the swap in Edit mode (line at the top of the file).
6. Upload once (finished models don't need a yes, see ART_RULES), put the id in `gpd_assets.json`, run `node tools/map/build_props.js`.
