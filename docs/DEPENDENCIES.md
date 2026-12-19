# Dependencies

| Name | Version | Source | License | Where | Local changes |
| --- | --- | --- | --- | --- | --- |
| ProfileStore | see `vendor/ProfileStore/SOURCE.txt` | github.com/MadStudioRoblox/ProfileStore | Apache-2.0 (`vendor/ProfileStore/LICENSE`) | `vendor/ProfileStore` | none |
| A-Chassis | planned | | MPL-2.0 | not added yet | |
| OpenStreetMap data | extract for bbox -79.7965,36.0690,-79.7875,36.0762 (downtown Greensboro NC) | OpenStreetMap, downloaded separately | ODbL 1.0 | raw file in `.tools/blosm/osm` (gitignored); footprints also inside `tools/blender/map/greenville.blend` | Credit "© OpenStreetMap contributors" must show in game before a map based on it ships. Not added yet. |
| Blosm | 2.9.0 | Blender add-on | GPL-3.0 | tool only, used in `greenville.blend`, not shipped | Extract imported as a file because Blender's Allow Online Access is off |
| Montserrat Black | see `tools/blender/fonts/README.txt` | Google Fonts family, copied from the Roblox install | OFL | baked into livery and tire textures | none |
| Montserrat Bold | see `tools/blender/fonts/README.txt` | Google Fonts family, copied from the Roblox install | OFL | baked into the uniform textures (patch and badge letters) | none |
| Oswald Bold | see `tools/blender/fonts/README.txt` | Google Fonts family, copied from the Roblox install | OFL | baked into the uniform textures (POLICE) | none |
| Buildify | 1.0 (Pavel Oliva) | free download | not checked yet | only its `building` node group is used in `tools/blender/map/assemble.py` | Sample meshes not exported |

Dev tools (not shipped in the game) are listed in `TOOLCHAIN.md`.
