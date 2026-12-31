# Running r1-server under IW4M-Admin

[IW4M-Admin](https://github.com/RaidMax/IW4M-Admin) talks to a game server over rcon and reads its game log.
r1-server answers rcon in CoD4x's formats (it is a CoD4x fork), so IW4M-Admin needs a parser for the two places
r1-server differs, and its Game Interface needs one game script for r1-server.

Tested live 2026-11-10 with IW4M-Admin 2026.2.4.1 (.NET 10) against an r1-server on the same machine with a QA
3.3.3.3 client and three bots.

## Files here

| File | For |
|---|---|
| `ParserR1Server.js` | the parser plugin for IW4M-Admin releases that load script plugins as JavaScript (2026.2.4.1; this is the one that was run) |
| `ParserR1Server.cs` | the same parser in the C# plugin format of IW4M-Admin's `develop` branch (written from its sources, not run) |

The Game Interface's game script for r1-server, `_integration_r1xo.gsc` (written after IW4M-Admin's
`_integration_iw4x.gsc`), is with r1-server's own scripts: `scripts/r1xo/scripts/_integration_r1xo.gsc`.

## Setup

1. Copy `ParserR1Server.js` into IW4M-Admin's `Plugins` folder.
2. In `Configuration/IW4MAdminSettings.json`, set the server entry's `RConParserVersion` and `EventParserVersion` to
   `r1-server` (IW4M-Admin otherwise picks a parser whose version equals the server's `version` dvar, and
   r1-server's carries the build date).
3. Start the server with `+set g_logsync 1`. IW4M-Admin sets it too, but the log is opened when a map loads, so
   without it the log is written in buffered chunks until the next map and IW4M-Admin sees chat and kills late.
   `g_disabledefcmdprefix` must stay 1 (its default here): with 0 the server takes chat that starts with `!` as its
   own command and does not log it, so IW4M-Admin never sees `!commands`.
4. The game log is `<fs_homepath>/main/<g_log>` (`games_mp.log`); IW4M-Admin works the path out from the server's
   dvars (`Generated game log path is ...\main\games_mp.log`).

### Game Interface

The Game Interface lets admin commands act in the game (`!giveweapon`, `!takeweapons`, `!switchteam`, `!kill`,
`!setspectator`, `!lockcontrols`, `!playertome`, `!goto`, `!gotoplayer`, `!alert`, `!hide`, `!noclip`).

1. Copy `_integration_base.gsc` and `_integration_shared.gsc` from IW4M-Admin's `GameFiles/GameInterface` into
   `server/userraw/scripts/` (the server automatically loads `userraw/` via `codol_scriptMods`, and launcher updates
   preserve it). `_integration_r1xo.gsc` is already shipped in `server/scripts/r1xo/scripts/`.
2. The server starts the three scripts itself on every map, when all three are found. They set
   `sv_iw4madmin_integration_enabled 1` and talk to IW4M-Admin over the dvars `sv_iw4madmin_in` /
   `sv_iw4madmin_out` (bus mode `rcon`); set `sv_iw4madmin_integration_enabled 0` to turn it off.
3. Start IW4M-Admin after the server has loaded a map with the scripts: it asks for
   `sv_iw4madmin_integration_enabled` once when it starts monitoring.

What `_integration_r1xo.gsc` changes from the IW4x script: `God()` and the noclip flag become r1-server's host
commands (`exec "god <slot>"`, `"noclip <slot>"`), `IsTestClient` is the player's `isbot` field, console output is
`codolPrintLn`, there is no file bus and no guid persistence in playerdata, and every command takes
`( event, data )` because r1-server's script engine rejects a call with more arguments than a function declares.

## What IW4M-Admin uses, and what r1-server answers

| IW4M-Admin | r1-server |
|---|---|
| `status` header and rows | CoD4x layout. The player id column is the guid of the game log: the connect xuid as 16 hex digits, `bot<slot>` for a test client (it read `0` for every CoDOL client before 2026-11-10) |
| `"name" is: "value" default: "..." info: "..."` | every dvar query |
| `version`, `sv_running`, `sv_hostname`, `mapname`, `sv_maxclients`, `g_gametype`, `fs_basepath`, `fs_basegame`, `fs_homepath`, `fs_game`, `g_log`, `g_logsync`, `net_ip`, `g_password`, `sv_privateClients` | all registered |
| `_website`, `sv_sayname` | registered 2026-11-10. `sv_sayname`, when set, is the name console chat is sent under (else `sv_consayname`) |
| `clientkick <slot> "<reason>"` | kick with a reason |
| `tempbanclient <slot> "<reason>"` | added 2026-11-10: the same kick (IW4M-Admin keeps the ban and kicks again on a rejoin) |
| `say <text>`, `tell <slot> <text>` | console chat; QA clients get the lines as game messages (`codol_qaChatMode`) |
| `map`, `map_rotate`, `fast_restart` | present |
| log lines `InitGame`, `ShutdownGame`, `ExitLevel`, `J;`, `Q;`, `K;`, `D;`, `say;`, `sayteam;` | IW4's formats. The weapon of a `K;` or `D;` line can be a composed gun name (`*a 47 21 153 0 39 ...`), which the stock pattern rejects; the parser accepts it |

## The live run

- Start: `Now monitoring sh1x server`; the log path was generated from the server's dvars; all four clients were
  found, the player as `NetworkId=5E571AEED6E7739A` (the guid of the game log) and the bots from the log.
- Chat commands: `!owner` and `!help` typed in the game's chat were read from the log (`Executing command owner
  for [Name=yulia ...]`) and answered with `tell 3 ...` lines; `!say` produced the server `say`.
- Game Interface: `gsc integration is enabled`; `!alert`, `!kill`, `!takeweapons`, `!switchteam`, `!playertome`,
  `!lockcontrols`, `!setspectator` and `!giveweapon` each arrived as `set sv_iw4madmin_out
  "0<GS>ExecuteCommandRequested<GS>...` and ran without a script error; the game log shows the kills and the team
  switch on the bots that were named. `!hide` and `!noclip` were sent and accepted but the player was a spectator,
  so their effect on a living player is not confirmed.
- Found and fixed on the way: bold game messages (`g "..."`, what `iPrintLnBold` and the alert use) were dropped
  for QA clients; they pass now.

Measured on a 53 MB `games_mp.log`: the parser's patterns match 121,139 of 121,170 `K;` lines, 296,750 of 296,816
`D;` lines, 27,805 of 27,806 `say;` lines and all 1,493 `J;` lines; the rest are lines cut short when the server was
stopped mid-write.

## Chat for QA clients

QA reuses the IW4 chat letters for other things and its chat box talks to the lobby's chat channels, so nothing the
server sent as chat reached a QA client. `codol_qaChatMode` (default 1) sends each chat line (`say` from a player,
the console's `say` and `tell`, bot chat) as a game message, which the QA client prints with its other server
messages; 2 sends C1's `V` / `W` chat lines unchanged, 0 drops them as before. A line carries the sender's name
(`yulia: hello`). r1-mod sends what a player types in the game's chat box as `say` / `say_team`.

## Known limits

- IW4M-Admin matches a player by name or slot; a bot name with a space (`Training 1`) is easiest to address by slot
  (`!kill 0`).
- `fast_restart` used to add a second set of bots; the bot manager now waits for the bots of the last game and
  removes leftovers, which is not yet tested on a running server.
- A command's reply text to the admin is not shown: the base script takes it from a threaded call's return value,
  which this script engine does not provide.
