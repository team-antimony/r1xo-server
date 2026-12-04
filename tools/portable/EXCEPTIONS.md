# Server data provenance and replacement tracker (2026-12-02)

Everything here is under `data\` (or `server\data\` in staged builds) using one unified version-free layout across development and production. The **Source version** column records which build each item actually comes from so nothing gets lost when replacing files.

## Older-version files still to be replaced

| Path under `data\` | Source version | Size | Why it is kept / what breaks without it | How to replace / remove it |
|---|---|---|---|---|
| `scripts\` | **1.1.1.13 (C1)** | 1,372 files, 18.7 MB (a full run reads ~277) | No server game scripts ship in 3.19 (its dumped `.gsc` files are effect scripts). Without them no server starts (`codescripts/delete.gsc`). | Write repository-owned server scripts by area (largest code item). |
| `base\client_shipRetail\chinese\` (`common_mp`, `common_gametype_mp`, `code_post_gfx*` + patches/localized) | **1.1.1.13 (C1)** | 13 zones, ~99.3 MB | Hard-mounted at startup; `overlay319\_weapons.gsc` and `_killstreaks.gsc` now gate weapon/stow-model precaches on `codol_isWeaponMounted`/`codol_isModelMounted`, removing C1-only weapon/stow precache warnings, while remaining C1 `scripts\` still reference C1 effects and rawfiles (`maps/mp/gametypes/_gametypes.txt`) absent from 3.19 zones. | Finish native 3.19 effect/rawfile registration alongside clean-room server scripts and drop C1 fallback. |
| `base\main\iw_model_*.iwd`, `iw_config_00.iwd` | **1.1.1.13 (C1)** | 7 files, 71.3 MB | Streamed model geometry referenced by C1 weapon definitions (e.g. `white_phosphorus_grenade_mp` fails at `codol_weapon_loader.c:274` without them). | Drop once C1 weapon definitions are replaced with native 3.19 definitions. |
| `base\c1_keys.bin` | **1.1.1.13 (C1)** | 1 file, < 1 KB | Required when `game\codoMP_client_shipRetail.exe` is the **packed** retail exe (`< 9 MB`, `runtime_unpack_319=1`), which hides its RSA/AES key blocks until runtime. Needed for both remaining C1 zones and on-demand `lf_*.ifs` model decryption. | Keep until keys can be read from the packed exe or encrypted legacy/IIPS loaders are no longer needed. |
| `home-template\common\main\`, `mp\`, `zm\` (`sh1x_svr_scripts.iwd`, `botnames.txt`, `codol_animtrees\`, `codol_rawfiles\`) | **1.1.1.13 / legacy server homes** | 75 files, 4.4 MB | Shared `common\main\` deduplicated; mode subdirs still hold legacy animtrees/rawfiles copied into `home\<mode>\` at startup. | Move remaining needed scripts/trees into repository-owned files. |

## 3.19-native server data (runtime cache / repo-owned)

| Path under `data\` | Source version | Size | Role | Cleanup / replacement note |
|---|---|---|---|---|
| `overlays\r1dbg\` | **r1-mod (repo)** | 10 files, 80 KB | Debug GSC overlay. | Repo-owned; optionally gate behind a dev flag in production. |
| `cache\zones\` (runtime only, not staged) | **3.19.26.22** (extracted on demand from `game\IIPS\IIPSDownload\ff_*.ifs`) | ~171 MB + ~20–40 MB/map | Optional: `_ifs_index.tsv` plus `.ff` files written only by the explicit `V461_IfsEnsureZone` helper. No runtime path (start-up, map mount, NCS, tables, weapons, attachments) calls it; those read the `ff_*.ifs` members in memory. Safe to delete anytime. | Pure IIPS-only retail installs work without loose `client_shipRetail\chinese\`. |
| `cache\models\` (runtime only, not staged) | **3.19.26.22** (decoded on demand from `game\IIPS\IIPSDownload\lf_*.ifs`) | ~12–30 MB per active map set | Optional: `_lf_models_index.tsv` plus decoded XModels written only by the explicit `V461_IfsEnsureModel` helper. Streamed models decode in memory. Safe to delete anytime. | Replaced 16,095 pre-decoded loose files (1,397 MB). |

## Already removed from staged production builds

- **Pre-decoded 3.19 `models\`** (16,095 files, 1,397.4 MB — replaced by in-memory `lf_*.ifs` decoding in `v461_ifs_cache.c`)
- **QA 3.3.3.3 `zones-compat\`** (4 `.ff` files, 96.9 MB — replaced by native 3.19 version-461 animtree & animlist resolution in `cscr_parser.cpp` and `codol_model_animation.c`)
- **1.1.1.13 `common_gametype_zm` + patch/localized** (4 `.ff` files, 75.1 MB — replaced by 3.19's `common_gametype_zm.ff` + `_zombiemode_challenges.gsc` native ZM XP awards)
- **Pre-extracted 3.19 `rawfiles\`** (40 files, 255 KB — `mp/playeranim*` and `animtrees/multiplayer.atr` now read directly from `common_mp.ff` via `V461_TablesRawFile()`)
- **Client drop-in removals**: `data\319\tables\mp_coMarketplaceItems.csv` (328 KB), unused QA `r1_english.txt` (1.01 MB), and all 6 bundled `backend\publisher\319\*.info` files (92 KB — replaced by clean-room `local_auth/publisher319.py`). `client\iw4_quick_xanims.bin` (498 KB) is intentionally kept for `bg_legacyAnims`.
- 1.1.1.13 videos, image and sound archives, and unused zones
- QA 3.3.3.3 map/addon zones and loose models
- QA/3.19 sidecar `.tsv` tables and all client-dumped `r1-mod_*319*` / `r1-mod_tables319\` files (loaded natively from 3.19 `.ff` zones)
- Pre-extracted `zones-319-maps\` (1,706 MB, 65 files — replaced by in-memory `IFS2.dll` zone mounting)
- 1,429 unused files (45.9 MB) from `playeranim-319\`
- Lobby seed profiles (`state\profiles\mpdata*` — synthesized in memory via `CODOL_SynthesizeDefaultProfile`)
- Duplicate `sh1x_svr_scripts.iwd` / `botnames.txt` copy in `home-template\` (-4.3 MB)
