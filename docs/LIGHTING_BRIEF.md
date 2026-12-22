# Lighting and atmosphere pass: brief

Kendrick asked for this on 2026-12-21. Goal: a believable southeastern US county (coastal North Carolina, about 34.5 N) with its own look. Natural and professionally lit, not a generic Roblox map. This file is the design contract. The lead owns it.

## What was wrong (seen in Studio play, 2026-12-21)
- `default.project.json` asks for `LightingStyle = Realistic`, but a place built by Rojo opens in Studio as **Soft**, with Brightness changed from 2.5 to 3.135 and two effects nobody asked for (ColorGrading with the Retro tonemapper, Bloom at 0). So the game has not been running the lighting its config says. Setting `Lighting.LightingStyle` from a server script works at runtime.
- Noon: cyan cast over everything, no readable sun shadows, streetlight heads glowing white in daylight.
- Night: walls almost as bright as day, no lit windows, flat wide PointLight wash.
- Heavy rain: pale blue afternoon, dry roads, no visible drops in the capture.
- Every weather uses the same sky and light colors. Only cloud cover, haze, density and brightness change.

## Hard limits
- Gameplay stays as it is: weather kinds, roll odds, `RoadWet`, `ClockOffset`, `Weather.clockAt`, outages, debris, snow work, lamp repair jobs, signals, vehicle handling. No new `Weather.Kind`: other code branches on them.
- No new vehicles, vehicle model edits, uniforms, buildings, map geometry or props. Invisible light holders and effect emitters are fine.
- No UI work. The HUD style is waiting on Kendrick.
- No uploads of any kind. No publishing. No pushing.
- Server owns lamp `Enabled`, `Material` and `Color` (outages, burnt-out bulbs). A client may restyle its own copy, but must read power from `Light.Enabled`, never from Material or Color, and must react when it changes.
- Tables keyed by Instances use `Shared/InstanceMap`.
- `--!strict`, comment style like the neighbors, no em dashes, `bash scripts/check.sh` clean.

## Architecture
1. **`src/shared/LightingProfiles.luau`**: pure data plus pure functions, no services. Holds:
   - time-of-day keyframes (night, astronomical dawn, sunrise, golden, morning, midday, afternoon, golden, sunset, dusk, night), smooth interpolation that wraps at 24
   - weather modifiers for clear, cloudy, light_rain, heavy_rain, fog, snow, plus `storm`
   - environment profiles: urban, suburban, industrial, rural, coastal
   - quality tiers and their budgets
   - `evaluate(hour, weatherMix, environmentMix)` returning one flat look table (reuse the output table, no per-frame garbage)
2. **`WeatherController.client.luau`** becomes the only writer of Lighting, Atmosphere, Clouds, Sky and post effects. Steps at a fixed low rate (start at 10 Hz, justify any change), writes a property only when it moved enough to matter. Weather blends over `Weather.TRANSITION`. Remove Studio's stray Retro and Bloom effects instead of stacking on them.
3. **Storms** are a look on top of `heavy_rain`, not a kind. `WeatherService` publishes a boolean workspace attribute `Storm`, true only during heavy rain. Admin `:weather thunderstorm` sets heavy_rain with Storm on. Lightning times come from server time in fixed buckets with a seeded random, so every client sees the same strike with no remotes. Thunder follows by distance. Flashes are short and soft, and **respect `GuiService.ReducedMotionEnabled`** (no strobing: at most 3 flashes in any second, one gentle pulse when reduced).
4. **Streetlights**: keep every existing PointLight as the power truth. A fixed pool of downward SpotLights moves to the nearest powered lamps. Lamp heads look off by day. Dusk switch-on is staggered per lamp and also comes on early under storm-dark skies.
5. **Windows and storefronts**: some windows light at night, chosen by position so all clients agree, fewer after midnight, dark in an outage unless the building has backup power. Many buildings use one merged glass mesh per building (`*_Glass` in `MeshBlockData`), so find a way that does not light a whole building as one slab. `PowerService` may publish outages as a replicated attribute (outages are already announced to everyone) and expose backup power, nothing else.
6. **Interiors** must stay readable at noon and at midnight.
7. **Emergency lights**: near cars at night should wash walls, road and wet pavement in red and blue, weaker by day. Pooled or budgeted, no shadows unless measured cheap, existing flash patterns untouched.
8. **Wet roads**: roads darken and pick up a restrained sheen while wet, then dry slowly. Roads only (maybe sidewalks at half strength). Not a mirror. Restore exact originals when dry.
9. **Ambience**: a quiet 2D bed plus a few positional sources. NC sounds: songbirds by day, crickets and katydids or tree frogs on warm nights, gulls and water near the river, rain, wind, distant thunder. December to February nights should not have summer insects. Use the current audio API and only Creator Store audio that is free and published by Roblox or a clearly licensed library. Log each id, name, creator and license in `docs/DEPENDENCIES.md`. If nothing suitable exists for a slot, leave it empty and say so.
10. **Quality tiers**: one module decides the tier (low, medium, high) from `UI.effectsTier()` plus an optional player override attribute. Light pool size, particles, lit windows, wet sheen, post effects and step rate all read from it.

## Look standards
- Clear day: warm neutral sun, blue sky that is not cyan, soft humid haze toward the horizon. Grass and pines read slightly olive, not neon.
- Golden hour is warm but not orange soup. Blue hour is real and short.
- Night: dark where there is no light. You can still see the road edge and a person nearby.
- Weather must be tellable apart from a still: cloudy = flat soft gray; light rain = cool, wet, softer distance; storm = dark slate, lamps on; fog = short pale visibility, no blue; snow = bright flat white-gray with soft shadows.
- Bloom barely there. Saturation at or under neutral. No depth of field. No sun rays unless subtle.
- Lamp color: LED around 3000 to 4000 K downtown, older amber sodium in industrial and rural.

## Studio evidence
- A client `screen_capture` with a camera position only moves the camera for that moment, so particles that follow the camera will be missing. For rain and snow, set the client camera to Scriptable, hold it a few seconds, then capture with no camera arguments.
- Hide ScreenGuis on the client for shots. Weather and clock can be set from the client with workspace attributes `Weather`, `RoadWet`, `Storm`, `ClockOffset`.
- Same camera, before and after. Known street view: camera (10, 9, 330) looking at (0, 14, 0).
- Judge by the picture. If a number looks right and the picture does not, the number is wrong.

## Done means
- check.sh clean, server and client start with no new errors.
- Shots of clear weather at 6:15, 8, 12, 17:30, 18:15, 19 and 23, and each weather by day and by night, plus an interior by day and night, emergency lights at night dry and wet, an outage at night, and each environment profile.
- Measured before and after on the same views: frame time, draw calls, triangles, active lights, particles. Say what was not measured (real phones).
- Then an independent QA pass.

## Approved by Kendrick, 2026-12-21, with these additions
**Environment identities.** Each one differs in light, air and sound, and stays recognizable with the weather and hour held the same.

| Place | Night sky and dark | Lamps | Air | Sound |
| --- | --- | --- | --- | --- |
| Urban (downtown Greenville) | Noticeable light pollution: warm gray glow low in the sky, few stars, brighter cloud bottoms | Dense, neutral LED | Slight city haze | Low city hum, few insects |
| Suburban | Some glow toward town, more stars | Sparse, warmer, porch-like | Clean | Birds, light insects, distant road |
| Industrial | Patchy: hard pools with black between | Amber sodium | A bit dirtier, flatter | Low mechanical hum |
| Rural | Considerably darker, full stars, dark sky | Almost none | Clear nights, morning ground haze | Quieter overall: insects, wind, no city hum |
| Coastal | Dark over the water, glow behind you | Few, warm | Brighter, saltier haze | Water, gulls by day, wind |

- Light pollution is driven by place. It fades as you leave downtown, drops when the district is out of power, and is stronger under low cloud.
- Rural nights are darker but still playable: headlights and flashlights matter, the road edge stays findable.
- Zones blend as you cross them. No visible snap.

**Priorities, in order:** natural weather transitions, realistic interiors, restrained emergency lights, location-sensitive audio.

**Late joiners and outages.** A player who joins mid-storm, mid-outage, mid-transition or while roads are drying sees what everyone else sees. All state comes from replicated attributes and server time, never from having been there when it changed. No 20 second fade from clear on join. To make that work the server may publish when the weather changed and what it changed from.

**Local, not map-wide.** Lights, particles, lit windows, wet roads and sound sources run near the player. No loop over the whole map per frame. If something has to be map-wide, justify it with a measurement.

**Success** is judged on gameplay screenshots (player on foot and in a car, normal camera) and measurements. If an effect hurts coherence or playability, cut it.

## Phase 2: physical consistency pass (Kendrick, 2026-12-21)
Light should behave like light, and materials should respond like the real thing wherever the engine allows. Physically believable, not cinematic. No fake ray tracing. Starts when phase 1 works, same files, same single writer. Where this section and an earlier one disagree, this one wins.

**Rule for every source: one truth.** A visible lamp, its Light object and its glow share one state (powered, on, color, intensity). No light without a visible or plausible source, no lit-looking lamp without light, nothing lit without power. Two exceptions, both documented: far lamps past the light budget may show a dim lit head with no real light, and sky glow is a stand-in for the city's total light.

| Source | Must do |
| --- | --- |
| Streetlight | Downward cone from the head, pool on road and sidewalk, falls off up the walls. Upper floors stay dark. Head faces the road. |
| Headlights | Forward and slightly down from the lamp position. Low beam: wide, short, kept off oncoming eye level. High beam: longer, narrower, brighter. Moves with the car, no light behind it. |
| Emergency | Surface light on only while that color's lamp is lit in the same frame, in the lamp's own color, from the lamp's side. Read the state VehicleLights already computes, don't time it twice. Reduced motion respected. |
| Interior fixture | Lights its own room. No visible spill through walls, floors or ceilings, checked from the room next door and from outside at night. |
| Lit window or storefront | Spill only in front of the glass, and only as strong as the glass looks. |
| Sun and moon | One direction at a time, moving smoothly. No shadow jump or double shadow at dusk and dawn. Lightning may add fill but must not swing the shadows. |

**Shadows.** Buildings, vehicles, trunks and canopies cast and receive them. Audit `CastShadow` and light `Shadows` flags: on for things that matter, off for tiny parts. Find and fix leaks with thin or missing blockers using light settings first, invisible blockers second. Shadowed local lights are budgeted per quality tier.

**Materials audit.** List every material in use with counts, reflectance, and whether it has a SurfaceAppearance or MaterialVariant (color, normal, roughness, metalness). Targets: asphalt rough and dark, concrete rough and light, brick matte, painted metal satin, bare metal metallic, glass the smoothest, car paint satin with a clear highlight, tires and foliage matte. Changing Material, Reflectance, Color or CastShadow from code is allowed, including on vehicles. Meshes, liveries, texture files and uploads are not. If a fix needs a new texture, write it down as a deficiency.

**Wet surfaces.** Darker first, then shinier. Reflections have to come from the engine (specular from real lights, environment map from the sky). No painted streaks, mirrored copies or fake light smears.

**Say what is real.** The docs label each effect as one of: engine specular highlight, engine environment reflection, or simulated approximation.

**Isolation tests first.** For each source type: night, every other light off, ambient near zero, one source on. Shoot front, side, top and from behind a wall, near and far. Fix it there, then turn the rest back on. Include one car on a dry road and a wet one with headlights, then with emergency lights, frozen on red, on blue, and between flashes.

**Validation set.** Headlights, streetlights, emergency, interiors, shadows and wet reflections: at least 2 angles and 2 distances each, in clear, rain and fog, before and after. Plus frame time and light counts per tier.

## Lead review of phase 1 (2026-12-21): fix these first
**LightingStyle, settled.** Game scripts can't write it (the brief was wrong; it only worked through the MCP tool's extra permissions). And `LightingStyle` alone in the project file isn't enough: a fresh build still opened as Soft at 3.135 with Retro grading. Adding `Technology = Future` fixes it: opens as Realistic, 2.5, no stray effects. It's in `default.project.json` now. All phase 1 "after" shots and timings came from a copy set by hand, so reshoot and remeasure on a fresh build.

1. **Teal is still there** (noon, fog, light and heavy rain). The warm ColorCorrection tint multiplies the blue sky toward green. Keep the grade neutral. Warm the sun through sun color instead, and fix the sky and haze at their source.
2. **Sun and shade are too close** at noon and 16:00. A sunlit wall and a shaded wall must differ at a glance.
3. **Light pollution is missing.** Downtown at 22:00 has a dark blue sky with stars. It should read as a dull warm gray glow low in the sky.
4. **Suburban, industrial and coastal look the same** at night. Industrial has no amber sodium light.
5. **Windows light one pane at a time**, in yellow-green. Light whole windows, in believable warm white, dimmer. A lit window is not a lamp.
6. **`CreateEditableMeshAsync` at runtime is a live-server risk** (asset ownership and game settings) and costs memory. Bake the window list once into a shared data module and read that. Runtime mesh reads go away.
7. **Unpowered things still glow.** Shop signs (FOR LEASE and others) stay bright in an outage. Any sign, lamp or window without power goes dark, unless it has backup power.
8. **Outage and storm nights are too black.** Moonlight or cloud glow should keep the curb and a nearby person readable.
9. **Dusk at 18:15:** the road is nearly black while the sky is still blue. The sky should still light the road.
10. **158 interior ceiling lights are always on.** Limit them by distance to the player.
11. **EmergencyGlow** never drops destroyed cars from `cars` if the tag signal is missed, rescans once after 1 s, and leaves the `distance` table growing. Tidy it. Its near/far check is on a 0.4 s timer, which is fine, but on/off must stay with VehicleLights.
12. **Audio source:** `TwentyTwoPilots` is a private uploader, so the license is unproven. Replace 236328734 with a Roblox or established library sound, or leave it out. Same check for MSDLF.
13. **Still not shot:** emergency lights, on foot, in a car, wet reflections, snow after the change, rain back to clear at 100%.
14. `LIGHTING_STANDARDS.md` and the vault note say things that are no longer true (LightingStyle). Correct them.

## QA round 1 (2026-12-21): not ready, fix these
Evidence is in the session scratchpad `qa/`. Lead checked 1, 3, 5, 8, 12 and 13 against pictures or code.

**Must fix**
1. **SkyGlow:** visible bands, panel seams, a floating octagon from height, tints buildings. Delete the 128 parts. Get the glow from sky and atmosphere color if the engine allows it, or from the skybox horizon. If neither looks right, drop the effect and list it as a deficiency. No fake geometry that can be seen as geometry.
2. **City glow follows the city's power**, not the power where the camera stands.
3. **Player houses leak light on all sides** (`MapBuilder.luau`, PointLight range 40). Keep the light inside the room. Keep the BuildingLight tag and server on/off as they are.
4. **Hospital, CSHP and Fire Station 1 leak** onto grass and trim. Pull range and angle inside the walls, or give shadows to the nearest one or two lights and measure the cost.
5. **Signs in an outage:** only parts named `Sign` are handled, `NameSign` and CITY PARKING are missed, and only near the camera. Cover every powered sign, by district, at any distance. Backup power still counts.
6. **Rain is barely visible.** It must read as rain at a glance, light and heavy clearly different, on low tier too.
7. **Wet roads look darker, not wet.** Less darkening, more visible highlight from headlights, lamps and emergency lights. Same views dry and wet must be easy to tell apart.
8. **Blue daylight:** shaded sidewalk at 16:00 is (47,74,95). Shade should be close to neutral. Noon sky still cyan, fog still slate blue.
9. **Nights on foot:** the player is a black silhouette between lamps downtown. Lift it enough to read a person, not enough to flatten the night.
10. **Interior ceilings and dark furniture near black**, even at noon. Add weak bounce fill.
11. **Snow and rain fall indoors**, and flakes are star sparkles. Roof check, and a soft round flake.
12. **Thunder is delayed twice** (WeatherController and AmbienceController). Keep one.
13. **Interrupted weather jumps** (a storm cleared mid-blend, a road mid-dry). Publish the starting state so everyone blends from what is on screen, late joiners included.

**Also fix**
14. Agency buildings and the hospital have no lit windows. Shops marked FOR LEASE should be dark inside.
15. Lit windows are one flat orange. Vary warmth and brightness, and pull the saturation down.
16. Shop windows cast no light on the sidewalk. A small pooled spill on the nearest few.
17. Lamp heads are white over amber pools. Head and pool must match.
18. Suburban and coastal nights still look alike.
19. Finish the material audit: brick, concrete, glass, metal, with counts. Change only what is wrong.
20. Correct the false lines in `LIGHTING_STANDARDS.md` (interior bleed, noon values).
