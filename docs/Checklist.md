# Ocean County: Dev Checklist

Living list. Tick items as they land; each one notes files touched and whether it was tested in Studio. Plan: `docs/Blueprint v1.txt`. Findings: `docs/Audit.md`.

## Foundation
- [x] Code audit and docs (`docs/Audit.md`) (2026-12-08, read only)
- [ ] Decisions in Audit section 6 answered
- [ ] `shared/Util.luau` + `shared/RateLimit.luau`, applied to all 14 remotes
- [ ] Vehicle spawn cooldown (20s)
- [ ] Farming fixes: citation pay, arrest pair cooldown, revive pair cooldown
- [ ] Dispatch: clear permissions, MDT/action rate limits, board only resent on change
- [ ] AFK check for paychecks
- [ ] Profile schema v2 + migration (version, wanted, jail time moved in, agencies, jobs, settings)
- [ ] Bans to `Players:BanAsync`, admin action log
- [ ] `IncidentService` (IDs, P1-P3, statuses, completion IDs); Dispatch on top
- [ ] Unit status + radio channels
- [ ] `ProgressionService` (XP, ranks per agency)
- [ ] Certifications + academy
- [ ] Vehicle abstraction (A-Chassis ready)
- [ ] Road/spline system

## V1 launch
- [ ] Greenville roads, highways, five communities, core facilities
- [ ] Original fleet + dealership expansion
- [ ] Traffic stops
- [ ] Wanted levels 1-4, robbery tiers, criminal reputation
- [ ] Dart-tag pursuit
- [ ] Tow job
- [ ] Housing (basic)
- [ ] Vehicle customization, fuel, repairs
- [ ] NPC medical calls, 90s downed window
- [ ] Fire categories + rescue
- [ ] Body cam
- [ ] Weather + day/night
- [ ] Mobile UI pass
- [ ] Moderation reports + logs
- [ ] Economy pass
- [ ] Closed multiplayer test

## Post-launch
- [ ] Specialties, K9, drone/RTCC, SBI cases
- [ ] Expanded housing, businesses, coastline
- [ ] Seasonal events, more vehicles, bigger county
