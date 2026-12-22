# Lighting research (phase 1 and 2)

What I read, and what each source changed. "Own test" means I saw it in Studio, otherwise it is from the page. Sources on real-world lighting were thin in places, said below.

## Roblox engine (docs)
| Source | What it changed |
| --- | --- |
| Lighting guide (Realistic vs Soft, `ShadowSoftness`, `EnvironmentDiffuseScale`, `EnvironmentSpecularScale`) | Realistic style is required for local lights to matter. `ShadowSoftness` follows cloud cover (hard sun shadows on clear days, soft under overcast). Specular scale is kept lower in rain so wet surfaces do not mirror the sky. |
| Atmosphere guide (Density, Offset, Haze, Color, Glare, Decay) | Sky mood is mostly Haze and Decay, not Color. Own test: night sky brightness follows Haze (high Haze gives a lit blue sky, about 0.6 gives black and stars). Urban skyglow is a small Haze and Density rise with a warm color, not a separate object. |
| Light sources (PointLight, SpotLight, SurfaceLight, `Shadows`) | Streetlights are SpotLights facing down (cone, pool on road, less on upper walls), not 55-stud PointLights. No shadows on pooled lights. |
| Clouds guide | Cover and Density per weather, color pulled grey for rain and storm. |
| Skybox guide (Sky star count, celestial bodies) | Star count is driven by darkness and weather, zero under overcast. |
| Post-processing guide (ColorCorrection, Bloom) | One ColorCorrection (`OC_Grade`) with small values, bloom high threshold and only on medium and high tiers. Own test: default bloom plus the old cyan grade was the main "default Roblox" look in the before shots. |
| Performance guide (lights, shadows, particles) | Fixed pools, nearest-N assignment, no shadows on pooled lights, particles only near the camera. |
| Own test: `Lighting.LightingStyle` | Scripts cannot write it or read `Technology`. A fresh Rojo build opens as Soft unless `default.project.json` also has `Technology = Future`, then it opens Realistic. |

## Real world and audio (web)
| Source | What it changed |
| --- | --- |
| NCSU Extension, cicadas, katydids and crickets | Night insects are a summer thing in NC. `AmbienceController` plays them only April to October. |
| NC Wildlife, spring peepers (calls Nov to Apr, flagged odd) | Chose not to use any frog bed in winter. Only one source, not relied on. |
| Audubon, who sings at night | Same: crickets and katydids carry the second half of the year. |
| DOE and PNNL LED sky-glow study, Flagstaff dark-sky material | Warm, lower-CCT lamps and full cutoff heads glow less. Streetlight color is warm white, cone points down. |
| Chapel Hill 3000 K LED conversion, Raleigh LED conversion, Duke Energy lighting program | Downtown lamp color target about 3000 K (warm white, not blue-white). Duke gave no Kelvin figure, so 3000 K rests on the two town sources only. |
| Wrightsville Beach haze photography notes | Coastal haze is soft and pale, not grey or blue. Used for the coastal profile. |

## Gaps
Sun elevation at 34.5 N and storm-light references were not researched properly. Sunset keys were tuned by eye against screenshots, not against an ephemeris. The sun position in a December place date is Roblox's own and I did not change `Lighting` dates.

## Phase 2 engine answers
| Question | Answer | Source |
| --- | --- | --- |
| Shadows per light type | Point, Spot and Surface lights can cast shadows through `Light.Shadows` in Future. Costly per light. | docs |
| ShadowSoftness | Works in ShadowMap and Future only. | docs |
| Shadow quality at low graphics | Engine degrades shadow quality below graphics level 4. | docs |
| Shadowed-light budget | Not needed: none of our 483 lights uses Shadows. Fallback is simply off. | own test |
| Small or far parts | Set CastShadow false on small parts. 497 of 5,366 casters are under 3 studs, left as is. | docs and own test |
| Night sky vs Atmosphere/Clouds | Hardly responds, so city skyglow is SIM panels. | own test |
| Atmosphere hue | Neutral or warm Color reads teal. Slight pink Color gives neutral blue-gray. | own test |
| PBR inputs | SurfaceAppearance (color, normal, roughness, metalness) and MaterialVariant. Not changed, meshes and textures are off limits this pass. | docs |
| Reflectance vs roughness and metalness | Reflectance is the simple mirror amount, PBR maps override with roughness and metalness. We only used Reflectance and Color. | docs |
| Environment map | Reflects the sky and scene lighting, scaled by EnvironmentSpecularScale. Does not show nearby local lights. | docs and own test |
| Specular from local lights | Not seen on built-in materials in our shots. Wet shine is E-env. | own test |
| Runtime CreateEditableMeshAsync | Live-server risk, replaced by baked WindowData. | brief |

## Measurements (fresh Realistic builds, same views, 3 s average, desktop Studio)
Before = `git archive HEAD` with Technology fix. After = current. Views: street, plaza, aerial. Before has no tiers.
- Noon: before CPU 3.7 to 4.0 ms, GPU 2.7 to 3.3. After (high) CPU 3.9 to 4.1, GPU 2.6 to 3.2. Lights 158 to 19.
- Night: before CPU 3.9 to 4.1, GPU 4.0 to 4.8. After (high) CPU 3.7 to 4.0, GPU 3.5 to 3.9. Lights about 220 to 33 (medium 27, low 23).
- Heavy rain: before CPU 3.9 to 4.3, GPU 3.8 to 4.8. After (high) CPU 4.1 to 4.3, GPU 3.5 to 4.1.
- Medium and low are within about 0.3 ms of high. Differences between tiers are noise.
- After includes a spawned police car, before did not. New cost items: 150 window slabs, 128 SkyGlow Neon parts (since removed).
