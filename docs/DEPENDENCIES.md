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

## Audio (lighting pass, Roblox Creator Store, all free)
Used by `src/client/AmbienceController.client.luau`. License: free Creator Store audio, usable in experiences under the Roblox Creator Store terms. Not uploaded or modified by us. Loaded in Studio (ready, length read), but not listened to by a person.

| Asset id | Name | Creator | Use |
| --- | --- | --- | --- |
| 9117064941 | Neighborhood Quiet Suburbs Happy Birds 1 (SFX) | ProSoundEffects | day birds, town |
| 9118752742 | Rural Daytime Ext Birds Tweeting Chirping 1 (SFX) | ProSoundEffects | day birds, rural |
| 9112764040 | Crickets Canyon 1 (SFX) | ProSoundEffects | warm-month night insects (has faint distant traffic) |
| 9126201551 | Waves Long Rolling In Constantly Heavy Surf (SFX) | ProSoundEffects | surf, coastal |
| 9113286782 | Barstow Wind Light Blustery Low Howl 1 (SFX) | ProSoundEffects | wind |
| 9112854469 | Rain On Water 1 (SFX) | ProSoundEffects | rain bed (water-on-water character, not ideal on pavement) |
| 9120015808 | Thunder And Rain 1 (SFX) | ProSoundEffects | thunder (Pro Sound Effects library, free on the Creator Store through Roblox; replaces the unproven MSDLF and TwentyTwoPilots uploads) |

Left empty on purpose: urban hum, industrial hum, traffic. No free clearly licensed asset was found that fit, so downtown and industrial areas are quieter than they should be.
