# Ocean County

Roblox police roleplay game. Design notes live in the vault: `Claude/Ocean County.md`.

## How it works
Code lives here as files. Rojo syncs it into Roblox Studio live. The map gets built in Studio and saved in the place file.

## First time
1. Build the place file: `rojo build -o OceanCounty.rbxlx`
2. Open `OceanCounty.rbxlx` in Roblox Studio, then save it to Roblox (File > Publish to Roblox) so the map is backed up.

Don't run `rojo build` again after you start building the map: it overwrites the place file. Use `rojo serve` from then on.

## Every session
1. In this folder, run `rojo serve`
2. In Studio, open the Plugins tab, click Rojo, then Connect
3. Code changes here show up in Studio right away. Hit Play to test.

## Layout
| Folder | Ends up in | What's in it |
| --- | --- | --- |
| `src/shared` | ReplicatedStorage.Shared | Config both sides read (teams, charges, vehicles, jobs, economy) |
| `src/server` | ServerScriptService.Server | Server systems, one service per file, started by `Main.server.luau` |
| `src/client` | StarterPlayerScripts.Client | UI and client code |
| `vendor` | ServerScriptService.Vendor | Open-source libraries we didn't write (see below) |
| `refs` | (not synced) | Art style reference images |

`*.server.luau` = Script, `*.client.luau` = LocalScript, plain `.luau` = ModuleScript.

## Controls
| Key | What it does |
| --- | --- |
| M | Jobs menu (teams, units, civilian jobs, callsign) |
| F | Use prompts: get in a car, take a job, work, revive, put out a fire |
| E | Rob a store (hold). Police: escort a cuffed player |
| V | Vehicle menu (spawn, flip, despawn) at a pad |
| W A S D | Drive |
| L / H | Police lights / siren |
| Click | Police with cuffs: cuff or uncuff |
| G | Police: put the escorted suspect in the nearest car |
| B | Police: book a suspect in a booking zone |
| T | Police: write a ticket |
| N | Call 911 |
| C | Police/Fire/EMS: calls board |
| J | Police: MDT (look up a plate or a name) |
| P | Police: panic button |

## What's built
- **Teams:** GPD, Civilian, OCSO, CSHP, SBI, OCFD, OCEMS, plus SWAT, SERT and ERT as units (SBI and the units unlock through play). Config in `src/shared/TeamConfig.luau`.
- **Money and saving:** cash, arrest record, tickets and owned cars save with ProfileStore. Paychecks every 5 minutes.
- **Police:** handcuffs, escort, seat in car, taser, tickets, booking and jail with charges, MDT, calls board, panic button. Valid arrests pay and count toward unlocking units.
- **Jail:** timed sentences from `src/shared/Charges.luau`. Time saves if you leave. Leaving while cuffed gets 5 minutes.
- **Vehicles:** code-built cars with working seats, steering and brakes. Free cars per team, civilian cars to buy at Greenville Motors. Config in `src/shared/Vehicles.luau`.
- **Crime:** rob stores and the bank (silent alarm calls police), wanted status, buy a pistol at Carolina Arms.
- **Weapons and medical:** pistols, getting downed instead of dying, EMS or Fire can revive you.
- **Jobs:** trucker, bus, taxi (driving routes) and stocker, mechanic, construction, farmer, logger (work spots). Config in `src/shared/Jobs.luau`.
- **Fire:** random fires while OCFD is on duty.
- **Map:** a placeholder county gets built if `Workspace.Map` doesn't exist.

## Admin commands
Type in chat: `/money name 500`. (`:` works too, but the chat box can eat it as an emoji shortcut.) Admins are the game owner, anyone in `ADMINS` in `AdminService.luau`, and everyone in Studio.

`kick name [reason]`, `ban name [reason]`, `unban userId`, `tp name`, `bring name`, `team name teamId`, `jail name seconds`, `release name`, `money name amount`, `unwant name`, `arrests name count`, `fire`, `announce message`

## Saving
- Player data uses ProfileStore (store `PlayerData_v1`). It autosaves, saves when you leave, and locks each profile to one server so cash can't be duped.
- In Studio it saves nothing unless API access is on: Game Settings > Security > Enable Studio Access to API Services.

## Open-source code
| Library | Where | License | Why |
| --- | --- | --- | --- |
| [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) | `vendor/ProfileStore` | Apache-2.0 | Save data |

Keep each library's `LICENSE` file next to it. `SOURCE.txt` says which version we copied.

## For builders: jail
Make a folder `Workspace > Jail` with:
- `BookingZone`: see-through, non-colliding boxes (as many as you want: GPD station, county jail). Officers stand inside to book.
- `CellSpawn`: parts inside the cells. Inmates get sent to a random one.
- `ReleasePoint`: one part outside where people get let out.

Until that folder exists, the game builds a grey placeholder box jail south of spawn, with a blue booking zone next to the GPD spawn pad.

## For builders
- **Spawns:** place a SpawnLocation, set `Neutral` off and `TeamColor` to the team's color (GPD = Navy blue, Civilian = Medium stone grey). Until one exists, the game drops a placeholder pad.
- **Loadouts:** put Tools in `ServerStorage > Loadouts > GPD` (or `Civilian`). Players get them on every spawn.
