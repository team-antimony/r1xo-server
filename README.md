# r1xo-server

[![License: AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](#license)
[![Game: Call of Duty: Online 3.19.26.22](https://img.shields.io/badge/game-3.19.26.22-555)](#requirements)
[![Status: work in progress](https://img.shields.io/badge/status-work%20in%20progress-orange)](#status)

Native dedicated server for **Call of Duty: Online** (`3.19.26.22`, build `1649370`) — the server half of the [r1xo](https://github.com/team-antimony/r1xo-client) preservation project.

`r1xo-server` descends from [CoD4x](https://github.com/callofduty4x/CoD4x_Server) and speaks the retail 3.19 wire protocol directly. Retail clients connect just as they would to an official dedicated server — no extra client hooks or proxies required.

- **New to hosting?** Follow the [Server Host Quick-Start](https://r1xo.imaginary.network/docs/install/server) or [online docs](https://r1xo.imaginary.network/docs).

## Status

> [!IMPORTANT]
> **Pre-release software — no game files included.** `r1xo-server` is under active development and provided "as is" without warranty. It ships **no retail game files** and is not affiliated with, authorized by, or endorsed by Activision or Tencent.

- **What works today:** Bots and retail clients join, spawn, and play full multiplayer matches (with ZM/coop in progress). Weapon prediction, snapshots, scoreboard, killcam, and profiles are verified against the retail client.
- **Automated QA gate:** `tests/test_codol_spec_qa.py` boots the debug build with bots on a loopback port and enforces zero script errors, zero `[SPEC:*]` violations, zero human Pmove fallbacks, and balanced mantles.
- **Tracking & scope:** Remaining parity items live in [docs/CODOL_PORT.md](docs/CODOL_PORT.md); user-visible changes live in [CHANGELOG.md](CHANGELOG.md). Legacy CoD4x plugins were removed and are not supported.

## Quick start

### Windows

```powershell
# 1. Build the release server (bin\codoMP_319.exe)
powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL.ps1 -Jobs 8

# 2. Supply server\data\ from r1xo-server-<ver>.zip
#    (contains base\main\r1xo_svr_scripts.iwd, botnames.txt, and server.cfg; kept out of git)

# 3. Start the server
.\start-server.ps1                     # Public MP (UDP 28962, war on mp_nuked, listed on master)
.\start-server.ps1 -Mode private       # Private match with cheats (UDP 28970)
.\start-server.ps1 -DryRun             # Print the resolved command line without starting
# .\start-server.ps1 -Mode zm          # Reserved; ZM configstrings not shipped yet
```

### Linux (headless via Wine WoW64)

No native Linux build is required — any recent Wine with 32-bit PE support works (`wine --version`):

```bash
./start-server.sh -GameDir /games/codol
# ./start-server.sh -Mode zm -BindIp 0.0.0.0 -Rcon 'change-me'   # ZM not shipped yet
```

- Sets `CODOL_HEADLESS=1`, maps all paths through `Z:`, and defaults `WINEDEBUG=-all` / `WINEDLLOVERRIDES=mscoree,mshtml=`.
- If a native `bin/codoMP_319` exists, the launcher prefers it automatically.

### Common launch switches & headless mode

- **Wrapper flags:** `-Map`, `-Gametype`, `-Port`, `-BindIp`, `-Master` / `-NoMaster`, `-JoinPassword`, `-Mod`, `-FastDl`, `-Motd`, `-Cheats`, `-Hidden`, `-Exe` (documented in the script header).
- **Connecting:** Clients join with `+connect <host>:<port>` or through the r1xo Server Browser (`F6`).
- **Headless / service mode (`CODOL_HEADLESS=1`):** Skips the Win32 console window and message boxes. Output goes to `stdout`/`stderr` + `qconsole.log`, and console commands read from `stdin` (ideal for Wine, `systemd`, and IW4M-Admin).

## Key features

- **Retail gameplay parity:** Uses the game's `PM_Weapon` by default (`bg_weaponDispatch 0`), matching retail movement, spread, mantling, diving, offhand, and akimbo behavior.
- **In-place asset loading:** Decodes `ff_*.ifs` zones and `lf_*.ifs` streamed models directly in memory from your retail IIPS set — no extraction or cache bloat.
- **Dynamic world entities:** Clipmap/prefab entities collide and take damage, and spawn keys (`script_noteworthy`, `script_label`, `role`, `spawn_marker`, `modelscale`) survive spawning so `getEntArray` and scaled props behave as authored.
- **Full multiplayer match loop:** Bots, all shipped MP gametypes, killstreaks (UAV, Counter-UAV, Airstrike, Helicopters, Sentry, Airdrop, AC-130, Nuke), killcam, live scoreboard, FastDL, MOTD, and cheats-enabled private matches.
- **Session reliability:** Clients receive a fresh gamestate after map changes, and debug-only snapshot markers never leak onto the release wire.
- **Profiles & progression:** Rank/XP, challenges, loadouts, and the secure-profile push used by r1xo.
- **Extended GSC scripting:** C-style preprocessor (`#define`, `#if`, `#insert`), ternary lowering (`?:`), runtime `replaceFunc`, reloadable overlays, and clean per-file script mods.
- **Debug & QA tooling:** `codoMP_319_debug.exe` ships with zone canaries, stack protection, crash minidumps, spec checks, and subsystem traces; native tests and QA decoders live in `tests/`.

## Requirements

### To run

Game files are **not** included. Supply:

| Requirement | What it provides |
|---|---|
| **Clean retail Call of Duty: Online (`3.19.26.22`)** | Maps, startup zones, streamed models (mounted in memory from IIPS), `usermaps\`, and archive keys from `codoMP_client_shipRetail.exe`. |
| **Release package `server\data\` folder** | `base\main\r1xo_svr_scripts.iwd`, `botnames.txt`, and `server.cfg` (shipped in `r1xo-server-<ver>.zip`, kept out of git). |

### To build from source

- **Windows:** [MSYS2](https://www.msys2.org/) at `C:\msys64` with the `mingw32` toolchain (`gcc`, `nasm`, `make`).
- **Linux:** 32-bit toolchain (`gcc-multilib`, `nasm`, `make`).

## Build commands

| Command | Result |
|---|---|
| `tools\BUILD-CODOL.ps1 -Jobs 8` | Release `bin\codoMP_319.exe` |
| `tools\BUILD-CODOL.ps1 -ObjectsOnly` | Compile check only (no link) |
| `tools\BUILD-CODOL-DEBUG.ps1` | Debug `bin\codoMP_319_debug.exe` + `.map` (red icon) |
| `make GAME=codol319` (or `tools/build_codol_linux.sh`) | 32-bit Linux build |
| `make test-codol` (32-bit Linux / WSL) | Native unit tests (MSYS2 target errors intentionally) |
| `python tests\...` | QA decoder and oracle tests (some require `R1MOD_DATA`) |

> [!TIP]
> A failed link removes the output binary — keep a known-good backup copy before rebuilding.

## Documentation

| Document | What it covers |
|---|---|
| [docs/CODOL_PORT.md](docs/CODOL_PORT.md) | 3.19 port measurements, wire formats, and parity status |
| [docs/CODOL_SOURCE_LAYOUT.md](docs/CODOL_SOURCE_LAYOUT.md) | Map of CoD: Online subsystems in the source tree |
| [scripts/README.md](scripts/README.md) | Server scripts, load order, and `codol_scriptMods` |
| [scripts/r1xo/README-gsc.md](scripts/r1xo/README-gsc.md) | GSC preprocessor, ternary, `replaceFunc`, and `r1xo\util` |
| [CHANGELOG.md](CHANGELOG.md) | User-visible changes by release |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Commit, changelog, and documentation rules |
| [NOTICE.md](NOTICE.md) | Pre-release disclaimer, third-party notices, and script provenance |

## Relationship to r1xo-client

`r1xo-server` and [r1xo-client](https://github.com/team-antimony/r1xo-client) release separately. The r1xo launcher can start this server automatically for Custom Games, `cx_rcon` and `cx_mod` control it over RCON, and paired features (such as playercards and secure-profile push) are documented in the client docs.

## Credits

- [CoD4x](https://github.com/callofduty4x/CoD4x_Server) — engine and server base (Ninja, TheKelm, IceOps)
- **IW4OL** — CoD4x fork this server descends from
- **Nucleur** — `sh1x` CoD: Online (2.6.9.7) server inspiration for compat pack and `home-template`
- [Quake III Arena](https://github.com/id-Software/Quake-III-Arena) — engine base and botlib
- [iw4x](https://github.com/iw4x/iw4x-client), [iw3x-port](https://github.com/iw4x/iw3x-port), [OpenAssetTools](https://git.alterware.dev/zone/OpenAssetTools), [gsc-tool](https://github.com/xensik/gsc-tool) — research and tooling
- [plutoniummod/iw5-scripts](https://github.com/plutoniummod/iw5-scripts), [t5-scripts](https://github.com/plutoniummod/t5-scripts), [Black-Ops-1-GSC-Raw-Dump](https://github.com/AtomicLizard99/Black-Ops-1-GSC-Raw-Dump) — GSC references
- **alpha0022** — CoD: Online 1.1.1.13 server research

## License

Licensed under GNU AGPL v3 or later (`AGPL-3.0-or-later`); see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).

Under AGPL Section 13, anyone running a modified server accessible to remote users over a network must offer them its Corresponding Source.

Call of Duty: Online belongs to Activision and Tencent. This repository contains none of its executables, zones, or keys. Third-party notices and the provenance of `scripts/overlay319` and `r1xo_svr_scripts.iwd` are documented in [NOTICE.md](NOTICE.md#game-script-and-baseline-archive-provenance).
