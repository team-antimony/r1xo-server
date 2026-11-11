# Running r1-server under IW4M-Admin

[IW4M-Admin](https://github.com/RaidMax/IW4M-Admin) talks to a game server over rcon and reads its game log.
r1-server answers rcon in CoD4x's formats (it is a CoD4x fork), so IW4M-Admin needs only a parser that knows the
two places r1-server differs. Checked 2026-11-10 against IW4M-Admin's `develop` sources (`BaseRConParser.cs`,
`BaseEventParser.cs`, `IW4MServer.cs`, `ParserCoD4x.cs`); not yet run under a live IW4M-Admin.

## Setup

1. Copy `ParserR1Server.cs` (this folder) into IW4M-Admin's `Plugins` folder.
2. In `IW4MAdminSettings.json`, set the server entry's `RConParserVersion` and `EventParserVersion` to `r1-server`
   (IW4M-Admin otherwise picks a parser whose version equals the server's `version` dvar, and r1-server's carries
   the build date).
3. The game log is `<fs_homepath>/main/<g_log>` (`games_mp.log`); IW4M-Admin reads `fs_homepath`, `fs_game` and
   `g_log` from the server and sets `g_logsync 2` itself.

## What IW4M-Admin uses, and what r1-server answers

| IW4M-Admin | r1-server |
|---|---|
| `status` header and rows | CoD4x layout. The player id column is the guid of the game log: the connect xuid as 16 hex digits, `bot<slot>` for a test client (it read `0` for every CoDOL client before 2026-11-10) |
| `"name" is: "value" default: "..." info: "..."` | every dvar query |
| `version`, `sv_running`, `sv_hostname`, `mapname`, `sv_maxclients`, `g_gametype`, `fs_basepath`, `fs_basegame`, `fs_homepath`, `fs_game`, `g_log`, `g_logsync`, `net_ip`, `g_password`, `sv_privateClients` | all registered |
| `_website`, `sv_sayname` | registered 2026-11-10. `sv_sayname`, when set, is the name console chat is sent under (else `sv_consayname`) |
| `clientkick <slot> "<reason>"` | kick with a reason |
| `tempbanclient <slot> "<reason>"` | added 2026-11-10: the same kick (IW4M-Admin keeps the ban and kicks again on a rejoin) |
| `say <text>`, `tell <slot> <text>` | console chat. QA clients get chat lines as game messages (`codol_qaChatMode`, below) |
| `map`, `map_rotate`, `fast_restart` | present |
| log lines `InitGame`, `ShutdownGame`, `ExitLevel`, `J;`, `Q;`, `K;`, `D;`, `say;`, `sayteam;` | IW4's formats. The weapon of a `K;` or `D;` line can be a composed gun name (`*a 47 21 153 0 39 ...`), which the stock pattern rejects; the parser accepts it |

Measured on a 53 MB `games_mp.log`: the parser's patterns match 121,139 of 121,170 `K;` lines, 296,750 of 296,816
`D;` lines, 27,805 of 27,806 `say;` lines and all 1,493 `J;` lines; the rest are lines cut short when the server was
stopped mid-write.

## Chat for QA clients

QA reuses the IW4 chat letters for other things and its chat box talks to the lobby's chat channels, so nothing the
server sent as chat reached a QA client. `codol_qaChatMode` (default 1) sends each chat line (`say` from a player,
the console's `say` and `tell`, bot chat) as a game message, which the QA client prints with its other server
messages; 2 sends C1's `V` / `W` chat lines unchanged, 0 drops them as before. A line carries the sender's name
(`yulia: hello`). A player sends chat with the `say` command (r1-mod's console forwards it); the QA chat box itself
is not wired to it yet.
