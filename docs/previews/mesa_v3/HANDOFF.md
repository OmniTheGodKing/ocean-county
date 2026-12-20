# Danton Mesa Pursuit (CSHP): handoff

Nothing here has run in Roblox yet. Numbers are unscaled model studs (times `K` = 4/3 in game), heights from the ground, front is -Z, driver's left is -X.

Files: `assets/vehicles/fbx/danton_mesa.{glb,fbx}`, `assets/vehicles/meta/danton_mesa.json`, `assets/vehicles/textures/danton_mesa/`.
Rebuild: `tools/blender/export_mesa.py -- export` (about 4 to 5 min). It pulls in `danton_mesa_v3.py` (body), `danton_mesa_gear.py` (gear, cabin, underbody) and `mesa_livery.py` (art).

## Size
| What | Studs |
|---|---|
| Length, width, height | 15.43, 5.78, 5.29 (whip antennas stick up past this) |
| Wheel centers | x +-2.42, y 1.138, z -4.475 front, 4.475 rear |
| Wheel radius, width | 1.138, 0.738 |
| Driver seat | x -1.07 in the model; game puts it at -1.02, z 0.06, cushion top 1.94 |
| Rear bench | z 2.83, behind a cage |
| Triangles | 54,645 with one wheel set; largest part 15,310 |

## Parts
- Body: Paint, Glass, Trim, Gloss, Silver, SilverDark, Chrome, Interior, Grille, LampHousing, Reflector, MirrorGlass, LampGlass
- Lamps: HeadLight, SignalFL, SignalFR, BrakeL, BrakeR, ReverseLight, SpotLens
- Roof bar shell: Bar_Trim, Bar_Gloss (feet), Bar_Fixed_Dark, Bar_SilverDark, Bar_BarGlass, Bar_LightWhite (alley and takedown). Strip `Bar_` and the rest is a normal part name; delete them all when the bar is off
- Wheels: Wheel, WheelRim, WheelHub (one set at the origin, copied by the game)
- Fixed: Fixed_Amber, Fixed_Dark, Fixed_PushBar, Fixed_Seats, Fixed_Screen
- Livery: Livery_cshp, Livery_cshp_Fender, Livery_cshp_Quarter, Livery_cshp_Rear, plus DecalDoorL, DecalDoorR, DecalRear
- Markers: MarkFront, MarkRear

No TailLens: the whole tail bar is BrakeL and BrakeR, split down the middle. No plate either, the game adds it.

## Emergency lights
| Group | Where | Option |
|---|---|---|
| LightRed/Blue_BarInner, _BarOuter | roof bar | bar |
| LightRed/Blue_Front | grille and push bar | grille |
| LightRed/Blue_Side | side runners and mirrors | side |
| LightRed/Blue_Rear | top of rear window and beside the plate | none, always on the car |

Red is driver's side and blue is passenger side, except the runners: they alternate on both sides, so one Side color lights both sides of the car.

## To add in src/
**VehicleModels.luau**: run `tools/blender/build.py -- --luau`, which regenerates it from the meta folder (not run yet).

**VehicleAssets.luau**: `danton_mesa = <id after upload>`.

**VehicleDressing.luau**, in STYLES:
```lua
danton_mesa = {
	textured = true,
	glassColor = Color3.fromRGB(12, 14, 16),
	glassTransparency = 0.15, -- what the renders use: the cabin is only a hint
	glassMaterial = PLASTIC,
	rimColor = Color3.fromRGB(24, 24, 26),
	rimMaterial = METAL,
	grillePlain = true,
	plateY = 3.06 * K,
	plateSize = Vector2.new(0.88, 0.43) * K,
	plateZ = 7.55 * K,
	seatY = 1.9 * K,
	dash = Vector2.new(3.6, -2.6) * K, -- also stops the game adding its own side window lights
	fixed = {
		Amber = Color3.fromRGB(226, 120, 24), Dark = Color3.fromRGB(5, 5, 6), PushBar = Color3.fromRGB(20, 20, 22),
		Seats = Color3.fromRGB(30, 30, 33), Screen = Color3.fromRGB(24, 38, 52),
	},
},
```
Gloss, Chrome, Trim, Interior, seats and push bar carry their own maps, so `textured = true` must stay or the window surrounds turn grey again. `Seats` and `PushBar` only matter if their textures fail to load. `plateZ`, `seatY` and `dash` are worked out from the model, so check them in Studio.

**Vehicles.luau**, the CSHP_SUV row: `model = "danton_mesa"`, `livery = "cshp"`, `color = BLACK`, `accent = SILVER`, `lightbar = true`, and no `decal`. With a decal the game draws its own text over the printed doors.

**VehiclePackages.luau**: needs a decision. Unmarked, Supervisor, K-9 and Traffic only show up when a car has `decal`, so this row would lose them. Unmarked works on the model as is (livery `slick`). The other three need their own lettering, since the printed doors say STATE TROOPER. Ghost would look the same as Regular: `setLook` keeps printed sheets at white tint and ignores the accent color.

**Tail lamps**: `brakeOff` (95, 14, 14) makes the unlit bar dark maroon. A brighter off color for this car would match the photos better.

**Lamps when off**: SignalFL/FR is now only the middle strip of the running light, and SpotLens only the center of the spotlight. They stay untextured because VehicleLights turns them Neon, so their off color comes from the game. A grey around (150, 152, 156) would look more like an unlit lens than the current near-white.
