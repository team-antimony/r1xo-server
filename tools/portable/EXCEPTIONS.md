# Older-version data the 3.19 server still uses (2026-11-29)

Everything here is under `server\data\` unless said otherwise. Sizes are of the staged folder. "Breaks without" is
what a test showed; where it says "not tested alone", removing it has not been tried by itself. Tests are server starts
with bots, not proof of correct behaviour in a client.

| Item | Size | Why it is kept / what breaks without it | How to remove it |
|---|---|---|---|
| 1.1.1.13 server scripts (`scripts-1.1.1.13\`) | 1,372 files, 19 MB (a full run read 277) | No server game scripts were found in 3.19 (its dumped `.gsc` files are effect scripts). Without them no server starts (`codescripts/delete.gsc`). | Write our own server scripts, by area. Largest item. |
| 1.1.1.13 `common_mp`, `common_gametype_mp` zones and patches | part of 17 zones, 174 MB | Without either group, multiplayer does not start (weapon `barrett_mp` cannot be registered). | 3.19-first loading for weapons (new warnings today), native weapon numbering and definitions (Phase 4). |
| 1.1.1.13 `code_post_gfx*` zones | in the 174 MB | Without them no server starts (`maps/mp/gametypes/_gametypes.txt`; 3.19 has no file at that path). | Own mode list files, or read 3.19's `code_post_gfx_mp` (needs asset type 45). |
| 1.1.1.13 `common_gametype_zm` zones | in the 174 MB | Zombies does not start (`mp/gametypesxptable.csv`; 3.19 has no table of that name). | Own table, or change the scripts that read it. |
| Five localized / patch zones: `localized_code_post_gfx_mp`, `localized_common_gametype_zm`, `patch_localized_common_mp`, `patch_localized_common_gametype_mp`, `..._zm` | in the 174 MB | No use seen; two test servers ran without them. Kept until a run over every map without them. | Drop after that run. |
| 1.1.1.13 `iw_model_*` and `iw_config_00` archives | 7 files, 71 MB | Streamed model geometry; without the models, servers stop loading weapons. 259 of 550 model files used have no 3.19 file of the same name. | Needs the matching models to come from 3.19 as well, then re-test. |
| Other 1.1.1.13 files beside these | about 4 MB | Not tested alone. | Test and drop. |
| QA 3.3.3.3 common zones (`zones-qa-3.3.3.3\`: `common_mp`, `common_gametype_mp`, two localized) | 4 files, 97 MB | Before the older map zones were dropped, zombies did not start without QA zones (a missing zombie animation). With the default load order QA supplies about 300 animations and a few other assets; with `-First319` about 10 assets. These four are not tested alone. | Make `-First319` the default after a client check, then find 3.19 sources for what is left. |
| Lobby seed profiles (`state\profiles\mpdata`, `state\profiles\mpdata_s.ranklevel31.proposed`) | 2 files, under 1 KB | The secure seed is what a connecting client is attached to (`attached from lobby file`); without it the client is dropped with "Secure player profile unavailable" (seen on both a dedicated and an on-demand server). The public seed is the class/gun stand-in the gametype scripts read (`QA public profile stand-in: loaded`); without it: "no mpdata in codol_profilePath" and "no skills/dm profile". | Build a default from a new player's own upload at connect, then drop both seeds. |
| Server home template (`home-template\`: script archive, anim trees, raw files, bot names) | 77 files, 9 MB | Copied into every server home. Taken from older server homes. Not tested alone. | Move what is needed into repository-owned files. |

Already removed from the folder: 1.1.1.13 videos, image and sound archives and unused zones, QA map and addon zones,
QA's loose models, 1.1.1.13's key file (the keys now come from the 3.19 client), QA/3.19 sidecar `.tsv` tables, and all
client-dumped `r1-mod_*319*` / `r1-mod_tables319\` files (now loaded natively from the 3.19 `.ff` zones).
