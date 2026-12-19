# Swarm plan, 2026-12-19

Kendrick asked for specialist agents (UI, gameplay, scripting, QA) working in parallel with one lead. Claude's main session is the lead: it writes briefs, reviews every diff, runs the checks, play tests, commits. Agents never commit, push, publish, upload or touch live data.

| Agent | Job | Owns (nobody else edits) |
| --- | --- | --- |
| UI | Dealer preview and 3D package browser show the real car model, styled like the rest of the game | `DealerController.client.luau` and its preview helper |
| Gameplay | Arrest flow: cuff on the move or tased, locked escort, Arrest straight to jail. Grounds check, farming guards and arrest pay rules stay | `CuffService.luau`, `JailService.luau`, their client controller |
| Scripting | Global custom-plate reservation (`Plates_v1`, UpdateAsync), so a plate is unique across servers. Studio and failed DataStore calls must not block buying or spawning | the plate code and one new module |
| QA | Audit first (read only), then review each diff and try to break it | nothing |
| Vehicles (running) | Striker finish, Durango body, then the Taurus | `tools/blender`, `assets/vehicles` |

Rules for every agent: read CLAUDE.md first; stay in your own files; if you need a shared file (Remotes, VehicleService, DataService), write the change you need in your report and the lead makes it; validate and rate-limit every remote; run `bash scripts/check.sh`; say plainly what was not tested.

Order: QA audit, then UI + Gameplay + Scripting together, then QA on the diffs, then lead play test and one commit per job.
