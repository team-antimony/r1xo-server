# r1-server's own game scripts

`scripts/r1xo` holds the GSC r1-server brings itself. The game's own scripts are not in this repository: they come
from your 1.1.1.13 dedicated server's `codol_rawfiles` (see the main README).

| File | What it does |
|---|---|
| `r1/maps/mp/gametypes/_r1xo_main.gsc` | started by the server on every map load and restart; starts the two below |
| `r1/maps/mp/gametypes/_r1xo_trophy.gsc` | the trophy system: deployed model, bombsquad overlay, interception (`r1_trophy`, `r1_trophyRange`, `r1_trophyCharges`) |
| `r1/maps/mp/gametypes/_r1xo_admin.gsc` | script side of the `endgame` host command |
| `r1/scripts/_integration_r1xo.gsc` | IW4M-Admin's Game Interface for r1-server (see `tools/iw4madmin/README.md`) |

## How they are loaded

- `codol_scriptR1Path` names this folder (default `scripts/r1xo` under the working directory; pass the full path with
  `+set codol_scriptR1Path <repo>\scripts\r1` when the server runs from somewhere else). It is read **last**: a file
  of the same name in `codol_scriptNativeOverlay`, `codol_scriptOverlay` or `codol_scriptPath` wins, so copy a file
  into your own script root to change it, and a mod set as the native overlay does not hide these.
- After the gametype's own start-up the server runs `maps/mp/gametypes/_r1xo_main::init()` if the script exists
  (`R1_StartupGameType`, `src/scr_vm_main.c`), so no game script has to call it. It then starts IW4M-Admin's Game
  Interface (`scripts/_integration_base`, `_integration_shared`, `_integration_r1xo`, in that order) when all three
  are found.

## Script mods

`codol_scriptMods` is a `|`-separated list of mod folders (`<client>\mods\azza|<client>\mods\r1dbg`), searched **before**
every other root, first one first. The native overlay (`overlay319`), the user overlay, the base scripts and `scripts/r1xo`
stay beneath, so a mod replaces only the files it holds (`codol_script_source.c`). r1-mod's `cx_mod` drives it; nothing
in the server needs it set at start-up.

| Cvar / command | |
|---|---|
| `codol_scriptMods` | the mod folders |
| `codol_scriptModInit` | space-separated scripts started after r1-server's own start scripts, in that order: `path` or `path::function` (default `init`). Loaded with the level, so a missing script is reported in the log |
| `codol_scriptModsLoaded` | read only: the mod folders the server found at the last level load (by name) |
| `codol_scriptDialect` | read only: script features this binary accepts (`ternary preprocessor insert replacefunc mods`), for mods that declare `uses=` |
| `codol_scriptmodcheck <folder>` | rcon: `<folder> ok` or `<folder> missing`, whether this server can see it |

A script that does not compile stops the level load (`Com_Error(ERR_DROP)`): the server is left without a level and no
longer answers rcon, and loading a map again in that process crashes it (seen 2026-11-21 on `codoMP_319_mods`; a rollback
that cleared the mod cvars and queued the map was tried and removed for that reason). The mod was set at run time, so
restarting the server starts without it. Check a mod's scripts on a spare server first.

## Edits to the game's scripts that are not shipped

These were made in place in the development install's `codol_rawfiles` and are the user's to repeat; none is
needed for the server to run.

- **Killcam countdown only on the final killcam** (`maps/mp/gametypes/_killcam.gsc`, in `killcam()`): the block that
  shows `self.kc_timer` runs only when `level.showingFinalKillcam || getDvar( "scr_killcam_countdown" ) == "1"`, and
  otherwise sets `self.kc_timer.alpha = 0`.
- **No precache of IW4's attachment weapon names** (`maps/mp/gametypes/_weapons.gsc`, `init()`): names built from
  `weapon + "_" + attachment + "_mp"` are remembered in `level.r1VirtualWeapons` and skipped in the `precacheItem`
  loop. No CoDOL zone defines them; precaching them failed about 1,080 lookups per map.
- **`stow_on_back()` guards** (same file): return before the `HidePart` loop when the player has no model, or when
  `self.tag_stowed_back` starts with `wea_` (QA's composed gun models have none of the IW4 attachment tags).
- **Spawn fallback** (`maps/mp/gametypes/_spawnlogic.gsc`): a map without the spawn class a mode asks for, or whose
  points for it sit in a holding box outside the map, uses its other spawn points or points made from path nodes
  (`r1_spawnFallback`). Without it such a map restarts in a loop in that mode (mp_bridge in team modes). Not yet a
  script of its own.
