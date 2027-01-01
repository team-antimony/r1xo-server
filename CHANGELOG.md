# Changelog

Versions are SemVer 2.0.0 (`0.x.y`), with the same annotated `vX.Y.Z` tag as `r1xo-client`. PATCH for beta
iterations and fixes, MINOR for feature batches, `1.0.0` only after the P0 gaps close. A beta is a label in the
release title and notes ("v0.1.0 (beta 1)"), not a tag suffix or a GitHub pre-release. Dated sections below are
history from the previous scheme; the CoD4x server history follows them.

## 0.10.3 - 2027-01-01

- Fixed (custom-game bot names): `SV_WriteQAProbeMessage` now calls `CODOL_RefreshServerPlayerNames()`, so a bot that
  joins after the host gets its `d 2452+slot` name configstring published on the live path (it only ran in
  `SV_SendClientSnapshot`, which the live send loop bypasses). Snapshots also hold a player out of `clients[]` until
  that player's name configstring has been delivered to the recipient (`CODOL_PlayerNameDeliveredToClient`), so 3.19
  never latches an empty `clientInfo[slot].name` (killfeed blanks, `&&1` on the podium, duplicated host rows in the
  After Action Report). (`src/sv_main.c`, `src/sv_snapshot.c`, `src/sv_client.c`, `src/server.h`)
- Fixed (Winner's Circle): podium clones now hold their composed weapon (`r1xo_attachPodiumWeapon`, linked to
  `tag_weapon_right`, hidden during emotes); `emote_select` menu responses resolve for all 64 menu slots (they were
  capped at 32, so emotes never played); the podium is ranked again from the live score/kills/deaths when the
  ceremony starts and logs each pick (`CoDOL winners circle: rank N ...`), because `level.placement` is only computed
  once at match end. (`scripts/overlay319/maps/mp/gametypes/_winners_circle.gsc`, `src/g_cmds.c`,
  `src/codol/script/codol_script_model_animation.c`)
- Fixed (final killcam): the in-process listen server kept a 2 MB snapshot archive, which evicted the frames a
  round-ending killcam replays (the kill is up to ~15 s old plus the round-end delay), so the replay started at a much
  later moment. The listen profile now keeps an 8 MB archive with 8192 cached entities / 2048 cached clients
  (`src/server.h`). The killer's playercard is shown again during the final killcam and a countdown timer is shown
  only during the final killcam, not mid-match killcams. (`_killcam.gsc`)
- Changed (FFA end screen): the outcome text uses the default font at the retail positions (title, reason, then
  1st/2nd/3rd). (`_hud_message.gsc`)
- Known (not fixed): throwing-knife kills in round-ending killcams. The in-game result of these changes had not been
  checked on a live match when this version was cut.

## 0.10.1 - 2026-12-31

- Fixed (Dwarf Bounce Pads): Updated `scripts/overlay319/maps/mp/gametypes/_r1_dwarf_pads319.gsc` so touching any of
  `mp_dwarf_sh`'s 14 `"jumping_up"` bounce pad triggers launches the player automatically (walking, running, sprinting,
  or jumping onto a pad) without requiring a fresh Sprint tap, discovers triggers immediately after frame 0, and keeps
  Jump/Sprint launch above pads plus `MOD_FALLING` immunity.

## 0.10.0 - 2026-12-31

- Fixed (UFO / Noclip & Human-First Round Start):
  - Matched retail 3.19 `PM_NoclipMove` (`sub_415FE0`) and `PM_UFOMove` (`sub_416230`) in `CODOL_PM_FreeMoveC1`
    (`src/codol/player/codol_pmove_c1_ground.c`): LMB (`buttons & 1u`) ascends, RMB (`buttons & 0x100000u`) descends,
    UFO flattens forward to the horizontal plane and halts immediately on zero input, Noclip applies the 10x sprint
    boost (`buttons & 2u`), and both use retail 8.25 friction / 100 stopspeed. Made `Cmd_UFO_f` and `Cmd_Noclip_f`
    mutually exclusive (`src/g_cmds.c`).
  - Added `scr_r1xo_wait_for_human` (default `1`, set in `r1_listen.c`) and gated `matchStartTimerPC()`
    (`_gamelogic.gsc`) and `maintainBots()` (`_codol_bots.gsc`) on the first human player spawning / picking a class
    (`hasSpawnedHuman()` / `humansSpawned > 0`), preventing bots from joining ahead of the host or starting the
    round-start timer before the host picks a class.
- Added (Winner's Circle Podium & Emotes): Implemented 3.19 client-composed `sf_top3players` podium clones using
  `V461_CAT_ATR` `"player_3rd_person"` (`post_game_*` idle/emote clips), V-formation staging, `setCardDisplaySlot`,
  and `emote_select` playback (`_winners_circle.gsc`).
- Added (DMZ Phase 2): Added `codol_dmzrefreshloadouts()`, retail pickup/heal audio, death fireworks, DMZ podium
  audio, interactive doors and treasure chests, and BR bot safe-zone rotation.
- Added (PvE Survival, ZM & Zarena Polish): Wired revive token inventory (`50000`/`50001`), visible hold-`F` revive
  progress, kiosk cursor/POV lock, actor muzzle flash and smooth stance anims, animated wave banners and floating
  kill-reward HUD, ZM/Zarena retail difficulty CSVs, risers/chasers, Island volumes, and solo instant-loss revive UI.
- Changed (Packaging & Integrity): Renamed the dedicated server binary to `r1xo_dedrun.exe` with hash-verified
  `manifest.json` and built-in `r1-listen.dll` listen-server packaging.
- Fixed (Destructible & DynEnt Collision): Fixed destructible props and brush `DynEnt`s (e.g. `mp_highrise`
  cubicle panels, oxygen tanks, propane tanks, photocopiers, and transformers) keeping stale collision after
  destruction:
  - Rotated category-1 `DYNENT_DRAW_BRUSH` world-space AABBs by `QuatToAxis(def->quat)` and traced submodels via
    `CM_TransformedBoxTraceRotated` (`0x4BE030`/`0x4BE0C0` -> `0x6682E0`) in
    `src/codol/collision/codol_dynent_runtime.c`.
  - Forwarded melee hits on `TRACE_HITTYPE_DYNENT_MODEL` / `TRACE_HITTYPE_DYNENT_BRUSH` in
    `src/codol/collision/codol_glass_world.c` to `CODOL_DynEntBulletDamage` so knife hits clear server collision in
    lockstep with client `DynEntCl_MeleeEvent` (`0x4BC1D0`).
  - Added `CODOL_EV_RADIUSDAMAGE` (C1 event `98` / 3.19 event `134` `EV_RADIUSDAMAGE`, `es+0x58` range, `+0x5c`
    minDamage, `+0x60` maxDamage) in `CODOL_DynEntRadiusDamage` so splash-destroyed `DynEnt`s also unlink in client
    prediction (`CG_EntityEvent` `0x532910` `case 134`).
  - Added `script_destruct_collision` (`"pre"` delete / `"post"` `NotSolid`->`Solid`) clip-brush lifecycle handling
    and mounted retail 3.19 destroyed wreck models (`com_propane_tank02_des`, `prop_photocopier_destroyed`,
    `machinery_oxygen_tank01/02_des`, `com_electrical_transformer_large_des`, `com_trashbin02_dmg`, etc.) in
    `scripts/overlay319/common_scripts/_destructible.gsc`.
- Fixed (Minimaps & Level Scripts):
  - Restored `"fs:scripts"` as the default `codol_scriptPath` fallback when loose `data/scripts/` is absent so
    `main/r1xo_svr_scripts.iwd` resolves `mp_highrise` and the other 8 IWD-backed maps (`mp_afghan`, `mp_bog_sh`,
    `mp_crash_tropical`, `mp_cross_fire`, `mp_estate_tropical`, `mp_fav_tropical`, `mp_overgrown`, `mp_storm_spring`)
    in `r1xo-listen.dll`, `C:\ProgramData\r1xo\server`, and release packages. (`src/cscr_parser.cpp`)
  - Added clean-room 3.19 level scripts for `mp_boomtown`, `mp_cargoship`, `mp_con_spring` (including its retail
    `compass_map_contingency` `minimap_corner` bounds), `mp_hunted_spring`, and `mp_suburbs`, and fixed missing or
    wrong compass materials in `mp_overwatch_sh`, `mp_ambush_sh` (`compass_map_mp_convoy` / `compass_map_mp_convoy_cha`),
    `mp_bridge` (`compass_map_so_bridge`), Survival (`coop_survival_mp_crash_tropical`, `coop_survival_mp_overgrown`),
    and Zombie Hunter (`mp_deathmarch_chap1_c`, `mp_deathmarch_chap1_d`).
  - Deduplicated overlaid `minimap_corner` entities and respected `level.requiredMapAspectRatio` in
    `scripts/overlay319/maps/mp/_compass.gsc`.
- Fixed: prevent 3.19 slot-1/2/3 splashes (`playercard_splash`, `challenge`, `announcer_line`) from closing active
  slot-0 kill medals (`splash`/`sf_splash`/`sf_top_splash`) after 1 frame via `CG_ShowSplash` (`0x006132B0`), filter
  literal `"null"` column-9 splash sounds, and pre-register `mp_last_stand`, `mp_challenge_complete`, and `mp_level_up`
  in `CS_SOUNDS` during level init. (`scripts/overlay319/maps/mp/gametypes/_hud_message.gsc`)
- Fixed (In-process Listen Server 32-bit VA & `ERR_DROP` Recovery): Eliminated 32-bit virtual-address exhaustion and
  75 s stall timeouts when loading multi-zone `coop_survival_*` maps (`mp_cross_fire`, `mp_mountain`) inside
  `r1xo-listen.dll`:
  - Added `CODOL_AdoptZoneImage()`, header-sized `CODOL_Inflate()`, and `CODOL_OpenFastFileImageOwned()` (in-place
    signed `IWff0100` AES-CTR decrypt + immediate `free(raw)` before adopting `out->data`), cutting peak single-zone
    open VA by ~190 MB (`codol_assets.{h,c}`, `codol_fastfile.c`, `codol_asset_commands.c`, `v461_ncs.c`).
  - Made `CODOL_BeginZoneReplay()` allocate XFile load blocks lazily and skip allocating zero-only block 2
    (`codol_load_blocks.c`), opened zone sources largest-first in `mount_sources()` while keeping exact `0..count-1`
    override precedence (`codol_load_blocks.h`, `codol_asset_registry.c`, `codol_asset_commands.c`), skipped duplicate
    Group-1 IIPS `common_gametype_mp` mounts under `R1XO_PROFILE_LISTEN` (~90 MB saved on MP), flushed orphaned Group-0
    generation caches in `CODOL_ReleaseRetiredArchives()` (~160 MB committed / ~254 MB VA leak across map switches),
    and compacted Win32/CRT heaps in `CODOL_UnloadCategoryAssets()`.
  - Wrapped `R1XO_ListenProcessCommands()` in a valid `setjmp(*abortframe)` with `Cbuf_Init()` reset on `ERR_DROP`
    (`src/codol/listen/r1xo_listen.c`), extended `SV_Shutdown` Group-1 teardown under `R1XO_PROFILE_LISTEN` to
    `"Server crashed:"` / `"Server disconnected"` (`src/sv_main.c`), enriched `CoDOL map mount failed` diagnostics
    with zone basename and `CODOL_FastFileOpenFailure()`, and added `ERR_DROP` fail-fast (`78 ms`) plus back-to-back
    constrained-VA `coop_survival_mp_mountain` / `coop_survival_mp_cross_fire` regression checks to
    `tests/test_r1xo_listen_host.c`.
- Added (In-process Listen Server & Fast v461 Boot Caches):
  - Added versioned, CRC32-checked, atomic binary disk caches (`codol_v461Cache`, default `1`) for `V461_NcsBuild`
    (`v461_ncs.c`), `V461_MarketEnsureLoaded` (`v461_attach.c`), and `V461_TablesBuild` (`v461_tables.c`) keyed by
    IIPS/loose-zone FNV-1a fingerprint + schema version, cutting warm `tables.total` from `6.26 s` to `25 ms` and
    `ncs.build` from `4.06 s` to `1-2 ms` with thread-safe `IFS2.dll` locking (`v461_bin_cache.{h,c}`,
    `v461_ifs_cache.{h,c}`, `tests/test_codol_v461_cache.c`).
  - Added `PROFILE=listen` (`R1XO_PROFILE_LISTEN=1`) producing relocatable 32-bit `bin/r1xo-listen.dll` /
    `bin/r1xo-listen_debug.dll` (`tools/BUILD-CODOL-LISTEN.ps1`) exporting strictly the 11 `r1xo_listen_*` C ABI
    functions (`src/codol/listen/r1_listen.{h,c,def}`), running `Com_Init` + `V461_TablesBuild` + `Com_Frame` on an
    isolated 8 MB server thread with `setjmp`-based `Com_Error`/`Sys_Error`/`Sys_Quit` recovery (host survives fatal
    errors), zero global crash-handler hijacking, and lockless `32x32KB` SPSC loopback packet rings in `src/sys_net.c`
    (`tests/test_r1xo_listen_host.c`).
- Fixed: a class's weapon camo now shows in the match, not only in the lobby. (`src/codol/snapshot/codol_qa_inventory.c`)
- Fixed: a knife lunge now carries the player to the target. (`src/codol/r319/codol_319_pmweapon_bridge.c`)
- Added: HUD elements can use the 3.19 client's fonts 8 to 15 as `font8` .. `font15`; `font8` is the narrow scoreboard
  font. (`src/asmsource/_g_hudelem.asm`, `src/codol/snapshot/codol_engine_state.c`)
- Fixed: Team Deathmatch counts 1 per kill instead of 100, so a match ends at the lobby's kill limit (default 75), and
  the HUD score bar fills up to the limit. (`war.gsc`, `_r1xo_score_bar319.gsc`)
- Changed: the end-of-match screen follows the original: team bands from the client's `matchresult_team_background`
  materials, the scoreboard font, one fade-in instead of typed text, no black and white filter, and no points popup on
  the last kill. (`_hud_message.gsc`, `_gamelogic.gsc`, `_rank.gsc`)
- Added: the red kill marker plays `mp_hit_kill` instead of the normal hit sound. (`_damagefeedback.gsc`)
- Added: the bounce pads on Dwarf work: Sprint on or just above a pad launches the player forward.
  (`_r1xo_dwarf_pads319.gsc`)
- Added: the class melee weapon has its own slot: hold Melee to draw it, next weapon returns to the primary and
  previous weapon to the secondary. (`_r1xo_melee_slot319.gsc`)
- Added (PvE Modes & AGPLv3 Mode Expansion): Integrated AGPL-3.0-or-later mode script suites under an automated
  3-tier provenance gate (`tools/verify_script_provenance.py`) and live retail-3.19 asset & gameplay verifier
  (`tools/verify_mode_assets.py`):
  - **Zombie Hunter (`zhunt`):** Full `mp_deathmarch_chap1` and `mp_deathmarch_chap1_b` campaign/chapter suite
    (`56` Tier-1A AGPL scripts + clean-room `_betty_projectile.gsc`), `zhunt_{zombie,dog,miniboss,finalboss}` actor
    species & consolidated single-file animscript loader (`src/codol/player/codol_actor_scripts.cpp`), and
    chapter-guarded prop models.
  - **Zarena Coliseum & Kaiju Boss (`zarena`):** Per-map subzone script loader (`zarena/coliseum/` on
    `za_coliseum`, `src/codol/script/codol_script_source.c`, `src/cscr_parser.cpp`), full Coliseum overlay suite
    (`18` Tier-1A files + clean-room `za_coliseum.gsc`), `zombie_kaiju_boss` species & `10` animscripts scoped to
    `za_island`, and clean-room bridge helpers (`_zarena_{anims,boss_hud,present,pve,team_skills}.gsc`,
    `_zombiemode_locomotion.gsc`, Tier-1B `_zombiemode_utility.gsc`).
  - **Survival & Survival Plus (`survival/`):** Subzone overlay loader for `coop_survival_*` sessions, `27` Tier-1A
    AGPL Survival/Survival Plus modules (backpack, cover, economy, endless, equipment, intro, kiosk, medals,
    movement, support, airdrop/events, Black Hat/C4/Wildfire, special `enemy_gs_*`/`enemy_so_*` aitypes), and `19`
    clean-room `survival/aitype/` bindings initializing all `22/22` retail `coop_survival_mp_firingrange` spawners
    with `codol_isModelMounted` guards.
  - **ZM & Shared PvE/MP Overlays:** `17` Tier-1A ZM modules, `common_scripts/{_codol_equipment,_pve_companion}.gsc`,
    `maps/mp/{mp_overwatch_sh,gametypes/_weapon_deathfx,gametypes/_room_entry}.gsc`, and shared C PvE builtins
    (`src/codol/script/codol_script_pve_builtins.{h,c}`).

## 0.9.1 - 2026-12-22

- Added (Zombies & Net): Implemented 3.19 18-bit `EV_PLAY_FX_ON_TAG` / `EV_STOP_FX_ON_TAG` wire packing so
  bolted actor FX (cyborg glowing eyes/mouths, sprinter trails, juggernaut boss eyes, hound eyes/lights, and
  attached neck/limb blood) replicate reliably to 3.19 clients. (`src/sv_snapshot.c`, `tests/oracle_319/`)
- Fixed (Zombies): Overhauled barricade tearing and window entry around native `animScripted()` and
  `ActorStartNegotiation` — 3 offset attack spots at window reach (32u), full plank-pull follow-through,
  dynamic `disconnectpaths`/`connectpaths`, filtered `c4_point` entities, real `zm_dog::jump()` and
  `zm_juggernaut::jump()` traversals, retail interior `*_spawners_dog` hound spawns, roarer barricade entry,
  and grounded/clear spawn validation. (`scripts/overlay319/zm/`)
- Fixed (Zombies): Overhauled zombie/hound/juggernaut locomotion, combat, pain, and death animscripts; wired
  68-model limb dismemberment and crawlers, all 4 color archetypes, power-on world model swaps, random mystery
  box locations, intel scoreboard counts, Round 1 and between-round breathing room, monochrome+blur bleedout HUD
  in ZM and Zarena, and extraction black-hole portal FX/HUD. (`scripts/overlay319/zm/`, `scripts/overlay319/zarena/`)
- Added (DMZ): Clean-room 3.19 Battle City DMZ parity from retail demo captures — prematch drop-zone selection,
  map-wide ground loot, grounded airdrops, precomposed 2-slot weapons with `[F]` swap, B-menu drops and real
  attachments, medkit/attachment hotkeys (4/5/6/7), one-life no-respawn, 17-bit inventory stats, gate-12
  jumbotron/in-play counters, slot-1 scoreboard, rainstorm world events (`scr_dmz_trigger_event`), and silenced
  generic MP announcer overlap. (`scripts/overlay319/maps/mp/gametypes/_r1xo_dmz319*.gsc`, `src/codol/script/codol_script_dmz.c`)

## 0.9.0 - 2026-12-21

- Fixed (Zarena & ZM): Completed retail 3.19.26.22 clean-room fidelity pass (`b4b24dd`): repaired 24 `doDamage`
  arg-order calls and `codol_radiusdamage` order, fixed Pack-a-Punch, health regen after revive, `za_coliseum` 3D
  scoreboard digits/cards, `za_island` & `za_coliseum` minimap setup (`compass_map_*`), island random events
  (ghostly fog, quicksand, rainstorm, eclipse, cave-in, shocking stream) with localized banners/FX/dialogue,
  15 s black-and-white launch-tube waiting intermission with linked zero-bounce climb and free POV, 4-beat 10 s
  intro flyover, 25 s+ opening monologue, per-second wave countdown dialogue, between-round loadout tip popup,
  gambler spire prompt & crystal roll rules, kill-only outlined `+25` pulsing score popup, melee evasion window
  with front-cone reach tuning, visible glowing pickup orbs, and mounted skill activation FX.
- Fixed (Weapons): Restored IW4 hip quick-swap xanims, instant YY cancel, room toggle sync, and 0.5 s idle blend
  (`weapAnim 1`) on double-tap cancel. (`e80094c`, `553516b`, `e891849`, `48d01a7`)
- Fixed (Destructibles): vehicles and toys now explode from a close frag or semtex across MP maps. The script
  no longer subtracts G_Damage's native health reduction a second time, and explosive splash applies the retail
  destructible bias so the 350-health Terminal vehicles detonate from one grenade. Covers the shared
  `common_scripts/_destructible.gsc` path used by every map. (`scripts/overlay319/common_scripts/_destructible.gsc`)
- Fixed (Actors): production server builds no longer drop zombie/actor `setFlaggedAnimKnobAll` and
  `animscripted` commands when XAnim debug names are absent. The animation wire resolver now recovers the
  3.19 actor trees' top `%body` blend node from the NCS table (`body`) while leaving dog trees on their native
  state path, restoring zombie animation delivery on release builds. (`src/codol/assets/codol_model_animation.c`)
- Fixed (Zarena): `za_coliseum` first spawns now use the map's four authored arena player start markers instead
  of the island pod shaft coordinates, so players no longer spawn outside the arena and fall into the void.
  Revives use the same arena starts, coliseum wave actors spawn on an interior arena ring, and the shared PvE
  roster maps unavailable island-only species to the live coliseum zombie actor. (`_zarena.gsc`, `_zarena_host.gsc`,
  `_zarena_pve.gsc` under `scripts/overlay319/zarena/`)
- Changed (Killcam): restored `codol_qaKillcamState 1` by default, including the native killcam header, footer
  and player card. Disabling that state removed the HUD; this restores the native lifecycle.
  (`src/codol/net/codol_network.c`)
- Changed (Destructibles): matched MW2 GSC destructible rules on the 3.19 server overlay. Cars now use the
  staged vehicle health pool (Russian police car total 1,250 instead of 350) and keep a visible collidable wreck;
  wall fans break only from gunfire into `cs_wallfan1_dmg` with no blast or splash damage; file cabinets break
  without exploding; TVs, electric boxes, air conditioners and fluorescent lights use their MW2 blast sizes;
  explosive barrels and propane tanks remain sensitive. Debug probe: three 50-damage rifle hits leave the car at
  1,100 health, two 50-damage splash hits explode it into its wreck; a fan ignores splash, then breaks after three
  50-damage hits into `cs_wallfan1_dmg`; a cabinet breaks without a blast; an `explodable_barrel` keeps health 150.
  (`scripts/overlay319/common_scripts/_destructible.gsc`)

- Fixed (Zombies & Zombie Arena): restored and then independently reimplemented the `zm/` and `zarena/` gameplay
  trees as AGPL-3.0-or-later clean-room scripts, clearing the 2026-12-19 Ember Forge license blocker recorded in
  `NOTICE.md`. Preserves the 16-round Cyborg Rising campaign and timed final heavy boss, primary/secondary profile
  loadout spawning with `m9_mp` fallback, battery charge published to the 3.19 client HUD, blue sever splatter,
  roarer/hound actors and hit feedback, ZM scoreboard deaths/downs/revives, Zarena hitmarker/feedback and corpse
  handling, difficulty round limits (8/12/16), intel difficulty/icons/profile state, solo bleedout/wipe handling,
  a 1-second zombie melee swing cooldown, clean-room wrappers for `zm_zombie_training` and `za_coliseum`,
  coliseum arena spawns, skill HUD streams, chest wave checks, and asynchronous match end. The unused Ember-era
  compatibility builtins were removed; only the shared model-mounted probe and ZM/Zarena scoreboard publication
  methods remain. (`scripts/overlay319/zm/`, `scripts/overlay319/zarena/`,
  `src/codol/script/codol_script_host.c`, `src/codol/r319/codol_319_snapshot.c`,
  `src/codol/player/codol_actor_lifecycle.cpp`, `src/codol/script/codol_script_menu.c`,
  `src/codol/script/codol_script_hud_misc.c`)
- Fixed (Zombies & Zombie Arena runtime): hardened the clean-room scripts after headless bot playtests —
  guarded undefined Zarena boss actor comparisons during actor damage, removed invalid `notSolid` calls from
  dog/juggernaut death wrappers, kept ZM bleedout/solo-wipe cleanup from terminating itself on its own
  `laststand_over` notification, detached the ZM end-game exit thread so the result log and `exitLevel` survive
  `endon("end_game")`, and normalized timer values/waits to float seconds.
  (`scripts/overlay319/zm/maps/mp/gametypes/_zombiemode.gsc`, `_zm_laststand.gsc`, `_zm_special.gsc`,
  `_zm_spawner.gsc`, `_zarena.gsc`, `_zarena_spawner.gsc`, and dog/juggernaut/shared animscripts)
- Fixed (Zombies clean-room): independently rewrote the final 20 ZM scripts that remained byte-identical to the
  Ember Forge reference. The dog/juggernaut animscript wrappers now match the original animation entrypoints,
  and `_zombiemode_locomotion.gsc`, `_zombiemode_poi.gsc`, and `_zombiemode_smoke.gsc` are fresh implementations
  preserving the original movement-intent, lure/ring-slot, and smoke-suppression gameplay behavior. Verified
  against the original runtime with identical POI ring output and map-boot smoke. (`scripts/overlay319/zm/`)
- Changed (Script attribution): re-derived the equipment-family table from the mounted 3.19
  `mp/coMarketplaceItems.csv` `equ` rows and base-family naming rules, and documented the weapon-state mapping from
  the retail 3.19 state writers; removed obsolete Ember Forge attribution comments from both sources.
  (`src/codol/script/codol_script_profile_loadout.c`, `src/codol/r319/codol_319_weapon_state_map.c`)

- Added (dedicated): `start-server -Gametype dmz` selects the Game of Valor assets for `mp_battlecity` and
  `mp_battlecity_mountains`. Solo DMZ deploys players without the PvP class menu and starts the round
  countdown only once a human has deployed. Players who join after the round starts spectate.
  (`start-server.ps1`, `start-server.sh`, `scripts/overlay319/maps/mp/gametypes/_r1xo_dmz319.gsc`)
- Fixed (DMZ): safe-zone compass discs now publish to 3.19 clients (current zone type 2 and next zone type 6,
  refreshed every 250 ms) through new `codol_dmzsetbroadcast` / `codol_dmzsetcompassdisc` /
  `codol_dmzclearcompassdisc` script methods and 3.19 events 171–173; the damage circle and its anchors shrink
  together over `scr_<gt>_circleShrinkTime` (default 15 s). With the true DMZ asset category (`fs_game dmz`)
  the 283-model NCS table mounts `codo_lacquerbox_red`, `dmz_pickups_armor` and `grenade_bag`; DMZ resolves
  its loot models through `codol_isModelMounted` instead of `com_plasticcase_friendly`, whose model number is
  outside that table and drew the red `FX` placeholder. Battle City and Mountains also apply their official
  baseline PvP fog. Arena DMZ FFA now disables PvP training bots, suppresses the last-man-alive early match end,
  and places four ground loot items around the human spawn; `_weapons.gsc` no longer raises on missing class
  loadout fields during pickup weapon changes. (`scripts/overlay319/maps/mp/gametypes/_r1xo_dmz319.gsc`,
  `scripts/overlay319/maps/mp/gametypes/_weapons.gsc`, `src/codol/script/codol_script_dmz.c`, `src/sv_snapshot.c`,
  `src/codol/r319/codol_319_entities.c`)
- Changed (Map atmosphere): the 48 `maps/createart/*_art.gsc` wrappers are now independently authored
  `AGPL-3.0-or-later` scripts around the observed 3.19 PvP fog/vision values, sharing a small `_r1xo_fog.gsc` prelude
  instead of the imported Ember Forge copies. Behavior is unchanged. (`scripts/overlay319/maps/createart/`)
- Fixed (Map atmosphere): restored the 3.19 `maps/createart/*_art.gsc` fog/vision scripts and the per-map
  `maps/createfx/*_fx::main()` ambient FX calls for the server-owned MP map entries. The script loader now
  lets a missing `.gsx` probe fall through to the overlay `.gsc` instead of returning the empty `createart`
  stub; `setExpFog` accepts Build 1649370's 10/17-argument forms, appends the three sky parameters (11- and
  20-token payloads) and allows reversed sun-fade pairs. Terminal's published CS9 now carries
  `0.460938 44.5397 86.3625` sky tokens. Nuked's real art script replaces the old empty stub.
  (`scripts/overlay319/maps/createart/`, `scripts/overlay319/maps/mp/mp_*.gsc`, `src/cscr_parser.cpp`,
  `src/codol/script/codol_script_world.c`, `src/codol/assets/codol_sv_assets.c`)
- Fixed (Killcam): removed the GSC-created final/round-winning-killcam title label, cyan top line, white timer
  box and countdown timer from `_killcam.gsc`; the client's own killcam HUD is left untouched.
  (`scripts/overlay319/maps/mp/gametypes/_killcam.gsc`)

- Fixed (Logging): `debug_qconsole.log` now rotates its own previous session instead of renaming the main
  `qconsole.log` and overwriting its backup; headless stdout and `qconsole.log` share the same severity
  classification so the same server line reports the same `ERROR` / `WARN ` / `OK   ` / `INFO ` level in both.
  Built, not yet run on a server. (`src/common_logprint.c`, `src/win32/win_syscon.c`)
- Changed (Logging): Colour stripping, severity classification and structured line formatting moved into the
  portable `common_logfmt` module used by both `qconsole.log` and headless stdout, with a standalone C test run by
  `tools/logging_rig.py`. (`src/common_logfmt.c`, `src/common_logfmt.h`, `tests/test_logfmt.c`)

## 0.8.0 - 2026-12-17

- Added & Fixed (Dive-to-Prone & Stance Hitboxes): Implemented 3.19 third-person Dive-to-Prone animations
  (`pb_dive_prone` / `pb_dive_prone_land`), bridged first-person weapon DTP timing, and fixed mid-dive sprint/stand
  oscillation. Fixed server-side `eFlags` bit mismatches (firing, turret mount, and mantle) that previously zeroed
  upper-body bone controllers and tore down player weapon DObjs on every shot, restored missing jump/land/stance/ladder
  third-person animation events, aligned server mantle poses (`fastmantle`) and ADS torso conditions (`weapon_position`),
  and fixed zero-hull player animation bounds so hitboxes match visible player models across stand, crouch, ADS, jump,
  mantle, and dive-to-prone.
- Fixed (Killstreaks & AI): Completed a full multiplayer killstreak audit and rework covering EMP, UAV, Tactical Nuke,
  helicopter flares, Predator missile, Sentry Gun, RC-XD, Care Package / Airdrop, Airstrike, Harrier, AC-130, Mortar,
  SR-71, and special streaks (fixing crashes, laptop cancel/weapon lockouts, FFA/spectator/post-game edge cases,
  off-map UAV fly-in, and killcam explosion weapon remaps). Fixed Sentry Gun turret offsets with chest/eye LOS
  fallback, and fixed Attack Dogs animtree clip registration (`dogs_mp_pro`), continuous walk animations, and
  owner/teammate immunity.
- Added & Fixed (Networking & Delta Snapshots): Wired 3.19 delta snapshots for entities, clients, and glass (cutting
  18-player snapshot bandwidth and packet loss), fixed float-delta bit alignment resolving glass snapshot crashes,
  preserved out-of-BSP sky entities during killcams, refreshed per-client scoreboard state on reconnect, and gated hot
  release log spam.
- Fixed (Weapons, Equipment & Pickups): Preserved and reserved composed alt-fire weapon slots across multi-match
  rotations (matching `r1xo-client` `0.8.0`), fixed stuck Semtex and throwing/ballistic knife entity attachment plus
  ballistic knife retrieval, fixed post-respawn weapon raise behavior, wired dropped-weapon `cursorHint` pickup icons
  and per-equipment pickup hints, and fixed gametype hintstring configstring ordering.
- Added & Fixed (3.19 Parity & Bots): Landed 3.19 Parity Wave 1 (weapon penetration types, attachment enum overrides,
  ADS transition rates, ability modifiers, third-person akimbo, DynEnt brush bounds, and `ET_PLANE`). Expanded default
  multiplayer capacity to 18 slots, fixed spectator class-pick spawns in full bot lobbies, added endgame HUD guards,
  bounded bot waypoint radius scans to prevent stalls, and added the warm private-match `PROFILE=worker` server build
  with boot timing diagnostics.
- Added & Changed (Audio, Scripts & Packaging): Added clean-room AGPL multiplayer audio, event, battlechatter, and
  equipment script overlays; fixed `developer 1` boot warnings; renamed debug symbol archives to
  `r1xo-symbols-server-<version>.zip`; aligned localization staging to `r1xo-english.txt`; and updated `NOTICE.md`.

## 0.7.4 - 2026-12-13

- Packaging & CI: Server releases (`r1xo-server-<version>.zip`, debug symbols, and `SHA256SUMS.txt`) are now built,
  tested, and published reproducibly by GitHub Actions on `v*` tags (`codoMP_319.exe` Release + `codoMP_319_debug.exe`,
  Linux/Windows 32-bit `PM_Weapon` differential and `oracle_319` snapshot suites, SHA-256-verified
  `r1xo_svr_scripts.iwd`, and `CHANGELOG.md`, with stray local `data/rawfiles/` excluded). (`.github/workflows/build.yml`)
- Version alignment release matching `r1xo-client` `0.7.4` and `r1xo-launcher` `0.7.4`.

## 0.7.3 - 2026-12-10

- Fixed (3.19): Non-prefix Legendary alternate-fire weapons (Justice, Chaos, Providence, Destiny) now reserve their
  `szAltWeaponName` slot via `DEF319_OFF_ALT_WEAPON_INDEX` so alt-mode switching works instead of leaving the player
  weaponless; `mp/coWeapItemsWEA.csv` parsing now caps attachment triples at column 55 and preserves all non-camo
  default parts (fixing Destroyer's missing scope/magazine, special AK-47 parts, and Destiny/Tesla Electric Eel
  disconnects), and dual-wield akimbo flag bit `2` is set on spawn for Judgement SMGs.
  (`src/codol/snapshot/codol_319_csmap.c`, `src/codol/snapshot/codol_qa_inventory.c`,
  `src/codol/assets/v461/v461_attach.c`, `src/codol/weapon/codol_sv_weapons.c`)
- Fixed (3.19): Flash Traps and Concussion Betties now spawn with their real 3.19 models (`weapon_flash_trap` /
  `projectile_concussion_betty_grenade`), planted orientation, and `misc/claymore_laser` FX instead of falling back
  to `com_plasticcase_friendly` due to IW3 `getarraykeys()` reverse iteration in `foreach`; fixed the same
  `pickMountedModel` reverse-iteration bug in `_portable_radar.gsc`, `_field_gear.gsc`, and `_disposal_robot.gsc`,
  and fixed `doDamage()` argument order in `_tactical_traps.gsc` / `_field_gear.gsc`.
- Fixed (3.19): Picked-up offhand equipment now replenishes clip ammo before stock in `_pickup.gsc` so reclaimed
  traps/equipment can be thrown again; wired 3.19 `cursorHintString` (playerState field `80`, `V461_CAT_HNT`) so
  equipment pickup prompts display their real hintstring instead of slot `0` ("Press F to breach").
- Fixed (3.19): Wired throwback grenade playerState netfields (`57`, `117`, `118`) and `PM_Weapon` throwback
  handling so live frag grenades can be thrown back, and added walk-over pickup reclamation in `_weapons.gsc` for
  thrown throwing knives and throwing axes.
- Fixed (3.19): Added `createLoopEffect()` and `createOneshotEffect()` to `common_scripts/utility.gsc` for
  `mp_shipment_long`.

## 0.7.2 - 2026-12-10

- Fixed (3.19): Stowed back weapons using an offset model (`weapon_stow_mid` / `tag_stow_back_mid_attach`) are now
  properly detached on weapon switch and respawn, eliminating `already attached to tag` script runtime errors in
  `_weapons.gsc`. (`scripts/overlay319/maps/mp/gametypes/_weapons.gsc`)

## 0.7.1 - 2026-12-10

- Fixed (3.19): CaC attachments now carry over in-game natively via 3.19's `mp/coWeapItems*.csv` StringTables
  (including underbarrel `sho_*` Masterkey shotguns / `gre_*` grenade launchers, default iron sights on Type 95/97
  variants such as `type95techmurder_mp`, and server-side FMJ penetration + composed 6-point damage/range curves).
  Expanded per-client native composition cache to 32 slots to eliminate human bridge CPU spikes.
  (`src/codol/assets/v461/v461_attach.{h,c}`, `src/codol/snapshot/codol_qa_inventory.c`,
  `src/codol/snapshot/codol_319_csmap.{h,c}`, `src/codol/stats/codol_qa_loadout.{h,c}`,
  `src/codol/script/codol_script_profile_loadout.{h,c}`, `src/codol/assets/codol_asset_registry.c`,
  `src/codol/weapon/codol_weapon_native.h`, `src/g_active.cpp`)

- Fixed (3.19): Marathon (`specialty_marathon`, ability 48) now grants unlimited sprint, matching retail 3.19
  `0x412E60` / `0x414560`. (`src/codol/player/codol_sprint_state.{h,c}`, `src/codol/player/codol_pmove_c1.c`)

- Fixed (3.19): Nova Gas (`tabun_gas_mp`) now emits `weapon/grenade/fx_gas_nova_mp` smoke and deals gas damage via a
  level-owned detonation thread; Flashbangs (`_flashgrenades.gsc`, including `flash_grenade_koa_mk3_mp`) now unpack
  the `origin` parameter on `waittill("flashbang")` so self-flash and player-flash work without script errors.
  (`scripts/overlay319/maps/mp/equipment/_tabun.gsc`, `scripts/overlay319/maps/mp/_flashgrenades.gsc`,
  `src/codol/script/codol_script_profile_loadout.c`)

- Fixed (3.19): Suicide-by-grenade killfeed icon now maps `MOD_SUICIDE` cleanly (retail 3.19 inserts both `MOD_DOGBITE`
  and `MOD_SPECIAL_ATTACK` after `MOD_GAS`, so `mod >= 11` shifts by `+2`). (`src/sv_snapshot.c`)

- Fixed (3.19): Respawning after death no longer swaps briefly to the previous life's secondary/alt weapon from
  in-flight pre-death usercmds (gated to human clients with a 1500 ms fallback so bots keep switching weapons freely),
  and underbarrel alt-fire slots reserve `parent + 1` with reserve ammo seeded in `pm319`.
  (`src/codol/r319/codol_319_pmweapon_bridge.c`, `src/codol/r319/pmweapon/pm319_defs.c`)

- Fixed (3.19): Sentry guns in TDM/FFA no longer fail `sentry_setPlaced()` with `material "waypoint_defend" not
  precached`, restoring automatic target acquisition and firing; Killhouse (`mp_killhouse_sh`) and other non-square
  minimaps now default `scr_RequiredMapAspectratio` to `1.0` in `_compass.gsc` so player arrows align with the map
  bounds. (`scripts/overlay319/maps/mp/_entityheadicons.gsc`, `scripts/overlay319/maps/mp/_compass.gsc`)

- Fixed 3.19 reload block flag in `pm319_check_for_reload`: now checks `ps->pm_flags & 0x80000` (matching retail
  `0x425040`) instead of `ps->other_flags & 0x80000`. Verified in `test_codol_319_pmweapon_diff` (scenario `27`);
  not yet observed live in a 3.19 client. (`src/codol/r319/pmweapon/pm319_reload.c`,
  `tests/test_codol_319_pmweapon_diff.c`)

## 0.7.0 - 2026-12-09

- Added missing 3.19 MP level scripts and minimaps for Summit (`mp_mountain`) and 13 other shipped MP maps
  (`mp_rust_long`, `mp_shipment_long`, `mp_ambush_sh`, `mp_firingrange`, `mp_mideast`, `mp_cha_quad`, `mp_dr_box`,
  `mp_dr_cistern`, `mp_bridge`, `mp_abandon_sh_mk`, `mp_seatown`, `mp_terminal_cls`, `mp_subbase_sh`) so
  `maps/mp/_compass::setupMiniMap`, `VisionSetNaked`, and `maps/mp/<map>_fx::main` run on load.
  (`scripts/overlay319/maps/mp/mp_*.gsc`)

- Completed Zarena `za_coliseum` support, fixed the Zarena elite cap, and added 57 missing Coop campaign aitypes:
  added `maps/mp/za_coliseum.gsc`, per-map model/FX/boss guards across Zarena scripts/aitypes, skipped
  `mp/zombiemode.csv` lookup in Zarena `_zombiemode_utility::set_zombie_var`, bumped `CODOL_HOST_SPECIALS` from 32 to
  128 in `codol_script_host.c` so all 60 `ol_island_waves.gsc` `beachspecial()` rows load cleanly, and generated all
  57 missing per-class Coop campaign `aitype/*.gsc` modules. (`src/codol/script/codol_script_host.c`,
  `scripts/overlay319/zarena/`, `scripts/overlay319/coop/aitype/`)

- Polished 3.19 MP killstreaks, match ceremonies, and tactical equipment: added `normalizeKillstreakRef()` (`*_mp` /
  `*_pro` / `*_pro_mp` resolution covering 45/49 3.19 catalogue rows), fixed `super_katana`/`sparrow`/`disposal_robot`
  and empty `updateMoveSpeedScale`, added `_winners_circle.gsc` (`sf_top3players` with integer weapon indices, 3D
  podium staging, WASD emotes), styled Jan 2021 pre-killcam outcome HUD, final killcam header, and match-start timer,
  wired `equipmentFamily()` across skinned variants, and re-engineered 4 tactical gadget modules (`_portable_radar`,
  `_decoy`, `_tactical_traps`, `_field_gear`). (`scripts/overlay319/maps/mp/`)

- Fixed 3.19 alt-firing parity across `pmweapon`, bridge, and snapshot wire encoding: `fireType == 7` linked-slot
  checks and ammo transfers now read `offhandSlots[0]`/`[2]` instead of `offHandIndex`/`weapon2`; secondary trigger
  mode 2 (`weapFlags & 0x800000`) now matches retail `0x428690` (`ability 78 == 1.0f`) instead of checking melee-charge
  animations; composed alt-fire `clipIndex` values now translate via `CODOL_319ServerAltToClient` in snapshots;
  `prepare_pm319_cmds` translates `client_alt` requests before `pair_alt` / `BG_WeaponDefEnsure`; `alt319_of` and
  composed alt def loading read `DEF319_OFF_ALT_WEAPON_INDEX` before falling back to `"altfire<name>"`; plain
  alt-mode weapons paired to a composed parent (`weap319.weapon2 == ps->weapon`) are preserved in snapshot field 39;
  and `pm319_begin_weapon_change` uses an unsigned range check for overheat fire types. Verified in
  `test_codol_319_pmweapon_diff` (scenarios `24`–`26` + 10k fuzz); not yet observed live in a 3.19 client.
  (`src/codol/r319/pmweapon/pm319_fire.c`, `src/codol/r319/pmweapon/pm319_switch.c`,
  `src/codol/r319/pmweapon/pm319_defs.c`, `src/codol/r319/codol_319_pmweapon_bridge.c`,
  `src/codol/r319/codol_319_snapshot.c`, `src/codol/snapshot/codol_qa_playerstate.c`,
  `tests/test_codol_319_pmweapon_diff.c`)

- Fixed 3.19 weapon firing and hold-breath parity: linked/combo weapons now respect the retail `3081` gate instead
  of blocking shots unconditionally, and firing during an offhand action checks the active offhand weapon class
  before canceling hold-breath. Verified in `test_codol_319_pmweapon_diff`; not yet observed live in a 3.19 client.
  (`src/codol/r319/pmweapon/pm319_fire.c`)

- Structured `qconsole.log` and rich-text headless Win32 console output: `Com_PrintLogfile` now writes a session header
  (`Release` / `Debug`, timestamp, PID), coalesces partial `Com_Printf` chunks, strips Quake `^0`–`^9` color codes, and
  emits plain-text `[HH:MM:SS.mmm] [LEVEL] [server]` lines; `win_syscon.c` enables UTF-8 and 24-bit ANSI/VT styling
  (Amber `#f59e0b` for Release, Red `#ef4444` for Debug) on interactive Windows terminals while staying plain text when
  piped or redirected. (`src/common_logprint.c`, `src/win32/win_syscon.c`)

- Fixed a startup crash (`BG_IndexForString: unknown token 'adsturret': (mp/playeranim.script, line 85)`) when
  `<GameDir>\client_shipRetail\chinese\` contains stale, stub, or non-3.19 loose `.ff` files that shadowed the
  patched 3.19 IIPS archives: `V461_OpenZone` now prefers IIPS for base zones and falls back to IIPS whenever a loose
  file fails to open or is not v461, `map_zone_source_319` validates the v461 fastfile header before choosing a loose
  `.ff`, and `read_319_raw_or_zone` falls back to the mounted startup v461 zone so `mp/playeranim.script` is always
  stripped. Verified on `mp_nuked` (`codoMP_319_debug.exe`) with poisoned non-v461/0-byte files in `codol_319ZonePath`.
  (`src/codol/assets/v461/v461_ncs.c`, `src/codol/assets/codol_asset_commands.c`, `src/db_load.cpp`)

## 0.6.2 - 2026-12-09

- Server-side `mod.ff` mounting and FastDL/usermap fixes: added `codol_modPath` and `CODOL_ResolveModFastFile()` to
  mount `<mod>/mod.ff` (or `zone/mod.ff`, including unsigned `IWffu100` zones) above stock IIPS and map zones in
  `CODOL_LoadMapArchivesEx` and apply mod NetConstStrings in `V461_NcsBuild`; fixed `sv_main.c` `r1_usermap`
  advertisement to split semicolon-separated `codol_usermapsPath` roots; wired `codol_modPath` into `start-server.ps1`
  and `start-server.sh` and wrote `sv_wwwBaseURL` into `codomp319.cfg` in `start-server.sh` so `//` is not truncated as
  a command comment. (`src/codol/assets/codol_assets.h`, `src/codol/assets/codol_asset_commands.c`,
  `src/codol/assets/v461/v461_ncs.{h,c}`, `src/sv_main.c`, `start-server.ps1`, `start-server.sh`)

- Simplified server startup scripts: `start-server.ps1` now includes debug mode (`-Debug`, `-Build`, `-Production`,
  `-StrictAsserts`, `-StrictSpec`, `-NoWait`, `-Trace move,verbose,net,weapon,entities,all`) with isolated
  `data\home\debug-<port>` homes and automatic crash symbolization, and both `start-server.ps1` and `start-server.sh`
  drop legacy/unused flags (`-Mode zm`, `-OldKeys`, `-First319`, `-LegacyAssetOrder`, `home-template` migration, and
  `r1-mod.ini` fallbacks). Removed redundant wrappers (`start_28962_319.bat`, `START-PRIVATE.cmd`, repo-root `host.sh`,
  and `tools/START-DEBUG-SERVER.ps1`) and pointed portable `r1xo.ini` at `..\server\start-server.ps1`.
  (`start-server.ps1`, `start-server.sh`, `tools/portable/host.cmd`, `tools/portable/r1xo.ini`,
  `tools/stage-portable.ps1`, `tools/stage-dropin.ps1`, `tools/BUILD-CODOL-DEBUG.ps1`)

## 0.6.1 - 2026-12-09

- Removed the disabled legacy IW4OL auto-updater (`sec_update`), in-game update proxy (`IW4OL_UPDATE`), and residual
  `iw4ol`/`sh1x` branding strings while keeping CoDOL stats uploads and 3.19 weapon state intact. (`makefile`,
  `src/sv_main.c`, `src/sv_client.c`, `src/httpftp.c`, `src/zlib/zlib_utils.c`)

- Simplified `README.md` with direct links to the online host documentation. (`README.md`)

## 0.6.0 - 2026-12-09

- GSC VM modding builtins (Batch 1 & Batch 2): adds `getFunction`, `onPlayerSay`, player identity, `int64` helpers,
  sandboxed File/Storage KV APIs, and Bot `usercmd` control for custom server mods. (`src/codol/script/`)

- Zero-config 3.19 startup and graceful shutdown: bakes 3.19 defaults, auto-resolves `game_dir`, retires
  `home-template`, adds clean Ctrl+C/SIGTERM shutdown with timescale reset, and generates a clean `server.cfg`.
  (`start-server.ps1`, `start-server.sh`, `src/common.c`, `src/win32/sys_win32_crash.c`,
  `src/codol/script/codol_script_slowmotion.c`)

- Private match bot cap aligned to 17: raises `scr_codol_bots` maximum from 16 to 17 to match the client room-options
  cap in 18-slot rooms. (`scripts/overlay319/maps/mp/gametypes/_codol_bots.gsc`)

- Server identity cleanup (`sh1x` -> `r1xo`): renames the `_sh1x` serverinfo cvar to `_r1xo`, `sh1x_status` RCON
  command/output to `r1xo_status`, `sh1x_rc*` vehicle cvars to `r1xo_rc*`, `SH1X_SL_TRACE_FREE` to
  `R1XO_SL_TRACE_FREE`, and `sh1x load watchdog` diagnostics to `r1xo load watchdog`. External RCON callers polling
  `sh1x_status` must switch to `r1xo_status`. (`src/common.c`, `src/codol/assets/codol_asset_commands.c`,
  `src/codol/net/codol_match_status.c`, `src/codol/vehicle/codol_vehicle_r1xo_policy.cpp`, `src/sys_main.c`)

## 0.2.0 - 2026-12-05

- The server reads mounted 3.19 StringTable cells the way the client does: a
  pooled reference resolves from the archive block string without rejecting
  the table when the separate hash word differs. The `coop_survival_*` wave
  tables now load from their session zones, so the loose `319ref` CSVs are no
  longer needed. (`src/codol/assets/codol_asset_registry.c`)

- Coop maps no longer fail when a model's material cannot be resolved: the
  server gives the material slot a named stub and keeps the map running; the
  client still draws its own material. Fixes `weapon_minigun` on
  `coop_survival_mp_cross_fire` and `_overgrown`.
  (`src/codol/assets/codol_asset_registry.c`)

- Coop maps no longer abort at `_tweakables.gsc:332` with `cannot cast
  undefined to bool`: the coop gametype init now defines `level.ps3`,
  `level.xenon` and `level.console` the IW5 `_globallogic` way.
  (`scripts/overlay319/coop/maps/mp/gametypes/_coopmode.gsc`)

- `g_gametype survival` now loads the coop rules script instead of looking for
  the nonexistent `maps/mp/gametypes/survival` and falling back. The public
  dvar stays `survival` for matchmaking; `_coopmode::levelMain` starts the wave
  loop from `codol_sessionMap`. (`src/scr_vm_main.c`)

- The server runs from the 3.19.26.22 installation alone: startup zones, map zones, streamed
  models, archive keys, configstrings and tables all come from the host's IIPS set and program.
  The 1.1.1.13 `base/main` archives are gone; `mp_killhouse_sh`, `mp_nuked` and `mp_raid` pass
  spec QA with them absent (214-217 model lookups, 0 misses). (`codol_sv_xmodel.c`,
  `stage-*.ps1`)

- The package ships only runtime-necessary files: `319ref` (two curated tables), the GSC
  baseline, the home template and the launchers. The 1,111-file 3.19 table dump and the debug
  `overlays` are no longer packaged; the dump lives outside the distribution. (`stage-*.ps1`,
  `EXCEPTIONS.md`)

- Fixed `getentarray` for spawn keys outside `ent_fields` (`script_noteworthy`): the asm fallback
  passed a string index as the parameter number, so `mp_raid`'s `_explosive_barrels.gsc` aborted
  with `parameter 9961 does not exist`. (`src/asmsource/_g_spawn_mp.asm`)

- Fixed the server matchdata record size for the 3.19 definition (0x18000 instead of 0xf800),
  removing the `_matchdata` script errors. (`codol_matchdata_server.h`)

- POSIX launchers ship with the server: `start-server.sh`, `host.sh` and `stop.sh`, executable
  in the zip, for Wine hosts. `start-server.sh` no longer advertises the unsupported ZM mode.
  (`tools/portable/*.sh`, `zip_folder.py`, `.gitattributes`)

- Source-build tooling for 1.1.1.13/QA data is removed (`tools/import-data.ps1`,
  `tools/codol_build_compat_pack.ps1`, `tools/codol_patch_scripts.ps1`). The release package
  ships the mandatory GSC baseline; deriving it from 3.19 assets alone is still an open port.

- ZM (`-Mode zm`) is reserved: the ZM constant-configstring set is not shipped, so the mode stops
  at inherited configstrings. README and launcher help say so.

## 0.1.0 - 2026-12-05

- First unified `r1xo-client` / `r1xo-server` release, published as **v0.1.0 (beta 1)**; both
  repositories carry the same `v0.1.0` tag.

- `gamedate` now reports the server build date (`2026-12-05`) instead of the CoD4x constant
  `Feb 12 2009`, and the server-only script pack is `r1xo_svr_scripts.iwd` (an existing
  `sh1x_svr_scripts.iwd` is migrated on server start). Verified from a live `mp_nuked` log:
  `gamedate: 2026-12-05` and `r1xo_svr_scripts.iwd (1355 files)`. (`src/asmsource/_g_main_mp.asm`,
  `src/g_sv_main.c`, `start-server.ps1`, `start-server.sh`, `tools/unify-data.ps1`)

- Portable/drop-in packaging follows the renamed client: `play.cmd` and `first_run.py` start and
  validate `client\r1xo.exe`, read `client\r1xo.ini` (`game_dir`; legacy `r1-mod.ini` /
  `game_dir_319` still accepted), and the stagers copy `r1xo.exe`, `r1xo.dll`, `r1-version.dll`
  and the `r1xo.ini` template. `start-server.ps1` finds the launcher through `r1xo.dll` /
  `r1xo.ini` with a legacy fallback, so `play.cmd` no longer stops at
  "client/r1-mod.exe is missing".

- POSIX launcher on Wine: `start-server.sh` selects `bin/codoMP_319.exe` when no native binary
  exists, launches it with `wine` and `CODOL_HEADLESS=1`, converts every argument and
  `codomp319.cfg` path to Wine's `Z:` form, and defaults `WINEDEBUG=-all` /
  `WINEDLLOVERRIDES=mscoree,mshtml=`. A native `bin/codoMP_319` keeps the old path. Verified
  end-to-end under Wine 11.23 WoW64: 9 startup zones, Common Initialization, `mp_nuked` collision
  installed, no console window. (`start-server.sh`, `README.md`)

- Headless console mode (`CODOL_HEADLESS=1`): no Win32 console window or message pump,
  `Com_Printf` output on stdout, console commands drained from a stdin reader thread (pipe, file or
  console) and fatal/startup paths writing to stderr or the log instead of opening a blocking
  MessageBox. Without the variable the normal console window is unchanged. Verified on Windows and
  Wine 11.23 WoW64: 5 IIPS startup zones mounted, Common Initialization reached, `status`/`quit`
  processed from a stdin pipe and exit 0 with no window. (`src/win32/sys_win32.c`, `sys_win32.h`,
  `win_syscon.c`, `README.md`)

- The server refuses to start without a Call of Duty: Online 3.19.26.22 installation.
  `CODOL_LoadStartupArchives` checks `codol_319IipsPath` for `codoMP_client_shipRetail.exe` or
  `IIPS/IFS2.dll` and exits with a fatal error naming `-GameDir` when neither is present, even with the
  1.1.1.13 compatibility zones and scripts staged: that pack supplements a 3.19 install and is never a
  substitute for one. The `fs_basepath/C1.exe` key fallback was removed; keys come from
  `codol_clientExe` (the 3.19 client program) or `fs_basepath/c1_keys.bin`. Verified under Wine 11.23
  WoW64: a C1-only tree exits at startup, and the same tree with `codol_319IipsPath` set mounts the 3.19
  IIPS startup zones and reaches Common Initialization. (`src/codol/assets/codol_asset_commands.c`,
  `src/codol/assets/codol_client_crypto.c`, `src/filesystem.c`)

- Archive keys no longer require a separate `c1_keys.bin` or a 1.1.1.13 install. Every 3.19.26.22
  `codoMP_client_shipRetail.exe` carries the same two key blocks as `C1.exe` — the packed retail
  program (7.5 MB) and the unpacked image both hold them at other file offsets — and the server
  already located them by SHA-256. `start-server.ps1` dropped its `>9 MB` unpacked-only gate and now
  passes the hoster's own 3.19 program as `codol_clientExe`; `CODOL_ResolveKeySource` verifies that
  path and falls back to `c1_keys.bin` instead of failing the startup mount on
  a stale one. The new `tools/codol_export_c1_keys.py` writes a byte-identical 1447-byte key file from
  any carrier (`C1.exe`, packed or unpacked 3.19 program, an existing `c1_keys.bin`), `import-data.ps1`
  uses it when the 1.1.1.13 folder has no key file, `first_run.py` regenerates a missing
  `server\data\base\c1_keys.bin` from the configured game folder, and `stage-dropin.ps1` /
  `stage-portable.ps1` no longer ship the key file at all. Verified: both local 3.19 programs yield the
  same 24-byte IWD key as `data\base\c1_keys.bin` (release harness), the exporter writes a byte-identical
  1447-byte file from all three carriers, `start-server.ps1 -DryRun` now passes the packed 7.5 MB program
  as `codol_clientExe`, and `BUILD-CODOL.ps1 -ObjectsOnly` builds the changed files without warnings.
  (`start-server.ps1`, `tools/codol_export_c1_keys.py`, `tools/import-data.ps1`,
  `tools/portable/first_run.py`, `tools/stage-dropin.ps1`, `tools/stage-portable.ps1`,
  `src/codol/assets/codol_iwd_crypto.c`, `src/codol/assets/codol_asset_commands.c`,
  `src/codol/assets/v461/v461_ncs.c`, `src/filesystem.c`)

- Source builds no longer require `-R1Mod` or `-StateDir`: `tools\import-data.ps1` makes both optional
  (the r1dbg overlay, 3.19 Atlas rawfiles/models and player-state migration are skipped when absent, a
  login key is generated), and the compatibility pack now carries `home-template\` (script IWD, bot names,
  anim trees, rawfiles), so `-GameDir <3.19> -CompatPack r1xo_c1_compat.zip` is a complete import.
  Verified: a direct `-Client1113` build and a `-Data` build both produce 1,517 identical data entries,
  including the 75 home-template files. (`tools/import-data.ps1`, `tools/codol_build_compat_pack.ps1`)

- POSIX launchers: `start-server.sh` mirrors `start-server.ps1` (same defaults, preflight, config and
  argument list; absolute POSIX paths, foreground by default, `-Background`, `-DryRun`, `-PrepareOnly`), and
  `host.sh` is the wrapper. The Windows binary runs under Wine; a native Linux build is not required.
  (`start-server.sh`, `host.sh`, `README.md`)

- A 1.1.1.13 install is no longer required to build or run the server. `tools\codol_build_compat_pack.ps1`
  writes `r1xo_c1_compat.zip` — that client's base zones, `iw_model_*.iwd` archives, GSC baseline and the
  `319raw` rawfile fallback, with no key material — and
  `tools\import-data.ps1 -CompatPack <zip>` expands it, so only the 3.19.26.22 install and an r1xo
  checkout are game inputs. `-Client1113`/`-Scripts1113` remain for the one-time pack build, which is a
  single command (`tools\codol_build_compat_pack.ps1 -Client1113 <1.1.1.13> -Scripts <codol_rawfiles>`)
  and needs no `data\`; `-Data` rebuilds from an already imported tree, and every packed zone is checked
  for the 1.1.1.13 header (magic `IWff0100`/`IWffu100`, fastfile version 334) before it is written.
  `PROVENANCE.txt` in the pack records that check, per-zone and per-IWD SHA-256, the script tree's collation
  roots and one digest over all 1,400 script files. Verified: the pack built from the staged `data\` extracts
  to 1,420 byte-identical data files (13 zones, 7 model/config archives, 1,400 scripts) plus `PROVENANCE.txt`,
  the zone and script digests recompute independently, and a direct `-Client1113`/`-Scripts` build and a
  `-Data` build carry the same 1,420 data entries. (`tools/codol_build_compat_pack.ps1`, `tools/codol_patch_scripts.ps1`,
  `tools/import-data.ps1`,
  `tools/stage-dropin.ps1`, `tools/stage-portable.ps1`, `README.md`, `tools/portable/EXCEPTIONS.md`)

- IIPS-only startup now works. `codol_319RawPath` / `codol_319RawFiles` were never registered as cvars
  (so the config's `set` lines were no-ops) and `codol_clientExe` was registered `CVAR_INIT` (so the
  command line's `+set` was answered "write protected"); all three are registered writable, the config
  carries `maps/mp/gametypes/` in the rawfile list, `{RAW}` falls back to `data\319raw` when there is no
  `data\rawfiles`, and both stagers ship `data\319raw`. Measured with the 1.1.1.13 zone folder **and**
  `c1_keys.bin` hidden, debug server, `mp_nuked`/war: 5 IIPS startup zones mount, the 3.19 program supplies
  the archive keys, `info/mp_lochit_dmgtable` and `maps/mp/gametypes/_gametypes.txt` load from `319raw`,
  map init completes and bots run with zero rawfile errors. The 19 per-gametype `.txt` files were dumped
  into `data\319raw\maps\mp\gametypes\` with `codol_dumprawfile` (a zones-present run, once). The three C1
  weapon spellings are not in 3.19 at all (`barrett_mp`, `coltanaconda_mp`, `fal_mp` resolve with status 0);
  3.19 defines `as50_mp`, `magnumncm_mp` and `ff58_mp`, already published through the shared attachment
  table, so the 51-definition window loses nothing. Only the four `patch_*` zones are skipped. (`src/filesystem.c`, `config/codomp319.*.cfg.in`,
  `start-server.ps1`, `tools/stage-dropin.ps1`, `tools/stage-portable.ps1`)

- Legacy product strings are gone from the server: the start-up banner, the Source-query game field and the web
  admin no longer print "Closed Alpha Server", "Call of Duty 4" or "CoD4 X"; `gamename` is
  `Call of Duty Online 3.19.26.22` everywhere (`src/asmsource/_g_main_mp.asm`, `src/sys_cod4defs.h`,
  `src/g_sv_main.c`, `src/sv_main.c`, `src/webadmin.c`).

- The bundled CoD4x plugin sources and the `make plugins` target were removed; the server no longer ships or
  supports third-party plugins (`plugins/`, `makefile`).

- New GSC builtin `strICmp( a, b )`: case-insensitive string compare returning
  the `Q_stricmp` order (0 when equal, negative/positive otherwise), the
  IW4x/Plutonium helper. Registered with the other string builtins and
  documented in the `codol_script_strings.c` header
  (`src/codol/script/codol_script_strings.c`, `src/scr_vm_main.c`).

- A map change (`map <name>` in the console, a rotation, or any `SV_SpawnServer` path) no longer leaves
  a connected client on a black screen with no pause menu. The new gamestate was sent while C1 was
  still loading the map's zones; C1 does not consume a gamestate during its loader, and after the load
  it sends only `gamestateupdate`, so the stale-serverId resend never ran. The post-load resend used to
  be gated to the QA DTLS probe; it now runs for every CoDOL client still on the old serverId, once
  per load, and `codol_qaResendGamestate` (default 1) is its kill switch. Reproduced in the
  `private-28971` map-change log (`CS_PRIMED` after `gamestateupdate 6`) and the `zm-28969` debug log.
  (`src/sv_main.c`, `src/codol/net/codol_network.c`)

- Killstreak activation: `_killstreaks.gsc` called every handler with three arguments, but the UAV,
  airstrike and airdrop handlers declare one or two, so the retained VM refused each use with
  "function called with too many parameters" and the reward was not consumed. The dispatcher now
  passes the arguments each class declares — sentry and the helicopter family get
  `(lifeId, kID, streakName)`, airdrops `(lifeId, kID)`, everything else `(lifeId)` — and optional
  handler parameters default inside the handler as in retail-164. Verified on a hidden debug server
  with bots: `uav`, `sentry`, `airdrop throw`, `precision_airstrike locate` and `helicopter` all
  reached `ev=used` with no arity and no script errors.
  (`scripts/overlay319/maps/mp/killstreaks/_killstreaks.gsc`)

- The 3.19 scoreboard now updates while it is open. Team scores, then each player's score, kills, deaths,
  assists and ping are pushed as they change instead of waiting for the client's two-second scoreboard
  request: team totals travel on the client's `C`/`D` commands, row scores on `E`, and the rest of each row
  on the existing board reply, re-sent when any field moves (200 ms coalesce). The QA configstring bridge
  used to drop `C`/`D` as unknown, so a 3.19 client never received the team header. Seen on `mp_nuked`
  with a 3.19.26.22 client, board held open: kills, deaths and ping moved without reopening it
  (`src/codol/snapshot/codol_qa_csmap.c`, `src/codol/assets/codol_sv_assets.c`,
  `src/codol/stats/codol_scoreboard_sender.c`, `src/sv_main.c`).
- Debug builds can push any raw server command with `codol_testcmd <all|clientnum> <text...>`, through the
  same reliable/QA-rewrite path as a game command; it is compiled out of release builds. Used to A/B the
  3.19 text server-command vocabulary (`C`/`D`/`E`/`b`) on a live client without a retail server
  (`src/sv_cmds.c`).

- 3.19 composed guns after a map change (found 2026-11-21: a CheyTac turned into a full-auto UMP45 on Skidrow after the same
  server process had run Mogadishu): a composed gun's number is the first composed slot (one past the client's last
  net-const weapon, which the map's level weapons move) plus its place in `composed319`, and the table, the per-gun slot
  cache in `CODOL_319WeaponForClient`, the announcement marks and the built 3.19 records (`defs319`) were all kept when
  that first slot changed, so a held gun's number named another gun's text. `CODOL_319ComposedFirst` now clears the table
  when the first slot changes (log: `3.19 composed weapons: first slot A -> B, table cleared`); the slot cache, the
  announcement marks of composed guns and the composed records follow `CODOL_319ComposedGeneration`. Built as
  `bin/codoMP_319_ks1.exe`, which also carries every killstreak change listed below (one shared tree).
- 3.19: the server also mounts `localized_common_mp` and `localized_common_gametype_mp`. They define the announcer and
  player voice aliases (`ab_1mc_use_moab`, `uk_1mc_enemy_uav`, ...); the sound-slot check took all of them for
  missing and dropped every announcer line. The Nuke countdown (`ui_mp_nukebomb_timer`) is now a local sound to each
  player (an entity sound at (0,0,0) never reached the client), and a team match shows `MP_FRIENDLY_TACTICAL_NUKE`
  to the caller's team (the 3.19 splash table has no text for `used_nuke`).
- Nuke (`scripts/overlay319/maps/mp/killstreaks/_nuke.gsc`, new): the game-over text used `MP_TACTICAL_NUKE`, a key the
  3.19 client does not have, so it printed the raw key. It now uses `KILLSTREAKS_TACTICAL_NUKE`, which 3.19 holds.
- Killstreaks (`scripts/overlay319/maps/mp/killstreaks`): the Nuke no longer raises a script error when it is granted
  (its d-pad material was never precached); the Attack Helicopter, Pavelow and Harrier no longer raise "Entity N is not
  locked on to anything" when they fire a missile (the target is set before the flight mode, as the lock state
  requires) and the Harrier no longer indexes `level.airPlane[-1]` when it leaves. `getKillstreakBaseRef` names the base
  of 3.19's variant rows (`uav_pro`, `dogs_mp_pro`, `helicopter_shark`, ...), which the 3.19 table has no column for.
  codoMP_319 can read 3.19's own `mp/coKillstreakStatsTable.csv` (`codol_319Tables`, set in the live `codomp319.cfg`):
  costs now match the client (Chopper Gunner 8, AC-130 12, Dogs 10, RC-XD 25) and the rows 23 and up carry 3.19's ids.
  Juggernaut, which 3.19 offers, is handled by the entry below.
- Juggernaut look on the 3.19 client: the client dresses a player from the operator and the worn-items mask, not from the entity model a script sets, so `CODOL_319CharacterLook` (sv_snapshot.c) now swaps the mask of a player whose model is `mp_fullbody_juggernaut_*`: per jacket / pants / hands / head-gear type the operator's own wargod piece (wargodjugg1, else s11wargod1, mr17wargod, mr18wargodhelmet1, esportsbundle_wargod) replaces the other items. Seen in killcam and by other players. Logs `3.19 juggernaut look: operator ...` once per change.
- AC-130 view on 3.19: the ps writer sent linkWeaponEnt (68) as none and no link flags / angles (154, 155, 156, 166, 164, 153, 165), so `playerLinkWeaponViewToDelta` left the view on the player. They are published from the captured links as the QA path does (codol_qa_playerstate.c, sv_snapshot.c).
- Known gap: the 3.19 snapshot sends no objectives, so crate / flag minimap icons (care package) do not show.
- Juggernaut (`killstreaks/_juggernaut.gsc`, new, structure from the Ghosts / Advanced Warfare `_juggernaut.gsc`; all four
  rows `juggernaut`, `_kingpin`, `_pro`, `_wargod` run it): the player gets 3.19's own description, "heavy armour, a
  light machine gun and a Desert Eagle": his weapons are replaced by `mg4juggernaut_mp` and `deserteagle_mp` (streak
  items on the d-pad stay), the body and arms become `mp_fullbody_juggernaut_wargod_{tf,sc}_s` / `viewhands_juggernaut_ally_wargod_{tf,sc}_s`
  (net-const models of the client's zones), health 500 (`scr_juggernaut_health`; 300 fell to 8 rifle bullets, 3.19 hits are about 50 before the perk), speed 80 % (`scr_juggernaut_speed`), and the
  `specialty_armorvest` perk, which `_damage.gsc` / `_perks.gsc` already treat as the Juggernaut (bullet damage x0.75, "hit
  Juggernaut" feedback). Death, team change or `lost_juggernaut` ends it. After the old weapons go the engine does not take
  `switchToWeapon` at once, so the machine gun is re-requested and then set with `setSpawnWeapon`, as `giveLoadout` does.
  Checked on the spare server with a bot; not yet seen from a 3.19 client. The Pro (melee only) and Kingpin variants are not
  told apart yet.
- Missile Drone (3.19's Hunter-Killer, `killstreaks/_missile_drone.gsc`, adapted from BO2's `_missile_drone.gsc`): thrown
  like a care-package marker, it climbs to the map's air height, looks for an enemy player, aircraft, sentry, RC-XD or
  dog in widening cones (measured on its horizontal heading) and dives on it; it is lost when line of sight breaks three
  checks in a row, or when the target dies. It needs the
  guided-missile fix below, so it registers only when the server sets `codol_missileSteering`.
- 3.19 held grenade-type rewards (care-package markers, the Missile Drone) no longer crash the server on the throw:
  the bridge passed `EV_PULLBACK_WEAPON`'s raw 3.19 weapon number on to the engine, whose `grenade_pullback` notify then
  read the name of a weapon that does not exist (`HandleClientEvent` now also drops an event naming no weapon). Pressing
  an action slot on a 3.19 server raises the reward's weapon from the script, since the 3.19 client gets no slot.
- 3.19 loadouts read the killstreaks from the class record the 3.19 class editor writes (weaponClasses[class number]) when the operator's own record names none, and a reward only 3.19 ships (Missile Drone, Juggernaut) keeps
  its own name instead of becoming an empty slot. Before, every streak slot read as none and nothing could be earned.
- Sidewinder-guided missiles steer (`src/codol/weapon/codol_guided_missile.cpp`): the weapon loaders copied a weapon's
  guidance type but not the two fields after it, so every guided weapon had a steering acceleration of 0 and an ignition
  delay of 0 (`maxSteeringAccel`, `projIgnitionDelay`: QA +0xa50 / +0xa54, C1 +0x8e4 / +0x8e8) and flew straight.
  The retained guided branch of `MissileTrajectory` cannot be used once they are set: it assumes a thrust phase
  (`timeToAccelerate` > 0) that no 3.19 homing weapon has, and bleeds the missile's speed (the drone climbed straight
  up and hovered). `G_FireRocket` now leaves such a missile on TR_LINEAR and `CODOL_GuidedMissileTrajectory` turns its
  velocity toward the target at `maxSteeringAccel` after the ignition delay, keeping the speed. Affects every
  guidance-1 weapon (Stinger, AT4, the SAM turret, Harrier and helicopter rockets, the Missile Drone). Built as
  `bin/codoMP_319_drone2.exe`.

- GSC: a preprocessor (`#define` with object- and function-like macros, `#undef`, `#if` / `#elif` / `#else` /
  `#endif` over C expressions, `#ifdef` / `#ifndef`, `#insert "header"`, `#error`), the ternary `cond ? a : b`
  (only the branch taken is evaluated), paths written with `/` (`common_scripts/utility::flag_set`),
  `replaceFunc( old, new )` / `restoreFunc` / `isFuncReplaced` (every call of
  a script function runs another one; VM opcode 0x8B), the builtins `typeOf`, `strFind`, `strStartsWith`,
  `strEndsWith`, `strTrim`, and the `r1xo\util` library of array and string helpers. Line numbers in errors stay the
  ones you wrote. Reference: `scripts/r1xo/README-gsc.md`; the lowering test covers the ternary, macro and `#if` cases.

## 2026.12.04

- The default `gamename` is now `Call of Duty Online 3.19.26.22`, replacing the IW4OL-era
  `Call of Duty Online Closed Alpha Server` (`src/g_sv_main.c`).
- The console window title is built at runtime from the same pieces as the start-up version line:
  `GAME_STRING`, `PLATFORM_STRING` (which carries `-debug` on the debug build) and `build N`, so the
  title bar and the console banner agree (`src/win32/win_syscon.c`).

- 3.19 IIPS zones and streamed models are now read in memory. `v461_ifs_cache.c` gained
  `V461_IfsReadZoneImage`, `V461_IfsReadModelImage` and `V461_IfsResolveZone`; the index cache
  (`_ifs_index.tsv`) is optional, so only `codol_319IipsPath` is required. `codol_fastfile.c` split
  `CODOL_OpenFastFileImage` out of the path opener, and the archive registry mounts
  `codol_zone_source_t` entries (`CODOL_Mount319ZoneSources` / `CODOL_ReplaceRuntimeZoneSources`).
  Start-up modules and map zones therefore read `ff_*.ifs` members and decode the IWff0100 container
  without extracting a `.ff`; streamed models decode `lf_*.ifs` members without writing
  `cache\models\`. The NCS, table, weapon and attachment readers now open through `V461_OpenZone`
  (same usermaps → loose → IIPS precedence), so no runtime path calls `V461_IfsEnsureZone` and
  `codol_319CachePath` is optional; only the explicit extraction helpers still write it.
  `CODOL_MapZoneExists` keeps `DB_FileExists(...,0)` correct for an IIPS-only install. Verified on
  an install with no `client_shipRetail`: 6 start-up zones and the 5-zone `mp_nuked` set mounted
  from IIPS with no cache writes, and the map spawn built 1,223 NCS weapons and published the
  weapon window from IIPS-only reads.
  (`src/codol/assets/v461/v461_ifs_cache.c`, `src/codol/assets/codol_fastfile.c`,
  `src/codol/assets/codol_asset_registry.c`, `src/codol/assets/codol_asset_commands.c`,
  `src/codol/assets/v461/v461_ncs.c`, `src/codol/assets/v461/v461_tables.c`,
  `src/codol/assets/v461/v461_weapon.c`, `src/codol/assets/v461/v461_attach.c`,
  `src/codol/assets/codol_sv_xmodel.c`, `src/xassets.c`, `docs/CODOL_PORT.md`)

## 2026.12.03

- Weapon dispatcher: 3.19's own `PM_Weapon` is now the default authority (`bg_weaponDispatch 0`);
  `bg_weaponDispatch 1` keeps the retained IW3 machine as a developer debug fallback only. The
  client-facing serverinfo key `codol_319NativeWeapons\1` is still published while 3.19 is
  authoritative, and it is sent at gamestate time: reload the map after changing the switch or the
  client predicts on the old contract. Engine-facing state translation now knows that 3.19 states
  26/27/28 are night vision (29/30 are reserved with no producer) and maps 31/32/33 to the engine's
  DTP phases; the hand-1/dual-wield bundle GSC, bots and snapshots read is published from the 3.19
  block. Debug cvars are `bg_weaponTraceAds`, `bg_weaponAnimEvents`, `bg_weaponDefPath`,
  `bg_weaponDumpDefs`; the old `codol_319*` names remain as one-release aliases.
- Script parity with the retail-164 native payload: added `tools/compare_native_scripts.py` and a per-path
  decision ledger in `docs/CODOL_PORT.md`. Live tree synced (the undeployed `_survival.gsc` and the newer
  `_coopmode.gsc` are now on the server).
- Nuke (`scripts/overlay319/maps/mp/killstreaks/_nuke.gsc`): a cancelled strike left `level.nukeIncoming`
  set for the rest of the match, so no later nuke could be called. `cleanupNukeState` now clears the strike's
  state on `nuke_cancelled`/`game_ended` and only for its own strike.
- UAV (`.../_uav.gsc`): free-for-all radar state of a departed player stayed in `level.activeUAVs`/
  `activeCounterUAVs`/`radarMode`; `onPlayerDisconnect` clears it. `finishUAVsAtGameEnd` retires aircraft,
  counters and the shared rig with the level; launch/rotate threads end on `game_ended`.
- Weapons (`.../gametypes/_weapons.gsc`): `buildWeaponData` skipped the mount check, so a stats row absent
  from the 3.19 mount (`onemanarmy_mp` first) raised `weaponInventoryType` on an unknown name and aborted
  `_dev::init` before the match. Unmounted rows are now skipped.
- Challenges: the mounted C1 `mp/allChallengesTable.csv` ends with `zm_*` rows, and
  `_missions::buildChallegeInfo` asserted every row starts `ch_`/`pr_`, aborting rank/challenge init on every
  MP map. `tools/import-data.ps1` now patches the copied `_missions.gsc` to skip rows the MP catalogue does
  not own (`TOTAL CHALLENGE REWARD XP: 251645` on `mp_raid`).
- Objective points: `scripts/r1xo/.../_r1xo_main.gsc` retires team objective HUD points at `game_ended` (164
  `_objpoints::retireAtGameEnd`) without changing the retail base file.
- `_gametypes.txt`: removed `combat` and `clanwars`, which name neither a live gametype script nor a mode the
  server can start.
- Survival actor spawners: map entities whose classname starts `actor_` and carry spawnflag 1 are now
  converted to `ET_ACTOR_SPAWNER` after aitype precache (`codol_actor_scripts.cpp:ConvertMapActorSpawners`).
  `coop_survival_mp_firingrange` reports 22 templates (was 0) and the wave loop runs; `_survival.gsc` moves
  a template by field assignment because `setOrigin` is player-only. Remaining survival blocker: no survival
  aitype/animscript species is loaded, so `spawnactor` still returns undefined.
- Deferred script fixes adopted: `_healthoverlay.gsc`/`_tweakables.gsc` now read `healthregenrate` (default
  100) and the float `healthregentime`; `_sr71.gsc` keeps the CHA satellite 45 s; `_explosive_barrels.gsc`
  seeds the engine health word so the first hit does not take the zero-health death branch.
- Survival/Zarena: reference trees staged untracked. Survival mounts with category `coop` (`fs_game coop`)
  and runs `_survival`, blocked by the session zone's actor entities being eType 0 rather than
  `ET_ACTOR_SPAWNER`. Zarena has no server category; `za_island` compiles against `mp` and fails
  `ol_island_waves.gsc:34`. Both blockers are recorded in the ledger.

## 2026.12.02

- Unified server data layout: `import-data.ps1` now stages `data\base\` (client_shipRetail, main minus media,
  `c1_keys.bin`), `data\scripts\`, pruned `data\zones-compat\` (`tools/portable/server-zones.txt`), `data\models\`
  (loose decoded, preferred) with on-demand `lf_*.ifs` cache in `data\cache\models\`, and 40 `data\rawfiles\`
  (`codol_319RawPath` now `{RAW}`); configs renamed `{DATA}` to `{RAW}` and MP match-start defaults are
  `scr_game_playerwaittime 15` / `scr_game_matchstarttime 5`. (`tools/import-data.ps1`, `config/*.cfg.in`,
  `tools/portable/server-zones.txt`)
- `start-server.ps1`: public-master default (`-Master`, `$env:R1_MASTER`, launcher `master=`, else
  `master.imaginary.network:20810`; hourly DNS re-resolve), `-PrepareOnly` / `-DryRun`, `-Mod` (validates and
  maps to `codol_scriptOverlay` + `r1_clientMod`), `-FastDl` (`sv_wwwDownload 1` + `sv_wwwBaseURL`), `-Motd` /
  `-CustomTextColor` defaults on private matches, unified `data\base` + `data\scripts` paths, IIPS-folder game-dir
  detection, auto-created `data\local.json` + 16-byte `securitykey.bin`, `codol_319IipsPath` / `codol_319CachePath`,
  and `bg_bounces 0` default; private matches brand `r1xo private/hosted match`. (`start-server.ps1`)
- Drop-in packaging: `first_run.py` validates game dirs, writes both client `r1-mod.ini` and server
  `data\local.json`, stages shared keys and `cacert.pem` trust; `host.cmd` documents modes; `BUILD-CODOL.ps1`
  builds debug (`codoMP_319_debug.exe`, red icon, `-O0 -ggdb3`, `.map`) and release separately with
  `-DebugBuild` / `-Clean`. (`tools/portable/first_run.py`, `tools/portable/host.cmd`, `tools/BUILD-CODOL.ps1`)
- Class and loadout fixes: Pick 10 melee-only classes spawn holding the sword (`setSpawnWeapon` sword fallback,
  `pers.primaryWeapon = "none"`); offhand `_mp` suffix tolerated; `specialty_extraammo` guarded on empty slots;
  missing deathstreak warnings silenced; handler-less killstreak slots fall back deterministically
  (`codol_botFallbackStreak`: uav / counter-uav / airstrike / sentry / helicopter / airdrop by class slot).
  (`scripts/overlay319/maps/mp/gametypes/_class.gsc`)
- Killstreaks: new Consumable (heal + max ammo + `scr_consumableSeconds` speed boost, default 10 s),
  Disposal Robot (remote tank, `scr_disposalRobotSeconds/Health` 45 s / 600), and Super Katana
  (`scr_superKatanaSeconds` 20 s, mounted-sword fallback); variant helicopter skins (`shark`, `tiger`) resolve to
  hind / pavelow FX; variant rows alias base handlers (`uav_pro`, `helicopter_shark`, ...) with their catalogue
  names; `_weapons.gsc` recognizes six new special-case weapons and frag/semtex equipment families; mugger piles
  tracked and untracked. (`scripts/overlay319/.../killstreaks/`, `.../_weapons.gsc`, `.../_r1xo_mugger319.gsc`,
  `.../hp.gsc`, `.../spy.gsc`, `.../_zombiemode_challenges.gsc`)
- 3.19 weapon/assets: anim-list loader generalized across zone versions (461 / 423 / 334) preferring loose
  3.19 zones; `XAnimGetAnimDebugName` falls back to part names; v461 tables gained fields.
  (`src/codol/assets/...`, `src/codol/r319/...`)
- Engine hardening: zone allocator gains exact-end canaries, slack guards, free poisoning, main-thread checks and
  zone-wide heap validation (fatal on corruption); `MSG_WriteBits` / `CODOL_WriteBits` reject truncation and
  overflow under `CODOL_DEBUG_BUILD` spec tracking; `G_ModelName(0)` no longer crashes scripts (empty string);
  `Scr_AddConstString(0)` reports its caller RVA; `ClientCommand` saves/restores `bgs`; new
  `killcamentitylookat` client field. (`src/qcommon_mem.c`, `src/msg.c`, `src/codol/net/codol_msg.c`,
  `src/g_common_fields.cpp`, `src/g_client_fields.cpp`, `src/g_cmds.c`, `src/scr_vm_main.c`, `src/sv_main.c`)
- 3.19 killcam: `killCamLookAtEntity` + `deltaTime` sent with the script-set entity; in-flight projectiles carry
  `groundEntityNum = 2047` + `timeOfBirth` so stuck-projectile checks no longer park knife/rocket killcams; replays
  derive world-gun entities from the snapshot's own entity list. (`src/codol/snapshot/codol_killcam_state.c`,
  `src/codol/snapshot/codol_engine_state.c`, `src/asmsource/_g_missile.asm`)
- 3.19 pmweapon fidelity: alt-fire shares the parent's composed clip; cooked grenade fuse syncs and clears on
  throw; mantle/cursor-hint feed offhand shortcuts; akimbo raise clears hand-1; all hands move on dive/slide exit;
  clips keyed by the WeaponDef's own `ammoIndex`/`clipIndex`; per-weapon clip/reserve seeded at spawn.
  (`src/codol/r319/codol_319_pmweapon_bridge.c`, `src/codol/r319/pmweapon/*`, `src/codol/snapshot/codol_qa_inventory.c`)
- `getinfo` FastDL metadata (`r1_fastdl`, `r1_clientMod`, `r1_usermap`) with `sv_wwwDownload 1` + `sv_wwwBaseURL`;
  zombie/actor anim commands on by default (`codol_319ActorAnims 1`); default `sv_hostname "r1xo server"`;
  `sv_motd` shown on each player's first spawn. (`src/sv_main.c`,
  `scripts/r1xo/maps/mp/gametypes/_r1xo_motd.gsc`)

## 2026.11.11

- codoMP_319: legacy (MW2) weapon behaviour, sent to r1-mod clients with the movement settings: `bg_legacyTimings`
  (MW2 guns take MW2's weapon times), `bg_legacyDoubleTap` (the gun being put away is ready at once when switched
  back to) and `bg_legacyAnims` (rebolt by reload; hip holster clips on the client), matching the r1-mod
  client's prediction (`src/codol/r319/codol_319_iw4_timings.c`, `iw4_weapon_times.h`); rcon `codol_weaptimings`.
  `bg_legacyAnims` also lets any offhand cut a melee short; with `bg_legacyTimings` or `bg_legacyAnims` on, switching
  to an MW2 gun is a quick drop only when MW2 calls it a pistol (TMP, G18, PP2000 are MW2 SMGs).
- codoMP_319: the 3.19 Pick 10 wildcards Perk Greed (a second red / green / blue perk), Danger Close (a second
  lethal) and Tactician (a second tactical) are given. Each needs its wildcard equipped in the class; Overkill and
  the Gunfighters already worked (the class stores their guns and attachments). New `_class.gsc` overlay in
  `scripts/overlay319`; `qa_weapon_classes.tsv` lists the wildcards and the two double-ammo bits.
- codoMP_319: a 3.19 class's melee weapon (the menu's sword slot: swords, axes, bats such as nailbat_mp) is given
  as a third weapon; 3.19 keeps it outside QA's class record (swordWpn, byte 15159 + 4 per class).
- codoMP_319: a class gun held under its plain number while its attachment build goes live at spawn stays in the
  hands (it used to drop to empty hands and the next gun until the player swapped).
- codoMP_319: the weapon-time adjust no longer reads an unset ability value as an index (a server crash on a
  raise or drop).
- Killcams for QA clients: the killcam state, the killer's card and the vision reset are sent while a client watches
  an archived frame (`codol_qaKillcamState`), so the client shows its own killcam and the slow-motion final killcam.
- Chat: `say` and `say_team` from QA clients reach everyone under the sender's name (`codol_qaChatMode`), with
  `sv_sayname` for the console's own name.
- Host commands: `god`, `noclip` and `ufo <slot>`, `endgame`, and `tempbanclient`.
- IW4M-Admin: a parser and Game Interface script in `tools/iw4madmin`, run live against IW4M-Admin 2026.2.4.1
  (status, chat, kick and ban, alert, kill, team switch and the other Game Interface commands).
- r1-server's own game scripts are in `scripts/r1xo` (`codol_scriptR1Path`, read after every other script root) and
  the server starts them itself after the gametype's start-up, so no game script has to be edited: the trophy
  system (deployed model, bombsquad overlay, interception; `r1_trophy`), the script side of `endgame`, and the
  IW4M-Admin Game Interface script. `scripts/README.md` lists the edits to the game's own scripts that are not
  shipped.
- `sv_motd`: a message of the day sent in the server's info reply, which r1-mod shows with the server name while a
  player loads the map (Plutonium / TeknoMW3 style). `tools/server.cfg.example` is a dedicated host's configuration
  (name, message of the day, admin-tool and performance settings), run with `+exec server.cfg`.
- Match variables sent to r1-mod clients: weapon swap style, the staged-reload clip fix and the server's client mod.
- Elevators, iw4x's: `bg_elevators` (0 off, the default and QA's own; 1 normal, IW4's: the ground fix-up takes a
  spot even when the trace down from it starts solid; 2 easy: also a spot that is itself solid, and stance changes
  ignore headroom). Sent to r1-mod clients with the other movement settings; r1-mod predicts 0-2.
- Joining from another PC: the server holds its own match key (`r1_matchKey`, random per run) and hands it to a
  player's backend on `getmatchkey`, gated by `r1_joinPassword` (empty = anyone); `getinfo`, `getstatus`,
  `getmatchkey` and `rcon` are answered from any address. Ported from the hosting line; the local key file
  (`codol_securityKeyPath`) still works beside it.
- Bullet settings, iw4x's: `bg_surfacePenetration` (default 0; above 0, the depth every surface lets a bullet
  through, for weapons that penetrate at all) and `bg_bulletRange` (default 8192, how far a bullet travels). Server
  only: clients still draw their own impacts with the stock depths, so a shot through a thick wall can hit without
  an exit mark. In both the QA server and codoMP_319 (`src/codol/weapon/codol_bullet_dvars.c`).
- Bot names from a file (V2 style): `sv_botNames` (default `botnames.txt`, in `main/`, the mod folder or the home
  folder) holds one name per line, `//` or `#` for comments, colour codes allowed. The training bots take them in a
  new random order every map, and two bots never share a name (a name already in use is swapped for an unused one
  from the file, or numbered: "Soap 2"). Without the file, bots keep their old names ("Training 1").
  `tools/botnames.txt` names them after the developers of the IW4 client scene: alterIWnet and IW4x.
- Net code:
  - Windows frame pacing asks for a 1 ms timer; frames no longer land on 15.6 ms ticks (snapshot arrival jitter at
    the client fell from 7.0 ms to 2-4.5 ms standard deviation).
  - Entity fields are found through per-type tables and model names through a cache, not by searching per entity
    per snapshot; the bdDTLS session file is no longer flushed to disk inside the send path.
  - `sv_frametimes [reset]` reports frame intervals, game and send time, traffic per player and why snapshots went
    out whole.
  - Delta snapshots for QA clients (`codol_qaDeltaEntities 1`, off by default): the entity list is sent as the
    difference from the snapshot the client last acknowledged. One player on mp_afghan with three bots at
    `sv_fps 60` went from 195 kB/s in 180 packets a second to 38.5 kB/s in 60. `2` also writes every field sent to
    `qa_delta_trace.log`. The player state is still sent whole.
  - Fixed: an entity left out of a snapshot for a value the format cannot carry could corrupt the number of the
    entity after it.

## 2026.11.03

First release. It serves the CoD Online 3.3.3.3 QA client from C1 1.1.1.13 game logic.

- QA 3.3.3.3 wire format: gamestate, configstrings, playerstate, entities, usercmds and netchan.
- QA zones mounted for maps the 1.1.1.13 install lacks, with bots routed over a map's own path nodes when it has no
  waypoint CSV.
- QA weapons composed from parts and camos, and QA appearance, operators, marketplace and splash tables, read from
  r1-mod's `data\`.
- iw4x's movement dvars on the C1 pmove, such as `bg_bounces`, `bg_playerCollision` and `bg_rocketJump`, sent to each
  client so its prediction matches.
- `codol_iw4SpawnRaise`: the spawn weapon plays IW4's first raise instead of being ready at once.
- GSC overlays read on every script load, so a `map_restart` loads a GSC mod.

# Upstream CoD4x

## After 17.3
### Changes
#### Makefiles
Now you can use "sv_disableChat" dvar to disable chat messages on server (commands "$..." still available).
incremental builds are now possible. `make -f makefile2` runs the new build scripts. appveyor and travis continuous integration services have been updated to the new buildprocess.

## 17.3
Default fs_homepath under Windows is now the current working directory - before default fs_homepath was fs_basepath

### Fixes
Masterserver announcing works now with more than 1 address - was a bug before 

Small zone overflow

### Changes
#### Autoupdate
Autoupdate will check for updates earlier in startup

Updatefiles will now only written to these locations: 
-    The iw4ol_dedrun,
-    Windows: Executable-directory
-    Linux: Current working directory,
-    fs_homepath

User compiled iw4ol server will only receive updates on major version increases

Network init happens now early to allow early run of autoupdater

#### Note: For proper operation of Autoupdate every gameserver needs to run on a dedicated fs_homepath

## 17.0
Note: 17.0 is a major update. Servers and Clients will be forced to upgrade.

xbase.iwd must be updated!

### Fixed
- Demo stopping on fast_restart
- Memoryleaks
- LAN broadcasting

### Changed
- Masterserver now in sv_masterservers
- Player stats now encrypted
- Colored playersnames are filtered
- homepath overrides basepath for file discovery

### Added
- Scripting Guide
- Support for higher xasset limits

## 16.3
### Fixed
- Masterserver Bufferoverflow

### Added
- Builds with Makefiles
- Plugin_SetStat, Plugin_GetStat

### Changed
- Support for binding multiple IP addresses has been dropped


### Fixed

## 16.2
### Added
- ScreenshotArrived Plugin Callback
- Script functions to check player keys
- Scr_GetFunc
- Screenshot Uploader Plugin
- IsCvarDefined Script Function
- Array Manipulation Script Functions
- Script functions to control bots
- Menu File Extraction

### Changed
- Standard GUID format changed to 64bit IDs
- Removed bansystem from Server Core
- Http Api exposed to plugins ( blocking / non-blocking )

## Before ...

July 7 2013:

Code_CallbackPlayerSay*: Added 2nd argument (to entity)

August 11 2013
Code_CallbackPlayerSay*: 2nd argument = boolean teamchat -> false: toall true: onlyteam


Hmm I was too lazy to write anything...

February 3 2014:

CodeCallback_PlayerSayCmd is removed.
CodeCallback_PlayerSayAll is renamed to CodeCallback_PlayerSay.
CodeCallback_ScriptCommand added as well as script function: addscriptcommand()

Fixed an issue that cheatprotected cvars got no reset on level startup which caused strange effects on Deathrun mod with bg_falldamage cvars.

June 22 2014:
Removed chat trap for script when a command gets invoked.
Use CodeCallback_ScriptCommand and addscriptcommand() instead  (see scriptcommand_example.txt)

Added securemode which should prevent breaking out of cod4 server into shell.


June 29 2014:
Removed the non working recusion callback function for player's chat. Use plugins instead.

July 27 2014:
exec() script function now returns the result as string truncated - Maybe this functionality getting removed later again if issues arise

September 09 2014:
exec is now execex
exec works like before July 27 2014

September 12 2016:
After a 2 years its still good to write about changes in server code ^^
 - 'SetText' script command now safe to use with dynamically created strings like player names, number increments and etc.
 - 'ClearAllTextAfterHudElem' script command now can be used only in developer mode because of its bugs.

September 13 2016:
 + Added 'Scr_AddArrayKey' script and plugin function. It allows you to create script arrays with string keys instead of numeric. Just make sure you passed value returned from 'Scr_AllocString' (call this one on initialization).

September 14 2016:
 + Added 'isArray' script function. (http://zeroy.com/script/variables/isarray.htm)

