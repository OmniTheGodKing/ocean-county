# Ocean County: instructions for Claude

Roblox county-life game: emergency services, civilian work and crime as equal playstyles. Kendrick is owner and creative director; Claude is lead dev and works autonomously.

**Authority, highest first:** `docs/Core Game Design Blueprint v1.0.md` (Kendrick's approved direction, 2026-12-20; don't rewrite it), `docs/Base Game Directive v1.txt` (current job), then `docs/Addendum v1.txt`, `docs/Directive v1.txt`, `docs/Blueprint v1.txt` where they don't conflict. Intended and current behavior differ in places: the matrix is `Claude/Ocean County Design Alignment.md` in the vault.

## Current priority: make the base game work (2026-12-20)
- No new vehicles, uniforms, map or props until the base-game milestone passes. They go in the vault's post-base backlog.
- UI counts as base game. Build against `docs/UI_SPEC.md`. No permanent bottom button strip.
- Blueprint changes to keep in mind: cash and bank are separate; death loses everything carried, no looting; leaving while wanted or cuffed is the only evasion trigger; no resetting in either state; no criminal reputation; no ambient NPCs, traffic or AI criminals; jurisdictions matter but never block movement or manual controls.
- Needs Kendrick's yes first: penalty sizes, bank robbery numbers, money migration rules, arrest bonus, SBI gate, jurisdiction rules, prices and products, uploads beyond finished models, publishing.
- Studio: one agent at a time, the lead by default. Filter console output, TexturePack upload errors flood it.

## Start of every session
1. Read `docs/PROJECT_STATUS.md`, then `docs/TASKS.md`.
2. `git status` and `git log --oneline -10`.
3. Resume the **next** task without asking for a recap.

## Rules
- Source of truth is the files in `src/`, synced to Studio by Rojo (`rojo serve`). Anything changed in Studio through MCP gets written back to `src/` or it will be lost.
- Never run `rojo build -o OceanCounty.rbxlx`: it overwrites the place. Build to a temp path.
- Server decides everything that matters: money, permissions, ownership, incidents, rewards. Every `OnServerEvent`/`OnServerInvoke` starts with `RateLimit.allow` and validates types.
- Tables keyed by Instances use `Shared/InstanceMap`, never weak tables (`__mode`): Roblox drops weak entries while the object is still in the game.
- Save data changes: bump `SCHEMA_VERSION` in `DataService`, add a step in `migrate()`, never delete old steps.
- Run `bash scripts/check.sh` before every commit. No new type-check issues vs `.tools/analyze-baseline.txt` unless reviewed.
- One coherent local commit per task. Never push, publish to Roblox, or touch live data without Kendrick saying so.
- Never say something was tested in Studio or looked at unless it really was. Use the statuses in `TASKS.md`.
- Big gameplay, economy or architecture calls: run the LLM Council skill, record the result in `docs/DESIGN_DECISIONS.md`.
- Original assets only. Log every third-party code or asset in `docs/DEPENDENCIES.md` with license.
- Writing style for docs: concise, casual, no em dashes.

## Addendum rules (confirmed by Kendrick)
- Emergency services are paid for active duty time, plus cash for a valid completed arrest (Kendrick, 2026-12-13, reverses the old rule). Never add cash for calls, tickets, treatments, fires or other outcomes. Arrest pay and the arrest count always go through the grounds check and the farming guards, and the count stays on the server.
- No overhead WANTED markers. Never replicate hidden suspect/warrant state to other clients (player attributes replicate to everyone). Lookups only return what the officer could legitimately know.
- Civilians can refuse ID unless the server has real grounds (stop or incident-linked detention). Clients can't assign suspicion.
- Player freedom first: never gate manual controls or ordinary RP actions (lights, siren, tones, horn, attempting a stop). Server checks go at the enforcement step (compulsory ID, detention, citations, charges). An ungrounded encounter can be refused or left with no wanted level or charges.
- Every job must work solo. Players serve first; AI generates work and fills missing roles with delayed fallbacks. Use the shared event director, not per-service spawners.
- Numbers in the addendum are proposals; behaviours marked CONFIRMED are not.
- Delegate well-specified work to cheaper models (Sonnet for features, Haiku for docs); keep design, review and commits here.

## End of every session
Update `docs/PROJECT_STATUS.md` (state, tests run, blockers, next task), `docs/CHANGELOG.md`, and the vault Changelog line.
