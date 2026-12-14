# Map models

The new map is mesh buildings from a modular kit, replacing the blocky Part buildings in `tools/map/kit.js`. Only one block is done so far: Main/Cedar (Cedar St, Main St, College Ave, Market St). The rest of the map waits on Kendrick's review.

## Pipeline

1. **OpenStreetMap streets and footprints.** Blosm 2.9.0 imports downtown Greensboro NC (bbox -79.7965,36.0690,-79.7875,36.0762). Blender's Allow Online Access is off, so the extract was downloaded separately and imported as a file. Raw file is in `.tools/blosm/osm` (gitignored).
2. **Kit.** `tools/blender/map/kit.py` builds 24 pieces, module 12 studs wide, floor 12 studs.
   ```
   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup --python tools/blender/map/kit.py -- --check
   ```
3. **Block layout.** `tools/blender/map/block_main_cedar.py` picks which real footprint goes where, floors, street sides and colors. Widths are the real ones snapped to modules. Depths are trimmed.
4. **Assembly.** `tools/blender/map/assemble.py` runs Buildify's `building` node group to place modules, then a facade pass picks street, alley and party-wall pieces and drops hidden ones. Run it on `greenville.blend`, which holds the OSM import and Buildify:
   ```
   "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b tools/blender/map/greenville.blend --python tools/blender/map/assemble.py
   ```
   The street grid stays the one from `tools/map/downtown.js`. The real streets only guided block sizes.
5. **Output** in `assets/map/blocks/`:
   - `kit.json`
   - `main_cedar.json` (placements, colors, collision boxes, signs)
   - `main_cedar.glb` (the export for upload)

## Module rules

- Module is 12 studs wide, floor is 12 studs.
- Buildify settings that matter:
  - Offset from pillar 0.
  - Randomize floor numbers on, with min = max.
  - Floors + 1, because Buildify counts the roof edge.
- Each building gets a simple invisible box for collision.

## Adding a block

1. Copy `block_main_cedar.py` as the starting point. Pick the footprints, floors, street sides and colors for the new block.
2. Point the `import block_main_cedar as B` line in `assemble.py` at the new file, then run the kit check and assembly again.
3. It writes the block's `.json` and `.glb` to `assets/map/blocks/`.
4. Review it in Studio (below).

Do not add it to `default.project.json` or `src/` until Kendrick has reviewed it and the meshes are uploaded.

## Reviewing in Studio

`tools/map/studio/preview.project.json` builds a separate review place with the current downtown plus the block. Always build it to a temp path, never to a game file:

```
rojo build tools/map/studio/preview.project.json -o <temp path>.rbxlx
```

In that place, run this from the command bar:

```
require(game.ServerStorage.BlockPreview).build()
```

It makes the meshes in memory. Nothing is uploaded and nothing is saved in the place.

Checked so far: it builds, the triangle count matches Blender (103,360), and every mesh is in the right position. Screenshots pending: the display was asleep, so Studio drew nothing. Until then, `docs/map/block_main_cedar_*.png` are Blender renders of the exported GLB, not Studio shots.

## Known limits

- Upper floors have three window types, so there is little variety.
- Colors are flat.
- Offices alone is 44,280 tris.
- `window_bay`, `window_pair` and `window_wide` are slightly over the tri targets I set: 252, 312 and 212 against 220, 260 and 200.
- Buildify's license terms are not checked yet. Only its node group is used, and its sample meshes are not exported.
- The OpenStreetMap credit "© OpenStreetMap contributors" is not in the game yet. It must show somewhere players can find it before a map based on this data ships.
- Nothing is uploaded and the game still loads the old block. Uploading needs the asset:read and asset:write toggles in Studio's Assistant Settings > MCP Permissions, plus an approved upload folder. Then DowntownMap/Rojo needs the asset ids.

Licenses are listed in `docs/DEPENDENCIES.md`.
