# Swarm plan, 2026-12-19

Kendrick asked for specialist agents (UI, gameplay, scripting, QA) working in parallel with one lead. Claude's main session is the lead: it writes briefs, reviews every diff, runs the checks, play tests, commits. Agents never commit, push, publish, upload or touch live data.

| Agent | Job | Owns (nobody else edits) |
| --- | --- | --- |
| UI | Dealer preview and 3D package browser show the real car model, styled like the rest of the game | `DealerController.client.luau` and its preview helper |
| Gameplay | Arrest flow: cuff on the move or tased, locked escort, Arrest straight to jail. Grounds check, farming guards and arrest pay rules stay | `CuffService.luau`, `JailService.luau`, their client controller |
| Scripting | Global custom-plate reservation (`Plates_v1`, UpdateAsync), so a plate is unique across servers. Studio and failed DataStore calls must not block buying or spawning | the plate code and one new module |
| QA | Audit first (read only), then review each diff and try to break it | nothing |
| Research | Finish the research in `docs/LIVING_WORLD.md`, pick the 5 best changes for this map | that doc |
| World | Build the approved-by-lead picks: ambience, wind, reactive details, color pass | new `AmbienceController.client.luau`, `WeatherController.client.luau` |
| Vehicles (running) | Striker finish, Durango body, then the Taurus | `tools/blender`, `assets/vehicles` |

Rules for every agent: read CLAUDE.md first; stay in your own files; if you need a shared file (Remotes, VehicleService, DataService), write the change you need in your report and the lead makes it; validate and rate-limit every remote; run `bash scripts/check.sh`; say plainly what was not tested.

Order: QA audit, then UI + Gameplay + Scripting together, then QA on the diffs, then lead play test and one commit per job.

Kendrick went to sleep 2026-12-19 and said to keep building vehicles and the prompts above whenever usage comes back. Vehicles come first, then this wave.

## QA audit, 2026-12-19 (read only, not run in Studio; confirm before fixing)
- **UI job:** real models sit in `ServerStorage.VehicleModels`, which clients can't read (`DealerController:8-10`, `:217`, `:229` use the code-built body). Lead decides how to share them: copying every model to ReplicatedStorage costs memory on weak devices.
- **Gameplay job:** tased and downed cuffing, escort and seating work. Missing: cuffing on the move (`CuffService.checkCuffable`, `:437`). The booking zone may already be gone, so check `JailService.onBook` (`:222`) first.
- **Gameplay bug:** `JailService:286-287` adds the booking and the arrest stat before `creditArrest` (`:289`), so the arrest count may skip the farming guards. CLAUDE.md forbids that. Trace where the stat shows, then fix.
- **Scripting job:** `VehicleService.plateTaken` (`:396`) only knows cars spawned on this server, so two players can buy the same plate (`CustomizationService:168-198`). Likely files: CustomizationService, VehicleService, one new module.
- Correction 2026-12-19: the audit called radio on one key, crime-to-call toasts and Public Works radio missing. All three are built; what they need is testing (TASKS, Berkeley list).
- VehicleService, KeyService and TrafficStopService remotes read 2026-12-19 (code only): all rate limited and type checked. One fix: traffic stop reason no longer comes from the client. One open question in TASKS (dodging a stop by despawning).
- No hidden-state leaks or weak tables found in what was read.

Update 2026-12-19: the Durango revision (`docs/DURANGO_REVISION.md`) comes before the Taurus and before this wave.
