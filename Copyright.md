unzip is copyrighted by Gilles Vollant, Jean-loup Gailly and Mark Adler
LibTomCrypt is copyrighted Tom St Denis.
LibTomMath is copyrighted Tom St Denis.
maxmind_geoip.c is copyrighted by "MaxMind LLC".

- LibTomMath and LibTomCrypt libraries are public domain, available at http://libtom.org/
- unzip.c is part of zlib and contains own license agreements you can find below:
- IO on .zip files using portions of zlib

lines file(s),
4301 src/qcommon/unzip.c,
Copyright (C) 1998 Gilles Vollant,
zlib is Copyright (C) 1995-1998 Jean-loup Gailly and Mark Adler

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

## Game-derived scripts

`scripts/overlay319` is a mixed tree: parts of it derive from the 1.1.1.13 / IW4 / IW5 multiplayer script baseline with
this project's 3.19 adaptations applied (game content over which no license is asserted here), while newly authored or
independently rewritten clean-room modules carry explicit `SPDX-License-Identifier: AGPL-3.0-or-later` headers (including
`_events.gsc`, `_battlechatter_mp.gsc`, `_music_and_dialog.gsc`, `_missions.gsc`, `_hostmigration.gsc`, `cha.gsc`,
`_cha_protection.gsc`, `_molotov.gsc`, `_armor_locker.gsc`, `_sparrow.gsc`, `_umbrella.gsc`, `_portable_radar.gsc`,
`_decoy.gsc`, `_tactical_traps.gsc`, `_field_gear.gsc`, `_winners_circle.gsc`, and `equipmentFamily` in `_weapons.gsc`).

A public copy of the 1.1.1.13 scripts exists at https://github.com/nucleur16/cod-offline-1.1.1.13 (`scripts/gsc`,
commit `cea5b76`). It declares no license, and it is a different revision from the baseline this tree was built
against: on the same paths the two agree on 11 files and differ on 27, and the public tree has no `zm/` or `coop/`
scripts. It is a reference, not a drop-in replacement.

## Compatibility data

The compat pack and the `home-template` script archive (`r1xo_svr_scripts.iwd`, formerly `sh1x_svr_scripts.iwd`)
derive from Nucleur's `sh1x` CoD Online compatible server (2.6.9.7) and the user's own game installs. They are
game-derived data, not part of this repository (`data\` is git-ignored), and no license is asserted over them.

`scripts/r1`, `src/` and the rest of the tree remain under the GNU AGPL v3 as described in [License.md](License.md).
