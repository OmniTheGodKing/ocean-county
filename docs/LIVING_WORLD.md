# Color and a living map

Two requests from Kendrick, 2026-12-19:
1. Research how Pixar uses color to guide attention and apply it to the map, UI and VFX where they need it.
2. Research how the best Roblox games make maps feel alive (environmental animation, ambient sound, particles, small details that react to players) and apply it without hurting performance.

**Status:** research done 2026-12-19 (about 20 lookups). Kendrick asked for it to be applied, so picks 1, 3 and 5 are built and looked at in Studio on the downtown map (40 trees, GPD flags, fountain mist, 60 FPS on Kendrick's PC, phones not measured). Lamp haze was tried three ways, looked like smoke, and was cut. Pick 4 only changes the placeholder map (the one live servers use), and wasn't looked at. Pick 2 (sound) waits for their yes on audio.

## Rules
- Runs on the client, near the player only, with a hard cap and a low-end setting. Measure before and after.
- No uploading audio without Kendrick's yes. Log any library sound in DEPENDENCIES.md.
- Keep player freedom and the no-WANTED-marker rules: effects never reveal a suspect or a hidden state.
- Never recolour agency liveries or the county blue (0,98,155).

## Findings: Pixar (people)
- Color scripts: a shorthand of the film's emotion in color and light ([Eggleston, AWN](https://www.awn.com/animationworld/ralph-eggleston-talks-inside-out)). Lasseter says they began on Toy Story ([MoMA](https://www.moma.org/interactives/redstudio/interviews/behind/content/eggleston/assets/transcripts.php)). Feinberg says each scene's hues follow the story arc ([TED](https://www.ted.com/ideas/how-color-helps-a-movie-tell-its-story/)).
- Restraint first: WALL-E's opening is tans and oranges with no green, so the first plant stands out (Feinberg, same TED piece). That is isolation by saving a color.
- Feinberg: light guides the eye and can make a character stand out in a busy scene; she pushed Nemo's water visibility past realism so the story reads ([talk transcript](https://singjupost.com/the-magic-ingredient-that-brings-pixar-movies-to-life-danielle-feinberg-transcript/), [No Film School](https://nofilmschool.com/2016/04/pixar-director-of-photography-danielle-feinberg)). Near objects keep full color, far ones drift blue.
- Calahan: lights can be placed anywhere, even invisibly in shot, and she bends physics for emotional impact ([ASC](https://theasc.com/articles/onward-quest-for-magic)). That page says the lighting team's job includes drawing the eye to key areas.

## Findings: color theory (not Pixar quotes)
- A Nemo analysis says foreground is sharp and saturated, background desaturated and bluer ([Color Culture](https://colorculture.org/toy-story-2-cinematography-analysis/)). Secondary, and it doesn't quote Calahan. Value contrast, warm against cool and isolation are standard theory I'm applying, not sourced to Pixar here.

## Findings: Roblox
- Sound: one omnipresent 2D bed plus 3D spot emitters (fish tank, light buzz), layered loops with different lengths, and local sounds duck the bed. No voice caps stated ([Beyond the Dark](https://create.roblox.com/docs/resources/beyond-the-dark/sound-design)).
- Duvall Drive: tree sway by animation, rain, fog and leaves from invisible volumes with emitters, one tag-driven LocalScript for spinning things on the client, indoor checks only after the player moves far. Warns skinned meshes aren't instanced ([Roblox](https://create.roblox.com/docs/resources/the-mystery-of-duvall-drive/develop-a-moving-world)). Undated page.
- Particle docs: 400 particles/s per emitter, 100 on mobile, 20 s lifetime cap, big particles cost fill rate, test at lowest and highest quality ([docs](https://create.roblox.com/docs/building-and-visuals/lighting-and-effects/particle-emitters)).
- DevForum, Aug 2024: each emitter is one drawcall however many particles; small details removed past 300 studs, 50 checks per frame max; target 60 FPS at quality 10 on 90% of phones; 500k triangles, 500 drawcalls (single author's budgets) ([post](https://devforum.roblox.com/t/real-world-building-and-scripting-optimization-for-roblox/3127146)).
- Streaming: min radius 64 and target 1024 by default; keeping 64 helps weak devices ([docs](https://create.roblox.com/docs/workspace/streaming)).
- DevForum, Mar 2025: break the 90 degree grid, add ground detail, fog or fireflies ([thread](https://devforum.roblox.com/t/how-can-i-make-my-map-feel-more-lived-in/3570003)).

## Where this game is weak
- Day preview: huge flat asphalt, one grass green, identical trees, flat yellow pads. Nothing moves. Interior preview is much better.
- HUD: about 15 buttons in red, dark red, blue and green. Red covers 911, Panic, Tag and Cam, so red doesn't mean danger.
- Trees and the fountain are static. No ambient sound or particles found in the map, weather or lamp scripts.
- Lamps only switch brightness: no hum, no flicker, no haze.
- Rain is one emitter box, no wind or splash.

## Top 5 (all numbers are proposals)
1. **Quiet UI color.** From Pixar's saved-color idea. Files: `UI.luau`, `HUD.client.luau`. Neutral buttons; red only for Panic and 911; accent only for the one next action. Off switch: none, it's free. Measure: screenshot review plus Studio UI frame time.
2. **Ambient bed plus zone emitters.** From Beyond the Dark. New `AmbienceController.client.luau`, tags from `MapBuilder.luau`. One bed (day birds, night insects, rain from `Weather`), max 6 emitters within 120 studs, bed ducked 30% near one. Weak devices: bed only. Measure: MicroProfiler audio time, sound count. Needs audio assets, so Kendrick's yes first.
3. **Wind sway on trees.** From Duvall Drive. `TreeSway.client.luau`, tag in `tree()`. Only trees within 150 studs, max 40, tiny CFrame offset on leaves, updated every second frame. Off on quality 1 to 4. Measure: script ms in MicroProfiler.
4. **Ground and building variation.** From Pixar's value/saturation ideas and the DevForum thread. `MapBuilder.luau`: darker verge strips, small color shifts on grass and buildings, muted so yellow pads and emergency lights stay the brightest. Server-built once, zero runtime cost. No agency colors touched. Measure: instance count and drawcalls before and after (Ctrl+F2).
5. **Lamp haze and fountain mist.** From Duvall Drive emitters. Extend `StreetlightController.client.luau`: soft warm glow only on 8 nearest lamps at dusk, hum is optional audio. Fountain: one 20/s emitter. Off on low quality and phones (100/s cap holds). Measure: drawcalls, one per emitter.

## Not found
- No Calahan or Eggleston quote on focal points, saturation or value; the ASC podcast and her SIGGRAPH course didn't load. Feinberg doesn't use the word contrast.
- No named Roblox game's developers explaining ambience or performance, and no dated per-emitter or sound-count caps beyond the above.
