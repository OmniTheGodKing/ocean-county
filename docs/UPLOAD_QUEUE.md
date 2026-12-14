# Upload queue

Finished assets waiting for Kendrick's yes. Uploads are permanent and go on their account, so nothing in this table has been uploaded. Until then the game uses stand-ins.

| Asset | File | Where it shows up | Stand-in today |
| --- | --- | --- | --- |
| Second GPD furniture set, 15 pieces | `assets/map/blocks/gpd_custody.glb` (11.6 MB), id goes in `gpd_assets.json` | Armory, booking, cells, interview, break room, garage, and the same pieces in the other interiors | Plain part furniture |
| 53 shirt textures | `assets/clothing/shirts/*.png`, list in `assets/clothing/manifest.json`, ids go in `shirtId` in `Outfits.luau` | Clothing locker | Solid body colors plus gear |
| 32 pants textures | `assets/clothing/pants/*.png`, same list, ids go in `pantsId` | Clothing locker | Solid body colors |
| Fire Station 1 block without rails across the bays | Needs a re-export first | Fire Station 1 | Frame and glass rebuilt as parts (`REBUILD` in `tools/map/build_mesh_blocks.js`, remove it after the upload) |
| Forge Vanguard patrol SUV | `assets/vehicles/fbx/forge_vanguard.fbx` | GPD and CSHP SUVs | Code-built SUV |
