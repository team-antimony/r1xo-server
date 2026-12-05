<#
    Stages one folder holding both games and both servers, runnable from wherever it is put:

      <Out>\start-319.cmd, start-qa.cmd      one step each (arguments go to the server's start-server.ps1)
      <Out>\games\3.19, games\qa             the two game folders
      <Out>\servers\3.19, servers\qa         each server's program, launcher, scripts and data (no source)

      tools\stage-bundle.ps1 -Out <new folder> -Game319 <3.19 game> -GameQa <QA game>
                             -Server319 <r1-server-319 tree> -ServerQa <r1-server-qa tree>

    Both server trees must be built and have their data\ filled (tools\import-data.ps1). Player data, logs, account
    files and settings that name folders on this PC are left out. The result holds game files and key files: it is
    for your own use and must never be published.
#>
param(
    [Parameter(Mandatory)] [string] $Out,
    [Parameter(Mandatory)] [string] $Game319,
    [Parameter(Mandatory)] [string] $GameQa,
    [Parameter(Mandatory)] [string] $Server319,
    [Parameter(Mandatory)] [string] $ServerQa
)
$ErrorActionPreference = 'Stop'
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if ((Test-Path $Out) -and (Get-ChildItem $Out -Force)) { throw "$Out is not empty: give a new or empty folder" }
foreach ($need in "$Game319\client_shipRetail\chinese", "$GameQa\client_shipRetail\chinese",
                  "$Server319\bin\codoMP_319.exe", "$ServerQa\bin\codol_dedrun.exe",
                  "$Server319\data\local.json", "$ServerQa\data\local.json") {
    if (-not (Test-Path $need)) { throw "missing: $need" }
}

function Copy-Tree([string] $from, [string] $to, [string[]] $skipDirs = @(), [string[]] $skipFiles = @()) {
    Write-Host "  $from -> $to"
    $options = @('/E', '/R:1', '/W:1', '/NP', '/NFL', '/NDL', '/NJH', '/NJS')
    if ($skipDirs) { $options += '/XD'; $options += $skipDirs | ForEach-Object { Join-Path $from $_ } }
    if ($skipFiles) { $options += '/XF'; $options += $skipFiles }
    robocopy $from $to @options | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $from" }
}

# what a game folder picks up from being played, modded or studied on one PC; none of it is the game
$personal = @('*.log', '*.log.*', '*.tlg', '*.orig', '*.bak', '*.bak-*', '*.dmp', '*.demo', '*.id0', '*.id1', '*.id2',
              '*.nam', '*.til', '*.i64', '202?????_????_???.jpg', 'mp_brony*.ff', 'mp_citystreets*.ff')
Write-Host '3.19 game'
# r1-mod_* files the client wrote stay (the server reads its tables from them), except player data, binds and logs.
# mods\, skins\ and usermaps\ are r1-mod additions the server does not need to start
Copy-Tree $Game319 "$Out\games\3.19" `
    @('players', 'profiles', 'playerdata_backups', 'Logs', 'minidumps', 'TimeLog', 'backend', 'build', 'mods', 'skins',
      'usermaps', 'IIPS\vodcache') `
    ($personal + @('r1xo.ini', 'r1xo.ini.*', 'r1-mod.ini', 'r1-mod.ini.*', 'r1-mod_binds.txt', 'r1-mod_gamebinds.txt', 'r1-mod_history.txt',
                   'r1-mod_in.txt', 'r1-mod_servers.txt', 'r1-mod_stats.txt', 'r1-mod_playerdata*', 'r1-mod_wlog*',
                   'r1-mod_entlog*', 'cx_*', 'HostPid'))
Write-Host 'QA game'
Copy-Tree $GameQa "$Out\games\qa" @('players', 'TenproxyLog') ($personal + @('OpenID.txt', 'LoginQ.dat'))

foreach ($server in @(
        @{ Name = '3.19'; Tree = $Server319; Exe = 'codoMP_319.exe'; Game = '..\..\games\3.19'; Folders = 'config', 'scripts' },
        @{ Name = 'qa'; Tree = $ServerQa; Exe = 'codol_dedrun.exe'; Game = '..\..\games\qa'; Folders = , 'scripts' })) {
    Write-Host "$($server.Name) server"
    $to = "$Out\servers\$($server.Name)"
    New-Item -ItemType Directory -Force "$to\bin" | Out-Null
    Copy-Item "$($server.Tree)\bin\$($server.Exe)" "$to\bin\"
    foreach ($folder in $server.Folders) { Copy-Tree "$($server.Tree)\$folder" "$to\$folder" @() @('README*.md') }
    foreach ($file in 'start-server.ps1', 'License.md', 'copying.md', 'Copyright.md') {
        Copy-Item "$($server.Tree)\$file" "$to\"
    }
    # data without anything a run left behind: server homes, runtime zone cache, measurements, player profiles, admissions
    Copy-Tree "$($server.Tree)\data" "$to\data" @('home', 'cache', 'provenance', 'state\profiles') @('game_admissions.txt', '*.log')
    New-Item -ItemType Directory -Force "$to\data\state\profiles" | Out-Null
    @{ GameDir = $server.Game } | ConvertTo-Json | Set-Content "$to\data\local.json"
    $commit = (git -C $server.Tree rev-parse --short HEAD) 2>$null
    if (git -C $server.Tree status --porcelain --untracked-files=no 2>$null) { $commit = "$commit plus uncommitted changes" }
    $serverVersion = (Select-String -Path "$($server.Tree)\src\sys_cod4defs.h" -Pattern 'R1_SERVER_VERSION\s+"([^"]+)"').Matches[0].Groups[1].Value
    Set-Content "$to\VERSION.txt" "r1xo-server $serverVersion ($($server.Exe) built from $(Split-Path $server.Tree -Leaf) $commit)"
}

# a double-click keeps its window open to show the result; a call with arguments returns at once
foreach ($pair in @(@('start-319.cmd', '3.19'), @('start-qa.cmd', 'qa'))) {
    Set-Content "$Out\$($pair[0])" -Encoding ascii -Value @(
        '@echo off',
        "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0servers\$($pair[1])\start-server.ps1`" %*",
        'set RESULT=%ERRORLEVEL%',
        'if "%~1"=="" pause',
        'exit /b %RESULT%')
}

Set-Content "$Out\README.md" -Encoding utf8 -Value @'
# CoD Online servers: 3.19 and QA 3.3.3.3

Both games and both servers in one folder. It runs from wherever you put it. Private: it holds game files and key
files, so never publish or share it.

## Start a server

| Game | Double-click | Listens on | Default match |
|---|---|---|---|
| CoD Online 3.19.26.22 | `start-319.cmd` | 127.0.0.1:28962 (UDP) | war on mp_nuked with bots |
| CoD Online QA 3.3.3.3 | `start-qa.cmd` | 127.0.0.1:28960 (UDP) | war on mp_nuked with 4 bots |

The server runs minimised; close its window to stop it. Both can run at the same time. From a terminal:

```
.\start-319.cmd -Map mp_raid -Gametype dm
.\start-319.cmd -Mode zm
.\start-qa.cmd -Map mp_killhouse_sh -Gametype dm -Bots 0
.\start-qa.cmd -Port 28970 -NoMaster
```

`-BindIp 0.0.0.0` lets other PCs reach the server; set your own `-Rcon` password first. If the port is taken the
launcher says so. A server that stops at once says why in its log: `servers\<game>\data\home\<name>\main\qconsole.log`.

## Layout

| Folder | What |
|---|---|
| `games\3.19`, `games\qa` | The two games. Each server reads its zones from here; it does not change them. |
| `servers\3.19`, `servers\qa` | `bin\` the server, `start-server.ps1`, `scripts\`, `data\`. No source code. |

`servers\<game>\data\local.json` names the game folder, relative to the server. To use another copy of a game, change
it there, or pass `-GameDir`.

## What this does not cover

- Joining a server needs the r1-mod client and its login backend; this folder is about running the servers.
- The 3.19 server needs the `r1-mod_*` files in `games\3.19`, which r1-mod wrote from a running client. A fresh
  game install does not have them.
- Both servers still use files from CoD Online 1.1.1.13 (in `data\`), and the 3.19 server also uses QA files.
- Source for these AGPL v3 servers is in the `r1-server-319` and `r1-server-qa` trees; `VERSION.txt` names the commit.
  Local use only: those histories are not to be published yet.
'@
$size = (Get-ChildItem $Out -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1GB
Write-Host ("done: {0} ({1:N1} GB)" -f $Out, $size)
exit 0
