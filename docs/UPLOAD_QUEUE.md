# Upload queue

Finished models no longer wait here, they go up without asking (Kendrick, 2026-12-14). Everything else still needs a yes. Uploads are permanent and go on their account, so nothing in this table has been uploaded. Until then the game uses stand-ins.

| Asset | File | Where it shows up | Stand-in today |
| --- | --- | --- | --- |
| 53 shirt textures | `assets/clothing/shirts/*.png`, list in `assets/clothing/manifest.json`, ids go in `shirtId` in `Outfits.luau` | Clothing locker | Solid body colors plus gear |
| 32 pants textures | `assets/clothing/pants/*.png`, same list, ids go in `pantsId` | Clothing locker | Solid body colors |
| Fire Station 1 block without rails across the bays | Needs a re-export first | Fire Station 1 | Frame and glass rebuilt as parts (`REBUILD` in `tools/map/build_mesh_blocks.js`, remove it after the upload) |
| Forge Vanguard patrol SUV | `assets/vehicles/fbx/forge_vanguard.fbx` | GPD and CSHP SUVs | Code-built SUV |
