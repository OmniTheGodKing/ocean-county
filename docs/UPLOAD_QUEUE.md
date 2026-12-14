# Upload queue

Finished assets waiting for Kendrick's yes. Uploads are permanent and go on their account, so nothing here has been uploaded. Until then the game uses stand-ins.

| Asset | File | Where it shows up | Stand-in today |
| --- | --- | --- | --- |
| 53 shirt textures | `assets/clothing/shirts/*.png`, list in `assets/clothing/manifest.json`, ids go in `shirtId` in `Outfits.luau` | Clothing locker | Solid body colors plus gear |
| 32 pants textures | `assets/clothing/pants/*.png`, same list, ids go in `pantsId` | Clothing locker | Solid body colors |
| Fire Station 1 block without rails across the bays | Needs a re-export first | Fire Station 1 | Frame and glass rebuilt as parts (`REBUILD` in `tools/map/build_mesh_blocks.js`, remove it after the upload) |
| GPD working room furniture: 2 desks, office and side chairs, 2 filing cabinets, locker, storage shelf, bench, cork board, whiteboard, vending machine, bin, ceiling light, plus carpet and ceiling tile textures | `tools/blender/props/police_set.py` output, needs an export for upload | Office, briefing, sergeant, lockers, evidence, break room | Part furniture |
| GPD front desk and lobby props | `tools/blender/props/lobby.py` output | GPD lobby | Part furniture |
| Forge Vanguard patrol SUV | `assets/vehicles/fbx/forge_vanguard.fbx` | GPD and CSHP SUVs | Code-built SUV |
