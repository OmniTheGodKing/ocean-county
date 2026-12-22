# Lighting and atmosphere standards (phase 1 and 2)

Contract for every new area of the county. Numbers live in `src/shared/LightingProfiles.luau`, one writer applies them (`WeatherController`).

## Architecture
- `LightingProfiles` (shared, pure): time-of-day keys, weather mods, storm extra, environments and zones, quality tiers, `evaluate`, `wetness`.
- `WeatherController` (client) is the only writer of Lighting, Atmosphere, Clouds, Sky, ColorCorrection, Bloom, rain and snow. Others read `LightState`.
- Late join and outages: every look is computed from replicated workspace attributes (`Weather`, `WeatherPrev`, `WeatherChangedAt`, `Storm`, `PowerOut`, `PowerBackup`) plus `GetServerTimeNow()`. No client keeps state a newcomer would miss.
- Local only: streetlight spot pool, lit windows, wet roads, emergency glow, rain box and ambience all work near the camera and on a slow step. Nothing loops over the whole map every frame.

## Visual standards
- Noon: soft, hazy, near neutral. Sun about 2.4, ambient about (78,78,80), outdoor ambient about (112,112,114), EnvironmentDiffuseScale 0.45. Shade reads neutral gray, not blue.
- Night: genuinely dark, road edge and lit pools readable, stars. No city sky glow (see deficiencies).
- Lamps: warm white about 3000 K, cone facing down. Heads are dark and unlit by day.
- Windows: whole windows (not panes) from the baked `Shared/WindowData` list, dim warm white (never yellow-green), fewer after midnight, shops a bit warmer until 22:00. Dark in an outage unless within 70 studs of backup power. Building signs lose their glow too (SurfaceGui LightInfluence 1 when unpowered). Re-bake `WindowData` if the map changes. Buildings made of plain glass Parts (agencies, hospital, outer-road shops) are read from the parts at runtime, cut between parts named `Pier`.
- Grade: ColorCorrection stays neutral. Fix hue at the source: `Atmosphere.Color` is multiplied by a slight pink (`ATM_PINK`) because the engine reads neutral or warm atmosphere color as teal.
- Fog and rain air: `fogLift` in the weather table pulls the engine's blue scatter toward gray (1 in fog, 0.4 in rain).
- Moon or cloud floor: ambient never drops to zero at night (storm, outage get more) so a curb and a person stay readable.
- Interiors: ceiling lights under `Map.Interiors` switch on only within their range plus 40 studs of the camera, scaled by tier (`interiorScale`).
- Weather identity: cloudy neutral grey, light rain darker and grey, heavy rain dark slate, thunderstorm darker still with lightning, fog pale and limited visibility, snow grey with pale flakes.
- Avoid: heavy bloom, saturation, thick fog, glossy everything.

## Environments (zone weights, smooth blends)
urban (Greenville core), suburban (residential row, South Bank), industrial (South Bank freight), rural (floor weight 0.06), coastal (beach, riverfront). New areas add a zone box in `LightingProfiles.zones`, never new code paths.

## Quality tiers (`GraphicsQuality`)
| | low | medium | high |
| --- | --- | --- | --- |
| look step | 5 Hz | 8 Hz | 10 Hz |
| streetlight spots | 4 | 8 | 14 |
| lit window panes | 0 | 70 | 150 |
| wet-road radius | 90 | 160 | 240 |
| emergency glow cars | 1 | 3 | 6 |
| bloom | off | on | on |
| interior light reach scale | 0.6 | 0.85 | 1 |
Pick with player attribute `GraphicsTier` or UI effects tier. Testing overrides (client workspace attributes): `DebugHour`, `DebugWeather`, `DebugStorm`, `DebugEnv`, `DebugPower`, `DebugWet`, `DebugTier`, `DebugFreeze`.

## Rules for future work
- Never write Lighting, Atmosphere or post effects from another script.
- The server owns lamp Enabled, Material, Color. Clients restyle their own copy and read power from `Light.Enabled`.
- Any new time-dependent effect must derive from replicated attributes plus server time.
- Night insects only April to October. Lightning respects `ReducedMotionEnabled`.
- `LightingStyle` cannot be set or `Technology` read from a script. The place file decides, and `default.project.json` needs `LightingStyle = Realistic` plus `Technology = Future` or a fresh build opens as Soft.
- Windows, signs and lamps must go dark when unpowered; check them in an outage shot.
- Emergency glow only scales Brightness/Range of the existing Glow lights, on/off stays with VehicleLights (same-frame test: 361 frames, 0 mismatches).

## Phase 2 findings
Labels: E-spec = engine specular, E-env = engine environment reflection, SIM = simulated approximation.
- Streetlights: SpotLight, pool on road and sidewalk, little on upper walls. Verified side, top, far (previews/streetlights). Lamp heads past the spot budget show a dim lit head without a real light (documented exception).
- Headlights: low beam short and wide, high beam longer and narrower, nothing behind the car (previews/headlights).
- Emergency: Glow PointLight on each bar, tracks the flash (red, blue, red+blue frames in previews/emergency). Road is the only surface that shows it clearly.
- Interiors: QA round 1 found real bleed from authored interior lights (hospital, CSHP, Fire Station 1) onto grass and trim. The nearest 2/3/4 interior lights (low/medium/high) now cast shadows so walls block them. Hospital and fire station were looked at from outside after the change; CSHP now shows no light on the grass from the road either.
- Shadows: sun and moon are exact opposites. The nearest 2/3/4 interior lights and player-house lamps use Shadows. Street, window and spill lights do not (cost).
- Materials: asphalt recolored 34363a to 4c4e52 on 178 parts, then lit shade (92,94,98) for dusk readability. Dry road Reflectance is capped at 0.03. Wet roads swap to SmoothPlastic, color x0.67, Reflectance +0.05: higher mirrors the blue skybox under rain clouds. Lamps then leave a soft broad highlight.
- Rain to clear at 100 percent and snow shot in previews/transitions and previews/weather.

## Results (lead check, 2026-12-21, fresh builds, Studio on the dev PC)
Pictures: `docs/previews/lighting/final`. Headlight, streetlight and emergency isolation shots are from phase 2, before the last asphalt change.

| Downtown street, CPU/GPU ms | Low | Medium | High |
| --- | --- | --- | --- |
| Clear noon | 4.30/4.13 | 4.33/4.21 | 4.28/4.06 |
| Clear 22:00 | 4.01/3.90 | 3.90/3.80 | 3.80/3.91 |
| Heavy rain 22:00 | 3.89/3.73 | 3.99/3.61 | 4.04/3.73 |

QA baseline (old lighting, same renderer): noon 4.21/4.66, 22:00 4.26/4.70, night rain 4.23/4.74. 60 fps throughout. Lights on at night 23/27/33 by tier, about 217 before.
- Storm cut to clear, then to fog, 8 to 12 s apart: largest step 0.038 Brightness per 0.1 s, no jump.
- Greenville outage at night: only police, fire, medical and SBI signs stay lit (backup power).
- Roads go back to asphalt after rain (178 of 178).

## Known deficiencies
- No city sky glow. The engine's night sky ignores Atmosphere and Clouds, and the geometry stand-in was visibly fake, so it was cut.
- The clear noon sky still leans cyan. That is the engine's own scatter.
- Night horizon away from town is a saturated navy. Open ground there is close to black.
- Suburban and coastal nights look nearly the same. No real rural place exists on the island.
- Material audit only covers asphalt. Brick, concrete, glass and metal were not counted or tuned.
- Emergency light on walls is weaker than on the road.
- Agency interiors only light up when you get close, so their ground floor looks dark from far away.

## Not verified
- Phones. A real second player joining mid-storm or mid-outage (QA simulated it before the last changes).
- Anyone listening to the audio, including the thunder delay fix.
- Shop light on the sidewalk up close, and dark furniture inside at night.
- Headlights on wet roads after the last change.
