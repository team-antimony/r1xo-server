# Notice — r1xo Dedicated Server

## Pre-release software disclaimer

`r1xo-server` is unfinished pre-release software under active development. It is provided "as is", without warranty of
any kind. Gameplay parity, wire protocol compatibility (`r1_compat`), GSC script interfaces, and server configuration
options may be incomplete, unstable, or change without notice between releases. Use at your own risk.

## Non-affiliation and scope

`r1xo` is an independent community preservation and interoperability project for *Call of Duty: Online* (`3.19.26.22`,
build `1649370`). It is not affiliated with, authorized, sponsored, or endorsed by Activision Publishing, Inc., Tencent
Holdings Ltd., Raven Software, or any of their affiliates. All *Call of Duty* trademarks and game copyrights belong to
their respective owners.

This software distributes no retail game executables, fastfiles (`.ff`), IIPS archives (`.ifs`), cryptographic keys, or
extracted retail game assets, and it includes no tools to circumvent copy protection. Running `r1xo-server` requires
your own local installation of *Call of Duty: Online* `3.19.26.22`, from which startup zones, map zones, and streamed
models are mounted directly in memory.

## What this package contains

- **Dedicated server binary (`server/bin/codoMP_319.exe`) and launch wrappers (`host.cmd`, `stop.cmd`, `host.sh`,
  `stop.sh`, `server/start-server.ps1`, `server/start-server.sh`):** 32-bit native dedicated server and configuration
  templates (`server/config/`, `server/data/base/main/server.cfg`, `server/data/base/main/botnames.txt`).
- **Server script overlays (`server/scripts/r1xo/`, `server/scripts/overlay319/`):** AGPL-3.0-or-later server and
  clean-room gameplay modules, adapted `3.19` multiplayer script overlays, and independently reimplemented
  `zm/`/`zarena/` clean-room trees (see provenance below).
- **Baseline server script archive (`server/data/base/main/r1xo_svr_scripts.iwd`, release packages only):** community
  baseline GSC archive kept out of the git repository and packaged during release staging (see provenance below).

## License and AGPLv3 network notice

`r1xo-server` (`src/`, `scripts/r1xo/`, `tools/`, `config/`, and clean-room modules under `scripts/overlay319/`) is
licensed under the GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`). See `LICENSE` for the full
text, and https://github.com/team-antimony/r1xo-server for the source code.

Under Section 13 of the GNU AGPLv3, anyone operating a modified version of `r1xo-server` accessible to remote users over
a network must prominently offer all users interacting with it an opportunity to receive the Corresponding Source of
that modified version.

## Third-party components

| Component | Location in source | License & Copyright |
|---|---|---|
| **CoD4x Server** & **IW4OL** | `src/` | `AGPL-3.0-or-later` — Copyright (C) Ninja, TheKelm, IceOps, and CoD4x / IW4OL contributors (https://github.com/callofduty4x/CoD4x_Server) |
| **Quake III Arena / id Tech 3** | `src/` (engine & botlib foundations) | `GPL-2.0-or-later` — Copyright (C) 1999–2005 id Software, Inc. (https://github.com/id-Software/Quake-III-Arena) |
| **mbed TLS** 2.16.6 | `src/mbedtls/` | `Apache-2.0` — Copyright (C) 2006–2015 ARM Limited |
| **LibTomCrypt** & **LibTomMath** | `src/tomcrypt/`, `src/tommath/` | Public Domain — Tom St Denis (https://www.libtom.net) |
| **zlib** 1.2.11 & **minizip (`unzip.c`)** | `src/zlib/`, `src/zlib/unzip.c` | Zlib License — Copyright (C) 1995–2017 Jean-loup Gailly and Mark Adler (`zlib`); Copyright (C) 1998–2005 Gilles Vollant (`unzip.c`) |
| **MaxMind GeoIP** | `src/maxmind_geoip.c` | `AGPL-3.0-or-later` — Copyright (C) 2006 MaxMind LLC; Copyright (C) 2010–2013 Ninja and TheKelm |

### Zlib / minizip notice (`src/zlib/`, `src/zlib/unzip.c`)

```text
zlib is Copyright (C) 1995-2017 Jean-loup Gailly and Mark Adler
unzip.c is Copyright (C) 1998-2005 Gilles Vollant

This software is provided 'as-is', without any express or implied
warranty. In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would be
   appreciated but is not required.
2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.
```

## Game script and baseline archive provenance

- **`scripts/overlay319/`:** mixed script overlay directory. Files carrying explicit
  `SPDX-License-Identifier: AGPL-3.0-or-later` headers include `_events.gsc`, `_battlechatter_mp.gsc`,
  `_music_and_dialog.gsc`, `_missions.gsc`, `_hostmigration.gsc`, `cha.gsc`, `_cha_protection.gsc`, `_molotov.gsc`,
  `_armor_locker.gsc`, `_sparrow.gsc`, and `_umbrella.gsc`. The `maps/createart/` wrappers are independently
  generated (see below); remaining unheadered files adapt the 1.1.1.13 / classic multiplayer script baseline for `3.19.26.22`; `r1xo`
  asserts no copyright over unheadered baseline script logic. Independently re-engineered overlays
  `_portable_radar.gsc`, `_decoy.gsc`, `_tactical_traps.gsc`, `_field_gear.gsc`, and `_winners_circle.gsc`, plus
  added `equipmentFamily` logic in `_weapons.gsc`, currently have no per-file SPDX header; add the header when next
  touched.
- **`scripts/overlay319/zm/` and `scripts/overlay319/zarena/`:** independently authored clean-room reimplementations
  (`69` files under `zm/`, `57` under `zarena/`), each carrying `SPDX-License-Identifier: AGPL-3.0-or-later`.
  Written from retail `3.19` evidence (`.mapents`, CSV tables, retail client decompilation) and behavioral
  observation without copying Ember Forge `native-scripts` script bodies, comments, or structure. The clean-room
  trees were built from the retained `refactor/clean-room-zm` (`b9d77fa`) and `refactor/clean-room-zarena` (`e9cd174`)
  branches and extended in `refactor/clean-room-finish` to preserve the restored legacy behavior contracts (maps and
  wrappers, loadout, rounds/boss/extraction, intel, battery energy, special actors, Zarena colosseum/feedback/stats,
  and profile state). In `refactor/zm-verbatim-cleanroom`, the final 20 ZM files that were still byte-identical to
  the Ember Forge reference were rewritten independently: the dog/juggernaut animscript wrappers and the
  locomotion, point-of-interest, and smoke modules, preserving their original gameplay entrypoints and behavior.
  No Ember Forge script material remains in the active `zm/` or `zarena/` trees.
- **`scripts/overlay319/maps/createart/` (48 `*_art.gsc` files) and the `mp_*.gsc` map entries:** the 48 createart
  scripts added in `f4d08a1` were originally copied verbatim from Ember Forge's `native-scripts` archive
  (`maps/createart/`; verified 48/48 identical after line-ending normalization). They were independently rewritten in
  `refactor/clean-room-art` as r1xo `AGPL-3.0-or-later` wrappers around observed 3.19 PvP fog/vision values, sharing
  the independent `maps/createart/_r1xo_fog.gsc` prelude; no Ember comments or block layout remain. The 49
  `scripts/overlay319/maps/mp/mp_*.gsc` entries edited in `f4d08a1` are r1xo-generated map wrappers, not Ember copies;
  their `maps\createart\...::main()` calls load these independent wrappers.
- **C source attribution cleanup:** the three previously flagged sources were reworked without Ember Forge code:
  `src/codol/r319/codol_319_weapon_state_map.c` documents the mapping from the retail 3.19 state writers and the
  in-repo engine state inverse; `src/codol/script/codol_script_profile_loadout.c` derives its equipment-family
  table from the mounted `mp/coMarketplaceItems.csv` `equ` rows and 3.19 base-family naming rules (with one
  documented naming-rule compatibility alias); and `src/codol/script/codol_script_hud_misc.c` removes the unused
  Ember-era compatibility stubs, retaining only the shared `codol_isModelMounted` probe and the ZM/Zarena scoreboard
  publication methods used by the clean-room scripts. Other historical comments citing Ember behavior are
  cross-references/evidence notes only, not copied implementations.
- **License remediation completed (2026-12-20):** the clean-room replacement of the remaining Ember-derived
  `zm/` and `zarena/` trees and the three C attribution sites is complete. The `maps/createart/` cleanup was
  completed earlier (`refactor/clean-room-art`); the clean-room branches `refactor/clean-room-zm` (`b9d77fa`) and
  `refactor/clean-room-zarena` (`e9cd174`) are retained for history and as the base of the completed tree. Do not
  strip or alter existing copyright, license, SPDX, or attribution notices.
- **AGPLv3 §7 Tier-1A mode expansion (2026-12-26):** under GNU AGPLv3 §7 (which voids any further
  non-commercial restriction appended to `AGPL-3.0-or-later`-licensed source files) and `PROJECT-LICENSE.txt` §4,
  `r1xo-server` adopts `138` files carrying explicit in-file `SPDX-License-Identifier: AGPL-3.0-or-later` headers
  across `zhunt/` (`56` files), `zarena/coliseum/` + `zarena/` Kaiju/helpers (`34` files), `survival/` (`27` files),
  `zm/` (`17` files), `common_scripts/` (`2` files: `_codol_equipment.gsc`, `_pve_companion.gsc`), and `maps/mp/`
  (`3` files: `mp_overwatch_sh.gsc`, `_weapon_deathfx.gsc`, `_room_entry.gsc`). Every adopted Tier-1A file retains
  its `SPDX-License-Identifier: AGPL-3.0-or-later` header and carries a dated AGPLv3 §5(a) modification comment
  wherever adapted for `r1xo-server`. All missing non-AGPL modules (`zhunt/_betty_projectile.gsc`, `zarena`
  bridge helpers and `coliseum/maps/mp/za_coliseum.gsc`, and `19` `survival/aitype/` spawner bindings) were
  independently authored clean-room under `AGPL-3.0-or-later` (plus Tier-1B `2697` `_zombiemode_utility.gsc`),
  verified with `0` Tier-2 violations by `tools/verify_script_provenance.py`.
- **Survival & PvE hardening (2026-12-28):** modified Tier-1A `scripts/overlay319/survival/maps/mp/gametypes/_survival_economy.gsc`
  (replace invalid numeric HUD font `"1"` with named `"bigfixed"`, use `setHintString`, guard optional wallet FX, and
  publish live wallet cash via `codol_publishSurvivalWallet`) and `_survival_backpack.gsc` (decouple from MP `_class`
  using `common_scripts\_codol_equipment`). Independently authored clean-room `AGPL-3.0-or-later` modules:
  `scripts/overlay319/survival/maps/mp/gametypes/_survival_laststand.gsc`,
  `scripts/overlay319/survival/maps/mp/gametypes/_survival_match.gsc`, and PvE-isolated `_r1xo_main.gsc` overrides under
  `scripts/overlay319/{coop,zm,zarena,zhunt}/maps/mp/gametypes/`.
- **`server/data/base/main/r1xo_svr_scripts.iwd` (release packages only):** baseline server GSC archive derived from
  Nucleur's `sh1x` CoD Online compatible server (`2.6.9.7`) and 1.1.1.13 community server scripts. It is kept out of the
  git repository, verified by SHA-256 during release packaging, and no copyright is asserted over it by `r1xo`.
