# Changelog

Versions are release dates: `YYYY.MM.DD`, tagged `vYYYY.MM.DD`, like r1-mod's. The history of the CoD4x server this
fork started from follows the releases.

## 2026.11.11

- codoMP_319: legacy (MW2) weapon behaviour, sent to r1-mod clients with the movement settings: `bg_legacyTimings`
  (MW2 guns take MW2's weapon times), `bg_legacyDoubleTap` (the gun being put away is ready at once when switched
  back to) and `bg_legacyAnims` (rebolt by reload; hip holster clips on the client), matching the r1-mod
  client's prediction (`src/codol/r319/codol_319_iw4_timings.c`, `iw4_weapon_times.h`); rcon `codol_weaptimings`.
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
- r1-server's own game scripts are in `scripts/r1` (`codol_scriptR1Path`, read after every other script root) and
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

