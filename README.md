# r1-server

A native dedicated server for the **3.3.3.3 QA client** (used with r1-mod). A fork of CoD4x, it runs the 1.1.1.13
(C1) game logic and translates its network state to what the QA client expects. Changes are compiled into the
server source: no client hooks, injection, or Python game-server proxy.

**Status: work in progress, release 2026.11.03.** QA clients connect, spawn and play matches with bots on the maps
the QA build ships; gameplay is still being checked against the live game. See
[docs/CODOL_PORT.md](docs/CODOL_PORT.md) for the underlying C1 port.

> [!IMPORTANT]
> The server serves **only** the **3.3.3.3 QA client** (with r1-mod). No other client build is
> supported. The game files it needs, the QA 3.3.3.3 build and a 1.1.1.13 install, are not distributed
> here, and this guide does not cover where to get them.
>
> The QA build must be **unpacked**: the server reads its zones as loose `.ff` files from
> `client_shipRetail\chinese\`, not from Tencent's packed archives. The 1.1.1.13 client files and dedicated-server
> scripts are read from their install folders.

## This tree: the 3.19 server only

Split from `codol-qa-server` (tag `split-baseline`) on 2026-11-29. It builds `codoMP_319`
(`tools\BUILD-CODOL.ps1 -MakeArgs 'GAME=codol319'`) and starts it with `start-server.ps1`. The QA 3.3.3.3 server is a
separate tree, `r1-server-qa`; nothing is shared between them. It still reads QA and 1.1.1.13 data: the list is in
`codol-qa-server\docs\DEPENDENCIES_319.md`, and the `codol_qa_*` files are the conversion layers still to be replaced.

**Game-derived scripts:** `scripts/overlay319` holds the 1.1.1.13 server GSC the server needs for compatibility,
with this project's changes applied. The baseline is imported from your own installation with
`tools/import-data.ps1 -Scripts1113`; the committed overlay is that text plus our edits. See
[Copyright.md](Copyright.md#game-derived-scripts) for the public counterpart and the licensing note.

## How it fits with r1-mod

This repository is the server half of a pair:

| Repository | What it is |
|---|---|
| **r1-mod** | the QA 3.3.3.3 client mod and launcher (`r1-mod.dll`, `r1-mod.exe`), the data tables read from the QA client (`data\`), and the dev scripts that start this server (`tools\dev\run_native.ps1`) |
| **r1-server** (this one) | the dedicated server (`bin\codol_dedrun.exe`) |

The two are released separately but meet in a few places: r1-mod's `run_native.ps1` builds and launches this
server and passes it r1-mod's `data\` tables (weapon parts, camos, operators, ...) as `codol_qa*Path` cvars;
`cx_rcon` and `cx_mod` in the client talk to it over rcon; the movement dvars (`codol_movement_dvars.c`) mirror
r1-mod's `src/client/component/movement.c`.

## Requirements

- Windows with [msys2](https://www.msys2.org/) at `C:\msys64` and its mingw32 toolchain (gcc, NASM, make), or a
  32-bit Linux toolchain (see below).
- To run it, game files this repository does not contain:
  - a CoD Online **1.1.1.13** install (client files for `fs_basepath` and zones, `c1_keys.bin`) and its dedicated
    server's runtime scripts (`CODOL_Server\dedicated\bin\home\codol_rawfiles`);
  - the **QA 3.3.3.3** client's `client_shipRetail\chinese` zones (`codol_qaZonePath`) for maps 1.1.1.13 lacks;
  - r1-mod's `data\` folder (made from the QA client, see r1-mod's `data\README.md`).

## Build

```
powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL.ps1 -Jobs 8          bin\codol_dedrun.exe
powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL.ps1 -ObjectsOnly     compile only, never links
make test-codol                                                                 native unit tests (msys2 shell)
```

The Python QA tests check the server's output with the independent decoders in `tests/qa_oracle/`. Some of them
also read client tables from an r1-mod checkout's `data\` (`R1MOD_DATA`, default `..\r1-mod\data`) and skip or
fail without them.

`BUILD-CODOL.ps1` sets up the msys2 PATH and a writable temp folder. The build also makes the bundled mbedtls and
libtomcrypt into `lib\`. A failed link deletes `bin\codol_dedrun.exe`, so keep a copy of a working server
(r1-mod's `run_native.ps1 -Build` keeps one in `bin\rollback\` and restores it when the link fails).

`make GAME=iw4ol` builds the upstream wire profile. `bin\codol_dedrun.exe --codol-info` inspects a CoDOL
executable without loading game assets or opening sockets.

### Linux

Prerequisites: NASM, gcc and make (32-bit toolchain).

```
sudo yum install -y glibc-devel glibc-devel.i686 libgcc.i686 libstdc++-devel.i686 nasm           # RHEL/Rocky
sudo dpkg --add-architecture i386 && sudo apt-get update
sudo apt-get install nasm:i386 make gcc-multilib g++-multilib git                                  # Debian/Ubuntu
sudo pacman -S nasm gcc lib32-gcc-libs make                                                        # Arch
```

Then run `make`; the binary is placed in `bin/`.

## Run

The usual way is from an r1-mod checkout next to this one:

```
tools\dev\run_native.ps1 -Map mp_nuked -GameType conf -Bots 6 [-Build]
```

It starts `bin\codol_dedrun.exe` on `127.0.0.1:28960` with the game paths, r1-mod's data tables and an rcon
password, and logs to r1-mod's `build\native.log`. It finds this checkout next to r1-mod (`-Native` overrides it),
and your QA game folder, 1.1.1.13 install and backend in r1-mod's `r1-mod.ini` (`game_dir`, `c1_install`,
`backend_dir`); see its header.

- QA maps: a map zone the 1.1.1.13 install lacks (e.g. `mp_terminal_cls`) is mounted from `codol_qaZonePath`.
  QA clipMap, world, glass and model layouts are read natively; a map without a waypoint CSV routes bots over its
  own path nodes. Each map still needs a level script in the runtime scripts (`maps/mp/<map>.gsc`).
- GSC mods: the server reads `codol_scriptNativeOverlay` / `codol_scriptOverlay` / `codol_scriptPath` on every
  script load, so r1-mod's `cx_mod <name>` (rcon `set codol_scriptNativeOverlay ...` + `map_restart`) loads a mod.
- `tools\build_codol_collision_probe.ps1` builds an offline probe that mounts zones and reports every collision,
  model and dynamic-entity stage for a map.

## codoMP_319 (CoD Online 3.19 clients)

`make GAME=codol319` (`tools\BUILD-CODOL.ps1 -MakeArgs 'GAME=codol319'`) builds `bin\codoMP_319.exe`. The sections
above and below describe the QA build.

It runs from this directory and a 3.19 client folder. Everything else it reads is first copied into `data\`:

```
powershell -ExecutionPolicy Bypass -File tools\import-data.ps1 -GameDir <3.19 client> -Client1113 <1.1.1.13 client> `
    -Scripts1113 <1.1.1.13 codol_rawfiles> -QaZones <QA client_shipRetail\chinese> -R1Mod <r1-mod folder> `
    -StateDir <old server state folder>
.\start-server.ps1                  # multiplayer, UDP 28962
.\start-server.ps1 -Mode zm         # zombies, UDP 28966
.\start-server.ps1 -Mode private    # private match with cheats, UDP 28970
.\start-server.ps1 -DryRun          # show the command line only
```

The source folders are only needed while importing, and `-GameDir` stays in use afterwards. Run the import again
after changing r1-mod's tables, the `r1dbg` scripts or the decoded zones.

- **`data\` is git-ignored and must never be committed or published.** It holds game files, key files and private
  extracts. The import still needs the 1.1.1.13 and QA 3.3.3.3 installs, the 1.1.1.13 server scripts and files made
  by r1-mod; the server does not yet run on 3.19 data alone.
- Read from the 3.19 client folder while running: its zones, `usermaps\`, and r1-mod's dumps there
  (`r1-mod_cstypes319.bin`, the other `r1-mod_*319*` files, `r1-mod_tables319\`). r1-mod in the client writes them.
- Settings: command line in `start-server.ps1`, the rest in `config\codomp319.mp.cfg.in` / `.zm.cfg.in`. The copy in
  a server home is rewritten on every start. Homes and logs are under `data\home\`.
- `data\state\securitykey.bin` must match the login backend's `state\securitykey.bin`. If the backend makes a new
  key, import again.
- r1-mod's `private_server=` can name `bin\START-PRIVATE.cmd` or `start-server.ps1`.

## Layout

```
config/               codoMP_319 config templates
src/                  retained CoD4x / IW4OL engine (C and src/asmsource/ assembly)
src/codol/<area>/     CoD Online code: net, snapshot, player, weapon, vehicle, script, assets, collision, stats
                      (docs/CODOL_SOURCE_LAYOUT.md)
src/mbedtls, tomcrypt, zlib   bundled libraries
plugins/              upstream CoD4x plugins
tests/                native and Python tests, small fixtures, the QA decoder oracles (tests/qa_oracle/)
tools/                build scripts, probes, fastfile and snapshot decoders
docs/                 the C1 port's status and the source layout
```

Comments name the references a measurement came from: the game executables (C1.exe, the QA client, iw4x.exe, the
T5 server), alpha0022 (the Python reference server inside the 1.1.1.13 build), and OpenBLOPS and the IW4/IW5/T5
GSC dumps for behaviour ported from those games.

## Credits

- [CoD4x](https://github.com/callofduty4x/CoD4x_Server) - codebase (Ninja, TheKelm and the CoD4x / IceOps team)
- IW4OL - the CoD4x fork this server is forked from
- [Quake III Arena](https://github.com/id-Software/Quake-III-Arena) by id Software - engine base and botlib
- [iw4x](https://github.com/iw4x/iw4x-client) - IW4 research, and the movement dvars
- [iw3x-port](https://github.com/iw4x/iw3x-port) - XModel conversion research
- [OpenAssetTools](https://git.alterware.dev/zone/OpenAssetTools) - IW4 asset layouts
- [gsc-tool](https://github.com/xensik/gsc-tool) by xensik - GSC decompilation
- [plutoniummod/iw5-scripts](https://github.com/plutoniummod/iw5-scripts) and
  [t5-scripts](https://github.com/plutoniummod/t5-scripts) - IW5 and T5 GSC reference
- [Black-Ops-1-GSC-Raw-Dump](https://github.com/AtomicLizard99/Black-Ops-1-GSC-Raw-Dump) by AtomicLizard99 -
  Black Ops GSC reference
- alpha0022 - CoD Online 1.1.1.13 server research

## License

This server is a fork of CoD4x and is licensed under the GNU AGPL v3; see [License.md](License.md),
[copying.md](copying.md) and [Copyright.md](Copyright.md) for the bundled libraries. As the AGPL requires for
network servers, anyone running a modified server for others must offer them its source. Call of Duty
Online belongs to Activision and Tencent; this repository contains none of its files.
