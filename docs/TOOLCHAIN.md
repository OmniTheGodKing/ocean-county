# Toolchain

Checked 2026-12-08 on Windows 11.

| Tool | Version | Source | Use | Health check |
| --- | --- | --- | --- | --- |
| Git | 2.56.0 | system | Local commits (no remote) | `git status` |
| Rokit | 1.2.0 | github.com/rojo-rbx/rokit | Installs the tools below, pinned in `rokit.toml` | `rokit list` |
| Rojo | 7.7.1 | github.com/rojo-rbx/rojo | Sync `src/` into Studio, builds | `rojo --version` |
| luau-lsp | 1.70.1 | github.com/JohnnyMorganz/luau-lsp | Type analysis (`scripts/check.sh`) | `luau-lsp --version` |
| Selene | 0.33.0 | github.com/Kampfkarren/selene | Lint, config in `selene.toml` | `selene --version` |
| StyLua | 2.6.0 | github.com/JohnnyMorganz/StyLua | Formatter (not enforced yet, would reformat every file) | `stylua --version` |
| Node | 26.14 | system | Scripted text edits, future tooling | `node -v` |
| Python | 3.15 (`py -3`) | system | Vault index script | `py -3 --version` |
| Blender | 5.3 | system | 3D assets (not used yet) | Blender MCP is connected to Claude |
| Roblox Studio MCP | built into Studio | create.roblox.com/docs/studio/mcp | Playtest, console, screenshots, run Luau, insert assets | **not connected**, see below |
| GitHub CLI | missing | | Not needed: no remote yet | |

Rokit tools live in `%USERPROFILE%\.rokit\bin`; `scripts/check.sh` adds it to PATH. Type definitions for luau-lsp download to `.tools/` (gitignored).

## Daily commands
- Checks: `bash scripts/check.sh` (Rojo build to temp, Selene, luau-lsp vs baseline)
- Live sync: `rojo serve`, then Studio > Plugins > Rojo > Connect

## Setup checklist (Kendrick, one time)
1. Open Roblox Studio with the Ocean County place.
2. Open **Assistant**, click **...** > **Manage MCP Servers**, turn on **Enable Studio as MCP server**.
3. In a terminal, run:
   ```
   claude mcp add --scope user Roblox_Studio -- cmd.exe /c %LOCALAPPDATA%\Roblox\mcp.bat
   ```
   (`mcp.bat` is already installed on this PC.) Or use Studio's Quick connect dropdown and pick Claude Code.
4. Restart Studio and the Claude app. Leave Studio open with the place loaded when you want Claude to test.
5. Game Settings > Security > **Enable Studio Access to API Services** (needed for save data in playtests).

What it unlocks: `start_stop_play`, `get_console_output`, `screen_capture`, `execute_luau`, simulated keyboard/mouse, `search_asset`/`insert_asset`. MCP clients can read and change open places, and `save_place` never publishes.

## Fallbacks
- No Studio MCP: static checks only, and runtime test steps get written into `TESTING.md` for Kendrick.
- Visual work: Blender MCP renders can be checked, but in-game look still needs Studio screenshots.
