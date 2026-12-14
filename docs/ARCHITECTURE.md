# Architecture

Flat layout, kept on purpose (see `DESIGN_DECISIONS.md`).

| Folder | In Studio | Holds |
| --- | --- | --- |
| `src/shared` | ReplicatedStorage.Shared | Config both sides read: teams, vehicles, jobs, charges, economy |
| `src/server` | ServerScriptService.Server | One module per system, started in order by `Main.server.luau` |
| `src/client` | StarterPlayerScripts.Client | UI and input, one controller per system |
| `vendor/` | ServerScriptService.Vendor | Third-party code (ProfileStore) |

Remotes are declared in `default.project.json` (ReplicatedStorage.Remotes).

## Start order (`Main.server.luau`)
MapBuilder, DataService, CuffService, JailService, DispatchService, CrimeService, WeaponService, VehicleService, JobService, FireService, AdminService, TeamService (last, since it hands out loadouts other systems filled).

## Sources of truth
| Data | Owner | Saved |
| --- | --- | --- |
| Cash, record, citations, owned cars, jail, wanted, progression | `DataService` profile (ProfileStore, `PlayerData_v1`, version in `SCHEMA_VERSION`) | yes |
| Bans | `AdminService` DataStore `Bans_v1` (moving to `Players:BanAsync`) | yes |
| Old jail time | `JailTime_v1` DataStore, read once per player then ignored | legacy |
| Wanted / jailed / cuffed / downed right now | Player attributes set by the server | via hooks |
| Dispatch calls, spawned cars, job targets | Service tables | no |

## Jobs menu
`JobList` (shared) merges `TeamConfig` (agencies) with `Jobs` (civilian jobs). `TeamService` checks and assigns, `CallsignService` owns callsigns, `ProgressionService` owns requirements and arrest credit. SWAT, SERT and ERT aren't teams: `TeamConfig.units` holds their unlock rules for the Clothing Locker, which isn't built yet.

## Incidents
`IncidentService` owns every emergency (in memory only). `DispatchService` is the view: it shows incidents to the right teams and handles 911, respond, status, clear and panic. Systems open incidents with `DispatchService.open({...})` and close them with `IncidentService.resolve(id, text, cancelled?)`. Rewards should check `IncidentService.claimReward(id, player)` so each player is paid once per incident.

## Rules between modules
- `RateLimit` has no dependencies. Everything else may require it.
- `DataService.onLoaded(fn)` and `DataService.onLeaving(fn)` are how other systems save their own state. Leaving hooks run before the final save. Don't rely on PlayerRemoving order.
- No circular requires. CuffService and JailService talk through the hooks table passed in `Main`.
