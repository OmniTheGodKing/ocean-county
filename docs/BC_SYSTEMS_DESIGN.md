# Berkeley County set: build contract

How systems 2 to 8 of `Feature Spec v1.txt` fit the code. The spec says what, this says where. Read `CLAUDE.md` first, its rules win.

## Rules for everyone
- `--!strict`, one service per file, comment the why. Copy the style of the file next to yours.
- Every remote handler starts with `RateLimit.allow(player, key, perSecond, burst?)`, then type checks, then permission checks. The client never sends prices, ownership, positions or who is a suspect.
- Nothing about wanted, warrant, grounds or suspicion goes to a client, not in an attribute, a remote or an error message. A refused action gives the same text whatever the hidden state is.
- All UI uses `UI.luau` helpers and works at 390 px wide (phone) and with touch: every key has a button.
- Only touch files you own. Need something in another file? Say so in your report.
- Already wired, don't edit: `default.project.json` remotes, `Main.server.luau`, `DataService` schema v14, `Controls.luau`. Fill in the stub service with your name on it.
- Do not commit, push, publish, upload assets, save the place, or use Studio. The lead does the Studio tests.
- Check with `bash scripts/check.sh`. Others are editing at the same time, so only worry about issues in your files.

## Keys
| Key | Was | Now |
| --- | --- | --- |
| N | 911 | Radio mic on / off |
| ; | free | Call 911 (also in the phone and the action bar) |
| B | Book in a booking zone | Arrest the person you have cuffed |
| E (hold) | Escort | Cuff the person in front of you; tap on a cuffed person to let go or take hold |
| J | MDT panel | MDT (Queries, Map, Bolos, Active Units) |
| C | Calls board | Calls board for fire, EMS and job players; opens the MDT's Queries tab for law |
| ' | free | Surrender (hands up), everyone |

## Save fields (v14, already added)
- `gear: {[itemId]: true}` bought-once store items
- `outfits: {[outfitId]: true}` bought outfits, `outfit: {[teamId]: outfitId}` what they last wore
- `packages: {["vehicleId:packageId"]: true}` bought packages
- `vehicleSetup: {[vehicleId]: {package: string?, lights: {[string]: boolean}?}}` last setup
- Radio choices go in `settings.radio`

## Remotes (already added)
`MDTQuery` RF, `CallToast` RE, `VoiceMode` RE, `LessLethal` RE, `Surrender` RE, `Locker` RF, `Store` RF, `EquipmentAction` RE, `Dealer` RF.

## Owners
| System | Server | Shared | Client |
| --- | --- | --- | --- |
| A. MDT + call pipeline | IncidentService, DispatchService, BoloService, CrimeService, FireService, PowerService, SignalService | Places, MapData (new) | DispatchController, MDTController (new), Minimap (new) |
| B. Radio and voice | RadioService, VoiceService (stub) | Radio | RadioController |
| C. Arrest and less-lethal | CuffService, JailService, LessLethalService (stub) | Charges | CuffController, JailController, PoliceTools |
| D. Clothing locker | WardrobeService (stub), TeamService | Outfits (new) | LockerController (new) |
| E. Store and equipment | StoreService, EquipmentService (stubs), WeaponService | StoreItems (new) | StoreController, EquipmentController (new), Weapons |
| F. Vehicle dealer | VehicleService, VehicleDressing, DealerService (stub), CustomizationService | Vehicles, VehiclePackages (new), VehicleLighting | VehicleController, DealerController (new) |

## A. MDT and the pipeline
- `IncidentService.CreateArgs` gains optional `title`, `info`, `initiator`, `maxUnits` (default 6). Missing ones are derived from the category, so old callers keep working.
- `Places.describe(position) -> {place: string?, address: string, district: string}`. Addresses come from the street list: nearest street, house number from distance along it, "100 block of Main St" style. Generate `MapData.luau` from `tools/map/downtown.js` with a small node script in `tools/map`.
- Position on the board is approximate until a unit attaches: round it to about 40 studs and label it approximate. Details are only sent to attached units.
- `DispatchService.open` fires `CallToast` to the receiving teams in the same frame. No delays in front of store, vault, fire or room breach.
- MDT units: callsign, name, agency, status, current call. Law sees law, fire and EMS.
- Records search takes name, username, plate or callsign. Results list only says what anyone could see (name, callsign, agency or "Civilian"). Opening a person follows the existing identity grant; without it, the existing refusal text. Plates as today.
- Request Units adds a linked call for the other service at the same scene, once per service per incident, attached units only.
- Non-crime announcements go through `RadioService.broadcast("Primary", text, nil)`, once per event.
- Minimap: round, bottom left, drawn from `MapData`. Shows you, your call marker, and your own agency's units. Never suspects.

## B. Radio and voice
- Tabs: Primary (all responders and Public Works), Alt (same people, quieter), Team (your agency), Watchlist (law only; BOLO and warrant-for-vehicle notices land here). Start on No Channel with a prompt.
- `RadioService.broadcast` keeps working with the old ids: County means Primary, agency ids mean that agency's Team.
- Players on No Channel still get P1 lines in the radio log, so nobody misses a panic.
- Voice uses the Audio API (AudioDeviceInput, Wire, AudioEmitter, AudioListener, AudioDeviceOutput). The server owns the wires. N on: your mic goes to people on your channel and not to the people next to you. N off: proximity only. No voice access: everything still works as text.
- Cuffed, jailed or downed players can't transmit. Deafen only affects you.

## C. Arrest
- Cuff: handcuffs out, hold E 1.2s within 8 studs (0.5s if they're tased, downed or have their hands up). Server times the hold itself.
- A cuffed person goes straight to being held in front of the officer. Letting go leaves them cuffed and standing. Putting them in a car still works.
- Arrest (B or the button): pick charges, then they go straight to a cell. No booking zone. Grounds, charge support, pay and farming guards stay exactly as they are in `JailService` and `ProgressionService`.
- Taser: 2 shots, then 12s reload, 18 studs, 5s down. Ragdoll with constraints, always recovers, no damage. Baton: short stun. Police only. Never on jailed or already cuffed people.

## D. Locker
- Outfits per team plus work clothes per civilian job. Uniforms are free. A few dress or specialty pieces cost game cash once. SWAT, SERT and ERT kits use `ProgressionService.requirements` with `TeamConfig.units`.
- Worn only after Equip. Comes back after a respawn on the same team. Comes off when you leave the team.
- Textures can't be uploaded tonight: make original shirt and pants templates as PNG in `assets/clothing` with a manifest, leave the asset id empty, and fall back to body colors plus gear parts.

## E. Store
- See the table in `DESIGN_DECISIONS.md` for prices. Tiers: Firearm, Equipment. No gamepass anything.
- Issued free with the job: handcuffs, taser, baton, flashlight, radar gun, pistol.
- Placed equipment: server places it, max 8 per player, gone after 10 minutes, when its owner leaves, or on pickup. Spike strip and stop stick flatten tires: the car slows to 35% and pulls, until repaired or 3 minutes pass. Only police can place them, and never within 30 studs of a spawn.

## F. Dealer
- Browse, Purchase, Spawn. Packages change markings, paint and which lights exist. Regular, Unmarked and Ghost for agencies. Trim packages for civilian cars.
- Light options: grille, side windows, dash. Off means those parts don't exist on the car, they aren't just dark.
- Preview in a ViewportFrame from the same builder the server uses.
- Spawn Vehicle and Select Weapons are hold prompts (0.8s) at agency pads.
