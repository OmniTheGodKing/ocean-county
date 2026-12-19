# Color and a living map

Two requests from Kendrick, 2026-12-19:
1. Research how Pixar uses color to guide attention and apply it to the map, UI and VFX where they need it.
2. Research how the best Roblox games make maps feel alive (environmental animation, ambient sound, particles, small details that react to players) and apply it without hurting performance.

**Status:** research only started, one quick search each. Nothing built yet.

## Found so far
- Pixar plans color for the whole film first, as a map of the story (color scripts, started by Ralph Eggleston on Toy Story). Lighting comes after. Sources: [MoMA interview](https://www.moma.org/interactives/redstudio/interviews/behind/content/eggleston/assets/transcripts.php), [TED](https://www.ted.com/ideas/how-color-helps-a-movie-tell-its-story/). Nothing found yet on focal points. Try the [ASC episode with Sharon Calahan](https://theasc.com/podcasts/disney-pixar-features-sharon-calahan-asc).
- Roblox sound: a quiet background bed plus occasional foreground sounds, different per area, with big sources as volumes. Sources: [Beyond the Dark](https://create.roblox.com/docs/resources/beyond-the-dark/sound-design), [DevForum tutorial](https://devforum.roblox.com/t/ambientsorcery%E2%80%99s-tutorial-1-creating-compelling-environmental-audio/3507022).
- Still to research: particles, wind, details that react to players, streaming, and what specific top games do.

## First ideas (Claude's, not from the research)
- Color: one county palette per area, muted buildings and ground. Save the brightest color for what matters now: emergency lights, the active call, the next button.
- UI: one accent per screen, everything else neutral. Red only for danger.
- Life: wind in trees and flags, water, birds, steam from vents, night insects, lamp hum, litter and leaves that move when a car passes.

## Rules
- Runs on the client, near the player only, with a hard cap and a low-end setting. Measure before and after.
- No uploading audio without Kendrick's yes. Log any library sound in DEPENDENCIES.md.
- Keep player freedom and the no-WANTED-marker rules: effects never reveal a suspect.
