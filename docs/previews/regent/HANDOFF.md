# Forge Regent Interceptor (GPD): handoff

Nothing here has run in Roblox yet. Numbers are unscaled model studs (times `K` = 4/3 in game), heights from the ground, front is -Z, driver's left is -X.

Files: `assets/vehicles/fbx/forge_regent.{glb,fbx}`, `assets/vehicles/meta/forge_regent.json`, `assets/vehicles/textures/forge_regent/`.
Rebuild: `tools/blender/export_regent.py -- export` (about 6 to 7 min). It pulls in `forge_regent.py` (body), `forge_regent_gear.py` (gear, cabin, livery sheets) and `regent_livery.py` (art), and borrows `danton_mesa_gear.py` and `export_mesa.py` without changing them. Edits to those two can change this car on the next export.

## Size
| What | Studs |
|---|---|
| Length, width, height | 15.57 with push bar, 5.68, 4.57 (roof bar and whips stick up past this) |
| Wheel centers | x +-2.443, y 1.065, z -4.218 front, 4.218 rear |
| Wheel radius, width | 1.065, 0.694 |
| Driver seat | x -1.04 in the model, z -0.02, cushion top 1.57 |
| Rear bench | z 2.75, behind a cage |
| Triangles | 36,470 in the file with one wheel set, 44,654 with all four wheels; largest part 9,726 |

## Parts
- Body: Paint, Glass, Trim, Gloss, Silver, SilverDark, Chrome, Interior, Grille, LampHousing, Reflector, MirrorGlass, LampGlass
- Lamps: HeadLight, SignalFL, SignalFR, BrakeL, BrakeR, ReverseLight, SpotLens
- Roof bar shell: Bar_Trim, Bar_Gloss (feet), Bar_Fixed_Dark, Bar_SilverDark, Bar_BarGlass, Bar_LightWhite (alley and takedown). Same rule as the mesa: delete them all when the bar is off
- Wheels: Wheel, WheelRim, WheelHub (one set at the origin, copied by the game)
- Fixed: Fixed_Amber, Fixed_Dark, Fixed_PushBar, Fixed_Seats, Fixed_Screen
- Livery: Livery_gpd (doors), Livery_gpd_Quarter, Livery_gpd_Rear, plus DecalDoorL, DecalDoorR, DecalRear
- Markers: MarkFront, MarkRear

No TailLens, and no plate: the game adds it. The small red strips on the rear bumper are reflectors and never light up.

## Emergency lights
| Group | Where | Option |
|---|---|---|
| LightRed/Blue_BarInner, _BarOuter | roof bar | bar |
| LightRed/Blue_Front | grille and push bar | grille |
| LightRed/Blue_Side | side runners and mirrors | side |
| LightRed/Blue_Rear | top of rear window and beside the plate | none, always on the car |

Red is driver's side and blue is passenger side, except the runners: they alternate on both sides.

## Livery
Navy (25, 35, 70) and light blue on clear sheets, so the paint color shows through. Both sides have their own art, nothing is mirrored. City shield on the front doors, no star and no county name. The rear quarter between the band and the bumper has room behind the wheel for a unit number, but none is printed and no part marks the spot.

## To add in src/
**VehicleModels.luau**: run `tools/blender/build.py -- --luau`, which regenerates it from the meta folder (not run yet).

**VehicleAssets.luau**: `forge_regent = <id after upload>`.

**VehicleDressing.luau**, in STYLES:
```lua
forge_regent = {
	textured = true,
	glassColor = Color3.fromRGB(12, 14, 16),
	glassTransparency = 0.15,
	glassMaterial = PLASTIC,
	rimColor = Color3.fromRGB(24, 24, 26),
	rimMaterial = METAL,
	grillePlain = true,
	plateY = 1.43 * K,
	plateSize = Vector2.new(0.88, 0.43) * K,
	plateZ = 7.90 * K,
	seatY = 1.3 * K, -- a little into the cushion, so heads stay under the roof
	dash = Vector2.new(3.15, -2.4) * K, -- also stops the game adding its own side window lights
	lampOff = Color3.fromRGB(150, 152, 156),
	brakeOff = Color3.fromRGB(150, 20, 22),
	fixed = {
		Amber = Color3.fromRGB(226, 120, 24), Dark = Color3.fromRGB(5, 5, 6), PushBar = Color3.fromRGB(20, 20, 22),
		Seats = Color3.fromRGB(30, 30, 33), Screen = Color3.fromRGB(24, 38, 52),
	},
},
```
`plateY`, `plateZ` and `dash` are worked out from the model. `seatY` is copied from the Striker's roof clearance (1.08 under a 4.35 roof). Check all four in Studio. `lampOff` and `brakeOff` are the mesa's current values.

**Vehicles.luau**, a new GPD sedan row: `body = "sedan"`, `model = "forge_regent"`, `livery = "gpd"`, `color = WHITE`, `accent = NAVY`, `lightbar = true`, `decal = { text = "POLICE" }`, `printed = true` (same pattern as the CSHP Mesa, so Unmarked stays available and no text is drawn over the print). Max speed and price are a game call.

## Known limits
- From the driver's seat there are thin gaps of daylight in the lining at the windshield pillar. Not visible from outside.
- Highlights still kink slightly at the front fender and rear quarter.
- The white edge of the doors shows as a thin line where the navy band crosses a shut line.
