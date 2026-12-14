# Ocean County: instructions for Claude

Roblox police/civilian roleplay game. Kendrick is owner and creative director; Claude is lead dev and works autonomously under the directive in `docs/Directive v1.txt` and the plan in `docs/Blueprint v1.txt`, as amended by `docs/Addendum v1.txt` (the addendum wins where they conflict). Design notes about Kendrick's vision live in the vault: `Claude/Ocean County.md` and `Claude/Ocean County Roadmap.md`.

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
