# r1xo-server

[![License: AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](#license)
[![Game: Call of Duty: Online 3.19.26.22](https://img.shields.io/badge/game-3.19.26.22-555)](#requirements)
[![Status: work in progress](https://img.shields.io/badge/status-work%20in%20progress-orange)](#status)

Native dedicated server for **Call of Duty: Online 3.19.26.22** (build `1649370`) — the server half of the
[r1xo](https://github.com/team-antimony/r1xo) preservation project.

`r1xo-server` is a fork of [CoD4x](https://github.com/callofduty4x/CoD4x_Server) that ports the game's own server
logic into the IW4OL engine and speaks the 3.19 wire protocol directly. A 3.19 client connects to it as it would to a
retail dedicated server: no client hooks, no injection, no proxy.

## Status

Work in progress. Bots and real 3.19 clients join, spawn and play full matches (MP, plus work-in-progress ZM/coop);
weapon prediction, snapshots, scoreboard, killcam and profiles have been checked against the retail client. The
server's stability harness (`tests/test_codol_spec_qa.py`) boots the debug build with bots on a spare loopback port
and enforces zero script-runtime errors, zero `[SPEC:*]` violations, zero human Pmove fallbacks and balanced mantles;
a live human prediction capture is the remaining gate. The remaining port and parity items are tracked in
[docs/CODOL_PORT.md](docs/CODOL_PORT.md); user-visible changes are in [CHANGELOG.md](CHANGELOG.md). The legacy CoD4x
plugin sources were removed: plugins are not a supported surface of this server.

## Features

- **3.19 gameplay code.** 3.19's own `PM_Weapon` is the default authority (`bg_weaponDispatch 0`), with the
  engine's weapon machine kept only as a debug fallback. Player state, entity state and the entity-event map are
  translated to the engine; movement, spread, mantling, diving and the offhand/akimbo paths follow retail.
- **3.19 assets, read in place.** `ff_*.ifs` zone members and `lf_*.ifs` streamed models are decoded in memory — no
  extraction, no cache writes. Start-up modules, engine tables and map zones all mount from the IIPS set; NCS,
  weapon, attachment and table readers open 3.19 zones natively.
- **Dynamic world entities.** Clipmap/prefab entities collide and take damage, and map spawn keys
  (`script_noteworthy`, `script_label`, `role`, `spawn_marker`, …) plus per-entity `modelscale` survive spawning, so
  GSC `getEntArray` queries and scaled props behave as authored.
- **Match features.** Bots, all multiplayer gametypes in the shipped script set, killstreaks (UAV, counter-UAV,
  airstrike, helicopter family, sentry, airdrop, AC-130, nuke), killcam, a server-pushed live scoreboard, FastDL,
  MOTD and private matches with cheats.
- **Session robustness.** A client that finished loading receives a fresh gamestate after a map change, and
  debug-only snapshot markers never reach the release wire.
- **Profiles and progression.** Rank/XP, challenges, loadouts and the secure-profile push used by r1xo clients.
- **Scripts on the native server.** GSC with the project's preprocessor (`#define`, `#if`) and a lowering pass that
  rewrites ternaries and helpers before compilation, a reloadable overlay chain and mods that replace only the files
  they carry.
- **Debug build.** Separate `codoMP_319_debug.exe` with zone canaries, stack protection, crash minidumps, spec
  tracking and per-subsystem traces. Native unit tests, the spec/stability harness (`tests/test_codol_spec_qa.py`)
  and independent QA decoders live under `tests/`.

## Design

The retained IW4OL/CoD4x engine (scheduler, zone loader, GSC VM, Win32 layer) stays intact; the game layer is
replaced by CoD Online code under `src/codol/`:

- `net/` and `snapshot/` speak the 3.19 wire format, with field tables generated from the retail client and native
  `playerState`/`entityState` encoders.
- `r319/` holds the 3.19 `PM_Weapon` and movement port, the server default and unit-tested against retail timings.
- `assets/` opens `ff_*.ifs`/`lf_*.ifs` in place and reads v461 zones, start-up modules and engine tables.
- `collision/` runs collision and damage for dynamic clipmap/prefab entities.
- `script/` adds the builtins, macro preprocessor and lowering pass on top of the retained VM.

No plugin DLLs ship with the server. The bundled CoD4x plugin sources were removed in 2026-12; plugin support is not
a maintained surface, and a future engine will define its own extension model.

## Requirements

### Build

- Windows with [msys2](https://www.msys2.org/) at `C:\msys64` and the mingw32 toolchain (gcc, NASM, make), or
- a 32-bit Linux toolchain (gcc-multilib, NASM, make).

### Run

Game files are **not** distributed here. To run the server you supply:

| What | Used for |
|---|---|
| Call of Duty: Online **3.19.26.22** client install | maps, startup zones and streamed models, read from its IIPS set in place; `usermaps\`; the `r1-mod_*319*` table dumps; the archive keys, read from its own `codoMP_client_shipRetail.exe`. The server refuses to start without it |
| **`r1xo_c1_compat.zip`** (a separate release asset, not in the repository or the server zip) | the 1.1.1.13-derived data the server still mounts as fallbacks: base zones, `iw_model_*.iwd` archives, GSC baseline, the `319raw` rawfile fallback and the `home-template`, plus a `PROVENANCE.txt` with each zone's magic/version and per-file SHA-256. `tools\import-data.ps1 -CompatPack` expands it. Only needed when building data from source — a staged drop-in already contains the same `data\` |
| **1.1.1.13** client + `codol_rawfiles`, only to build that pack | `tools\codol_build_compat_pack.ps1 -Client1113 <1.1.1.13 client> -Scripts <codol_rawfiles>`; any 1.1.1.13 install works (zones are accepted by fastfile version 334, not by file hash) |
| **QA 3.3.3.3** client (`-QaZones`, optional) | only the legacy `-QaModels` / `-QaAnimTrees` fallbacks; a normal 3.19 run reads its zones from IIPS |
| an **r1xo client** checkout (`-R1xo`, optional; old `-R1Mod` alias) | the r1dbg overlay, 3.19 Atlas rawfiles and models, backend key; without it the server still starts (models decode from `lf_*.ifs`) |
| an old server `state` folder (`-StateDir`, optional) | migrates player profiles/progress and the legacy script IWD/bot names; the compat pack already supplies the home template |

`tools\import-data.ps1` copies everything into `data\`, which is git-ignored and never committed.

## Quick start

```powershell
# 1. build the release server (bin\codoMP_319.exe)
powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL.ps1 -Jobs 8

# 2. stage game data and scripts into data\ (run again after changing sources)
#    r1xo_c1_compat.zip is published with the release; no 1.1.1.13 install is needed
powershell -ExecutionPolicy Bypass -File tools\import-data.ps1 `
    -GameDir <3.19 client> -CompatPack r1xo_c1_compat.zip
# -R1xo <r1xo client checkout> (alias -R1Mod) and -StateDir <old server state> are optional: they add the r1dbg overlay,
# 3.19 Atlas rawfiles/models, a shared login key, and migrate player state
# -QaZones <QA client_shipRetail\chinese> is optional: legacy QA zone fallbacks only
# maintaining the pack (one command, no data\ needed):
#   tools\codol_build_compat_pack.ps1 -Client1113 <1.1.1.13 client> -Scripts <codol_rawfiles> -Out r1xo_c1_compat.zip

# 3. start it
.\start-server.ps1                     # multiplayer, UDP 28962, war on mp_nuked, listed on the default master
.\start-server.ps1 -Mode zm            # zombies, UDP 28966
.\start-server.ps1 -Mode private       # private match with cheats, UDP 28970
.\start-server.ps1 -DryRun             # print the command line, start nothing
```

On Linux the launcher runs the Windows `bin/codoMP_319.exe` through Wine (WoW64); a native Linux
build is not required. A recent Wine with 32-bit PE support is enough (`wine --version`):

```sh
./start-server.sh -GameDir /games/CODOL_3.19.26.22
./start-server.sh -Mode zm -BindIp 0.0.0.0 -Rcon 'change-me'
```

The launcher sets `CODOL_HEADLESS=1`, passes every argument and `codomp319.cfg` path as a `Z:`-mapped
Windows path, and defaults `WINEDEBUG=-all` / `WINEDLLOVERRIDES=mscoree,mshtml=`. A native
`bin/codoMP_319` still takes precedence when one exists.

The switches are documented in the script's header: `-Map`, `-Gametype`, `-Port`,
`-BindIp`, `-Master` / `-NoMaster`, `-JoinPassword`, `-Mod`, `-FastDl`, `-Motd`, `-Cheats`, `-Hidden`, `-Exe`.
A 3.19 client connects with `+connect <host>:<port>` or through the r1xo launcher.

Headless/service mode: set `CODOL_HEADLESS=1` before starting the server to skip the Win32 console
window and its message pump. Server output goes to stdout, console commands are read from stdin, and
startup/fatal errors go to stderr plus `qconsole.log` instead of opening a MessageBox. Intended for
Wine, systemd and IW4MAdmin-style wrappers; without the variable the normal Windows console window is
unchanged.

## Build

| Command | Result |
|---|---|
| `tools\BUILD-CODOL.ps1 -Jobs 8` | release `bin\codoMP_319.exe` |
| `tools\BUILD-CODOL.ps1 -ObjectsOnly` | compile only, never link |
| `tools\BUILD-CODOL-DEBUG.ps1` | debug `bin\codoMP_319_debug.exe` + `.map` (red icon) |
| `make test-codol` (32-bit Linux/WSL) | native unit tests; the msys2 target intentionally errors |
| `python tests\...` | QA decoder/oracle tests; some need `R1MOD_DATA` |

Linux: `make GAME=codol319` with a 32-bit toolchain (`tools/build_codol_linux.sh` wraps the setup). The build script
sets the msys2 PATH and a writable temp folder; a failed link removes the output binary, so keep a known-good copy.

## Layout

```
config/                 server config templates (mp / zm)
scripts/overlay319/     1.1.1.13 script baseline + our edits (see Copyright.md)
scripts/r1/             the project's own GSC
src/                    retained CoD4x / IW4OL engine (C and src/asmsource/ assembly)
src/codol/<area>/       CoD Online code: net, snapshot, player, weapon, vehicle, script, assets, collision, stats
tests/                  native tests, QA decoder oracles, small fixtures
tools/                  build, import, probe and analysis scripts
docs/                   port status and source layout
```

## Documentation

| Document | Contents |
|---|---|
| [docs/CODOL_PORT.md](docs/CODOL_PORT.md) | the 3.19 port: measurements, wire formats, parity status |
| [docs/CODOL_SOURCE_LAYOUT.md](docs/CODOL_SOURCE_LAYOUT.md) | where each CoD Online subsystem lives |
| [CHANGELOG.md](CHANGELOG.md) | user-visible changes by release |
| [CONTRIBUTING.md](CONTRIBUTING.md) | commit, changelog and documentation rules |
| [Copyright.md](Copyright.md#game-derived-scripts) | third-party code and the script-baseline provenance |

## Relationship to r1xo

`r1xo-server` and [r1xo](https://github.com/team-antimony/r1xo) are released separately. The client's launcher can
start this server for a private match, `cx_rcon` / `cx_mod` talk to it over rcon, and the client's table dumps
(`r1-mod_*319*`) are read from the 3.19 install. In-game features that need a matching pair — playercards (`r1card`),
secure-profile push — are noted as such in the client documentation.

## Credits

- [CoD4x](https://github.com/callofduty4x/CoD4x_Server) — the engine and server base (Ninja, TheKelm, IceOps)
- IW4OL — the CoD4x fork this server descends from
- **Nucleur** — the `sh1x` CoD Online compatible server (2.6.9.7) the compat pack and `home-template` derive from
- [Quake III Arena](https://github.com/id-Software/Quake-III-Arena) — engine base and botlib
- [iw4x](https://github.com/iw4x/iw4x-client), [iw3x-port](https://github.com/iw4x/iw3x-port),
  [OpenAssetTools](https://git.alterware.dev/zone/OpenAssetTools), [gsc-tool](https://github.com/xensik/gsc-tool) —
  research and tooling
- [plutoniummod/iw5-scripts](https://github.com/plutoniummod/iw5-scripts),
  [t5-scripts](https://github.com/plutoniummod/t5-scripts) and
  [Black-Ops-1-GSC-Raw-Dump](https://github.com/AtomicLizard99/Black-Ops-1-GSC-Raw-Dump) — GSC references
- alpha0022 — CoD Online 1.1.1.13 server research

## License

GNU AGPL v3 or later; see [License.md](License.md), [copying.md](copying.md) and [Copyright.md](Copyright.md).
As the AGPL requires for network servers, anyone running a modified server for others must offer them its source.

Call of Duty: Online belongs to Activision and Tencent. This repository contains none of its executables, zones or
keys, and the game-derived scripts under `scripts/overlay319` are documented in
[Copyright.md](Copyright.md#game-derived-scripts).
