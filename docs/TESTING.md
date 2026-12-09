# Testing

## Static (every commit)
`bash scripts/check.sh`: Rojo build, Selene (0 errors), luau-lsp compared to `.tools/analyze-baseline.txt`.

Known luau-lsp noise in the baseline: `pcall` return-count false positives, `Instance | true` from seat tables in VehicleService, `LoadCharacter` deprecation, BillboardGui casts. None are runtime bugs.

## Runtime checks still owed (need Studio)
Run each in Studio with API Services on. Two-player items use Test > Clients and Servers > 2 players.

| # | Check | Expected | Status |
| --- | --- | --- | --- |
| R1 | Spawn a car, spawn again right away | "Wait Ns" message, second car not built | owed |
| R2 | Ticket the same civilian twice within 60s (2 players) | Second ticket refused; officer gets no money | owed |
| R3 | Book the same suspect twice within 20 min | First booking pays, second says no bonus | owed |
| R4 | Revive the same player twice within 15 min | Second revive gives no pay | owed |
| R5 | Respond to a call, clear it; as another officer, try to clear a call you're not on | First clears; second has no Clear button | owed |
| R6 | Stand still 5+ min until a paycheck | "No paycheck: you've been AFK" | owed |
| R7 | Get wanted, leave, rejoin | Still wanted with the time that was left | owed |
| R8 | Get jailed, leave, rejoin | Back in a cell with the time that was left | owed |
| R9 | Leave while cuffed, rejoin | 5 minutes of jail | owed |
| R10 | Old save (pre-v2) loads | No errors, cash and cars intact, `version` = 2 | owed |
| R11 | Call 911, respond, press On scene, clear | Board shows OC ref, P2, your status; clearing removes it | owed |
| R12 | Start a fire as admin (`:fire`), put it out | Fire incident P1 appears, disappears when out | owed |
| R13 | Down a player, revive with EMS | Person-down P1 appears, closes on revive | owed |
| R14 | Rob a register, get booked | Robbery incident closes on booking; spamming the prompt makes one alarm per 30s | owed |
