# Changelog

## 2026-12-08
- Academy quiz per agency unlocks rank 2.
- XP and ranks for all six agencies; HUD shows rank; admin :rank, :xp, :cert.
- Radio with channels and presets; P1 calls announced countywide; arriving at a call marks you on scene.
- Incident system: refs, priorities, statuses, units. Dispatch runs on it. Fires, revives and robbery bookings close their incidents. Board shows P level, ref and unit status, with an On scene button. Robbery alarm throttled to one per register per 30s.
- Local Git with baseline commit. Pinned dev tools with Rokit. `scripts/check.sh` for static checks.
- Rate limits on every client-to-server remote. 20s vehicle spawn cooldown.
- Farming fixes: officers don't earn from tickets, one ticket per person per minute, arrest and revive pay once per pair per window.
- Only responders can clear dispatch calls.
- Paychecks skip AFK players.
- Save data v2: jail time and wanted status saved in the profile and kept across rejoins; leaving while cuffed works regardless of handler order.
- Project docs: CLAUDE.md, status, tasks, toolchain, architecture, decisions, testing, dependencies.
