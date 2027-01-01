# r1xo-server Built-in Scripts & Script Mods

`scripts/r1xo` contains the GSC scripts shipped directly with `r1xo-server`. Base game scripts are kept out of git and ship in `server/data/base/main/r1xo_svr_scripts.iwd` (see [README.md](../README.md) and [NOTICE.md](../NOTICE.md)).

- **GSC language extensions:** See [scripts/r1xo/README-gsc.md](r1xo/README-gsc.md) for `#define`, `#if`, `?:`, `replaceFunc`, and `r1xo\util`.

## Shipped files

| File | Purpose |
|---|---|
| `r1xo/maps/mp/gametypes/_r1xo_main.gsc` | Auto-started by the server on every map load and restart; boots the modules below. |
| `r1xo/maps/mp/gametypes/_r1xo_trophy.gsc` | Trophy system: deployed model, Bomb Squad overlay, and projectile interception (`r1_trophy`, `r1_trophyRange`, `r1_trophyCharges`). |
| `r1xo/maps/mp/gametypes/_r1xo_admin.gsc` | Script side of the `endgame` host command. |
| `r1xo/scripts/_integration_r1xo.gsc` | IW4M-Admin Game Interface bridge (see `tools/iw4madmin/README.md`). |

## Script load order

When the server resolves a script path, it searches roots in order and uses the **first** match:

1. `codol_scriptMods` (`|`-separated mod folders, left to right)
2. `codol_scriptNativeOverlay` (`scripts/overlay319`)
3. `codol_scriptOverlay` (user overlay)
4. `codol_scriptPath` (base scripts)
5. `codol_scriptR1Path` (defaults to `scripts/r1xo`; pass `+set codol_scriptR1Path <path>` if running from another working directory)

Because `scripts/r1xo` is searched **last**, copying any file into an earlier root overrides it cleanly, and a mod set as the native overlay never hides the rest of `scripts/r1xo`.

### Automatic startup hooks

After the gametype's own startup finishes, the server automatically calls (`R1_StartupGameType` in `src/scr_vm_main.c`):

1. `maps/mp/gametypes/_r1xo_main::init()` (if present)
2. IW4M-Admin Game Interface (`scripts/_integration_base`, `_integration_shared`, `_integration_r1xo`) when all three exist
3. Any entry points listed in `codol_scriptModInit`

## Script mods (`codol_scriptMods`)

`codol_scriptMods` takes a `|`-separated list of mod folders (for example `<client>\mods\azza|<client>\mods\r1dbg`). Each mod replaces only the files it carries (`codol_script_source.c`). `r1xo-client`'s `cx_mod` manages these cvars automatically over RCON.

| Cvar / Command | What it does |
|---|---|
| `codol_scriptMods` | `|`-separated mod folders searched before all other roots |
| `codol_scriptModInit` | Space-separated entry points started after built-in scripts (`path` or `path::func`, default `init`) |
| `codol_scriptModsLoaded` | Read-only list of mod folders found during the last level load |
| `codol_scriptDialect` | Read-only capability string (`ternary preprocessor insert replacefunc mods`) for `mod.ini` `uses=` checks |
| `codol_scriptmodcheck <folder>` | RCON check returning `<folder> ok` or `<folder> missing` |

> [!CAUTION]
> **Test script edits on a spare port first.** A GSC compile error halts level load (`Com_Error(ERR_DROP)`), leaves the server unresponsive to RCON, and requires a process restart. Because `cx_mod` applies mods at runtime, restarting brings the server back cleanly without the broken mod.

## Optional development script notes (not shipped)

These optional tweaks were made in local development script roots and are **not** required to run the server:

- **Final-killcam-only countdown** (`maps/mp/gametypes/_killcam.gsc`, `killcam()`): Show `self.kc_timer` only when `level.showingFinalKillcam || getDvar("scr_killcam_countdown") == "1"`; otherwise set `self.kc_timer.alpha = 0`.
- **Skip IW4 attachment precaches** (`maps/mp/gametypes/_weapons.gsc`, `init()`): Track `weapon + "_" + attachment + "_mp"` names in `level.r1VirtualWeapons` and skip them in `precacheItem` (avoids ~1,080 missing lookups per map).
- **`stow_on_back()` guards** (`maps/mp/gametypes/_weapons.gsc`): Return before `HidePart` when the player has no model or when `self.tag_stowed_back` starts with `wea_` (composed gun models lack IW4 attachment tags).
- **Spawn fallback** (`maps/mp/gametypes/_spawnlogic.gsc`): Fall back to other spawn points or path-node spawns (`r1_spawnFallback`) when a map lacks the gametype's spawn class or places points outside the playable area (prevents restart loops on maps like `mp_bridge`).
