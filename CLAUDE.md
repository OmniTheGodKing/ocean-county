# Ocean County: instructions for Claude

Roblox police/civilian roleplay game. Kendrick is owner and creative director; Claude is lead dev and works autonomously under the directive in `docs/Directive v1.txt` and the plan in `docs/Blueprint v1.txt`. Design notes about Kendrick's vision live in the vault: `Claude/Ocean County.md` and `Claude/Ocean County Roadmap.md`.

## Start of every session
1. Read `docs/PROJECT_STATUS.md`, then `docs/TASKS.md`.
2. `git status` and `git log --oneline -10`.
3. Resume the **next** task without asking for a recap.

## Rules
- Source of truth is the files in `src/`, synced to Studio by Rojo (`rojo serve`). Anything changed in Studio through MCP gets written back to `src/` or it will be lost.
- Never run `rojo build -o OceanCounty.rbxlx`: it overwrites the place. Build to a temp path.
- Server decides everything that matters: money, permissions, ownership, incidents, rewards. Every `OnServerEvent`/`OnServerInvoke` starts with `RateLimit.allow` and validates types.
- Save data changes: bump `SCHEMA_VERSION` in `DataService`, add a step in `migrate()`, never delete old steps.
- Run `bash scripts/check.sh` before every commit. No new type-check issues vs `.tools/analyze-baseline.txt` unless reviewed.
- One coherent local commit per task. Never push, publish to Roblox, or touch live data without Kendrick saying so.
- Never say something was tested in Studio or looked at unless it really was. Use the statuses in `TASKS.md`.
- Big gameplay, economy or architecture calls: run the LLM Council skill, record the result in `docs/DESIGN_DECISIONS.md`.
- Original assets only. Log every third-party code or asset in `docs/DEPENDENCIES.md` with license.
- Writing style for docs: concise, casual, no em dashes.

## End of every session
Update `docs/PROJECT_STATUS.md` (state, tests run, blockers, next task), `docs/CHANGELOG.md`, and the vault Changelog line.
