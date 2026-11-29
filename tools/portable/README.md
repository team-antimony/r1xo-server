# CoD Online 3.19, portable

The game, launcher, login service and server in one folder. Private: it holds game files. Do not publish or share it.

## Use it

1. Unzip the whole folder to a short path with plain English characters, for example `C:\Games\codol`.
   Not under Program Files.
2. **Play:** double-click `play.cmd`. In the launcher, start the game. A custom game starts its own server.
3. **Dedicated server:** `host.cmd` (multiplayer, UDP 28962), `host.cmd -Mode zm` (zombies, UDP 28966),
   `host.cmd -Map mp_raid -Gametype dm`.
4. **Stop everything from this folder:** `stop.cmd`.

Only one copy can run on a PC at a time. The login service uses local ports 8443, 3074, 3075, 8000, 20810 and 20812;
if the launcher finds another Python program on port 8443, **it closes it**.

## What it changes on the PC

Everything it writes stays in this folder. The first start makes a new certificate and server key and adds that
certificate to the game's own trust list (`game\cacert.pem`). Nothing is added to Windows: no certificate store,
registry, hosts file, service or firewall rule. No administrator rights are meant to be needed. Letting other PCs join
(`host public` in game, or `-BindIp`) can make Windows Firewall ask.

Player data starts empty and is kept in `client\`, `build\`, `backend\state\` and `server\data\`.

## Folders

| Folder | What |
|---|---|
| `game\` | The game |
| `client\` | r1-mod launcher, its DLLs, settings (`r1-mod.ini`) and the table files the server reads |
| `backend\`, `python\` | The local login service and the Python it runs on |
| `server\` | The dedicated server: `bin\`, `config\`, `scripts\`, `data\` |
| `build\`, `data\`, `tools\` | Certificates and accounts made on first use, the shop list, helper scripts |

## If something does not start

- Antivirus may block or delete `r1-mod.dll` or `r1-iips.dll`: they load into the game.
- Login service log: `client\backend.log`. Launcher and mod log: `client\r1-mod.log`.
  Server log: `server\data\home\<name>\main\qconsole.log`.
- The server needs Windows PowerShell, which ships with Windows.

## Status

Not yet confirmed on a second PC. The server still uses some files from older game versions (in `server\data\`), and
the table files in `client\` were made by a running client of the game build 3.19.26.22 (1649370): they do not fit
any other build.
