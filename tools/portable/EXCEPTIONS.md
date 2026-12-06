# Server data provenance and replacement tracker (2026-12-02)

Everything here is under `data\` (or `server\data\` in staged builds) using one unified version-free layout across development and production. The **Source version** column records which build each item actually comes from so nothing gets lost when replacing files.

## Older-version files still to be replaced

| Path under `data\` | Source version | Size | Why it is kept / what breaks without it | How to replace / remove it |
|---|---|---|---|---|
| `scripts\` | **1.1.1.13 (C1)** | 1,372 files, 18.7 MB (a full run reads ~277) | No server game scripts ship in 3.19 (its dumped `.gsc` files are effect scripts). Without them no server starts (`codescripts/delete.gsc`). | Write repository-owned server scripts by area (largest code item). Until then it ships inside `r1xo_c1_compat.zip`: `tools\import-data.ps1 -CompatPack` restores it, so no 1.1.1.13 install is needed. |
| `base\client_shipRetail\chinese\` (`common_mp`, `common_gametype_mp`, `code_post_gfx*` + patches/localized) | **1.1.1.13 (C1)** | removed | **Not shipped or read.** Ten startup zones and every map zone come from the 3.19 client's IIPS set; the staged copy was quarantined and deleted 2026-12-05 (`work/backups/base-client_shipRetail-removed-20261205/`). | Removed. |
| `base\main\iw_model_*.iwd`, `iw_config_00.iwd` | **1.1.1.13 (C1)** | removed | **Not shipped or read.** Streamed geometry now resolves from the 3.19 IIPS `lf_*.ifs` members. Audit 2026-12-05: `mp_killhouse_sh`, `mp_nuked`, `mp_raid` made 214-217 lookups each with zero misses with the archives absent; `mp_killhouse_sh`/`mp_nuked` pass spec QA (mp_raid still has its pre-existing `_explosive_barrels.gsc` error). Quarantined at `work/backups/base-main-removed-20261205/`. | Removed. |
| `base\c1_keys.bin` | **1.1.1.13 (C1)** (same bytes in every 3.19.26.22 build) | 1 file, < 1 KB | Optional fallback only. Every 1.1.1.13 `C1.exe` and every 3.19.26.22 `codoMP_client_shipRetail.exe` (packed or unpacked) carries the same two key blocks, which the server now locates by SHA-256, so it reads the hoster's own 3.19 program and this file is no longer shipped by `tools\stage-dropin.ps1` / `tools\stage-portable.ps1`. The file is still needed when the selected program cannot supply the blocks (then the startup mount falls back to it), for the remaining C1 zones and for on-demand `lf_*.ifs` model decryption. The server does not fall back to `fs_basepath/C1.exe`: keys come from `codol_clientExe` (the 3.19 program) or this file, and the server refuses to start without a 3.19 installation. | `tools\codol_export_c1_keys.py` writes a byte-identical file from any carrier (1.1.1.13 `C1.exe`, packed or unpacked 3.19 exe); `tools\import-data.ps1` does it automatically when the 1.1.1.13 folder has none. |
| `home-template\common\main\`, `mp\`, `zm\` (`r1xo_svr_scripts.iwd`, `botnames.txt`, `codol_animtrees\`, `codol_rawfiles\`) | **1.1.1.13 / legacy server homes** | 75 files, 4.4 MB | Shared `common\main\` deduplicated; mode subdirs still hold legacy animtrees/rawfiles copied into `home\<mode>\` at startup. | Move remaining needed scripts/trees into repository-owned files. |

## 3.19-native server data (runtime cache / repo-owned)

| Path under `data\` | Source version | Size | Role | Cleanup / replacement note |
|---|---|---|---|---|
| `319ref\mp\` | **3.19.26.22** (MP bank, attachment and bot tables) + **1.1.1.13** (`constConfigStrings_coop.csv`, `_zm.csv`, `cyborgclasstable.csv`) | 6 files, ~200 KB | Loose reference engine tables read first by `load_engine_string_table`: `constConfigStrings_mp.csv` (2,053 rows), `coWeaponAttachmentTable.csv`, the coop/ZM constant banks, `cyborgclasstable.csv` (ZM roster) and `botdifficultytable.csv` (43 properties x 4 tiers, extracted from the 3.19 `common_mp_reload.ff` StringTable). `codol_319ReferencePath` points here instead of `fs_basepath`; both stagers copy the folder. | Coop/ZM banks have no 3.19 source (ROADMAP §0.7), so they stay 1.1.1.13 until a retail dump supplies them. The bot loader accepts the 3.19 `minNonAutoFireDelay`/`maxNonAutoFireDelay` rows and treats the 1.1.1.13-only crouch timers as optional. |
| Reference table dump | **3.19.26.22** (r1xo client `r1-mod_tables319`) | not shipped | The complete 1,111-file client table dump (`mp/*.csv`). Reference only; it is not read by the server and is kept outside the distribution at `D:\call-of-duty-files\dumps\319-tables\319dump\`. | Do not point `codol_319ReferencePath` at it wholesale: extra tables changed the weapon window (slot budget full). |
| `overlays\r1dbg\` | **r1xo client (repo)** | not shipped | Debug GSC overlay, development only. | Kept in the dev tree; the server stagers no longer copy it. |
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
- Duplicate `r1xo_svr_scripts.iwd` / `botnames.txt` copy in `home-template\` (-4.3 MB)
