<#
    Stages ONE folder that runs the CoD Online 3.19.26.22 game, the r1xo launcher, the local login service and
    the dedicated server on another Windows PC: no Python, uv, compilers or other folders needed there.

      <Out>\play.cmd, host.cmd, stop.cmd, README.md
      <Out>\game\ client\ backend\ python\ server\ build\ data\ tools\

    The result holds game files. It is for private use and must never be published. Left out: player data, accounts,
    logs, saved settings, certificates and keys of this PC (first_run.py makes new ones), demos, screenshots,
    reverse-engineering files, custom maps and mods, and source code.

      tools\stage-portable.ps1 -Out <new or empty folder>
#>
param(
    [Parameter(Mandatory)] [string] $Out,
    [string] $Game = $(if ($env:R1_GAME_DIR) { $env:R1_GAME_DIR } else { 'D:\CODOL_v3.19.26.22' }),
    [string] $Launcher = $(if ($env:R1_LAUNCHER) { $env:R1_LAUNCHER } else { 'D:\r1-files' }),  # a working launcher folder: programs and the client's table dumps
    [string] $ModRepo = $(if ($env:R1_CLIENT_REPO) { $env:R1_CLIENT_REPO } else { Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'r1xo-client' }),
    [string] $Python = "$env:USERPROFILE\tools\uv-python\cpython-3.14-windows-x86_64-none",   # a relocatable build
    [string] $DataRoot = ''   # server data source; defaults to <repo>\data
)
$ErrorActionPreference = 'Stop'
$tree = Split-Path $PSScriptRoot -Parent
$dataSrc = if ($DataRoot) { $DataRoot } else { "$tree\data" }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if ((Test-Path $Out) -and (Get-ChildItem $Out -Force)) { throw "$Out is not empty: give a new or empty folder" }
foreach ($need in "$Game\codoMP_client_shipRetail.exe", "$Launcher\r1xo.exe",
                  "$Launcher\r1xo.dll", "$Launcher\r1-iips.dll", "$Launcher\r1-version.dll",
                  "$Python\python.exe", "$tree\bin\codoMP_319.exe",
                  "$dataSrc\local.json",
                  "$ModRepo\data\319\tables\mp_coMarketplaceItems.csv",
                  "$ModRepo\backend\local_auth\server.py", "$ModRepo\backend\publisher\319\configs_s.info") {
    if (-not (Test-Path $need)) { throw "missing source: $need" }
}
$stockCa = if (Test-Path "$Game\cacert.pem.orig") { "$Game\cacert.pem.orig" } else { "$Game\cacert.pem" }
if (-not (Test-Path $stockCa)) { throw "missing source: $stockCa" }
if (Select-String $stockCa -Pattern 'codol-local-ca' -Quiet) { throw "$stockCa is not the stock list" }

function Copy-Tree([string] $from, [string] $to, [string[]] $skipDirs = @(), [string[]] $skipFiles = @()) {
    $options = @('/E', '/R:1', '/W:1', '/NP', '/NFL', '/NDL', '/NJH', '/NJS')
    if ($skipDirs) { $options += '/XD'; $options += $skipDirs | ForEach-Object { Join-Path $from $_ } }
    if ($skipFiles) { $options += '/XF'; $options += $skipFiles }
    robocopy $from $to @options | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $from" }
}
function Copy-One([string] $from, [string] $to) {
    New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to -Force
}

Write-Host 'game'
$personal = @('*.log', '*.log.*', '*.tlg', '*.orig', '*.bak', '*.bak-*', '*.dmp', '*.demo', '*.id0', '*.id1', '*.id2',
              '*.nam', '*.til', '*.i64', '202?????_????_???.jpg', 'mp_brony*.ff', 'mp_citystreets*.ff', 'HostPid', 'cx_*')
# r1-mod's own files in the game folder are left out: the launcher folder (client\) holds the current ones
$modFiles = @('r1-mod*', 'r1-iips*', 'r1_english*', 'r1_xanims*', 'custom_localization*', 'localization_ja.txt',
              'localization_ko.txt', 'localization_ru.txt', 'iw4_quick_xanims.bin', 'cacert.pem', 'dwauth.ini', 'stun.ini')
Copy-Tree $Game "$Out\game" @('players', 'profiles', 'playerdata_backups', 'Logs', 'minidumps', 'TimeLog', 'backend',
                              'build', 'mods', 'skins', 'usermaps', 'IIPS\vodcache', 'r1-mod_tables319') ($personal + $modFiles)
# the stock trust list; first_run.py writes cacert.pem from it plus the installation's own authority
Copy-One $stockCa "$Out\game\cacert.pem.orig"
Copy-One $stockCa "$Out\game\cacert.pem"

Write-Host 'client (launcher, DLLs, and skins)'
foreach ($file in 'r1xo.exe', 'r1xo.dll', 'r1-iips.dll', 'r1-version.dll') { Copy-One "$Launcher\$file" "$Out\client\$file" }
$skinDir = if (Test-Path "$Launcher\skins") { "$Launcher\skins" } else { "$ModRepo\assets\launcher" }
if (-not (Test-Path $skinDir)) { throw "missing launcher skin assets: $skinDir" }
Copy-Tree $skinDir "$Out\client\skins"
Copy-Tree "$ModRepo\mods\r1dbg" "$Out\client\mods\r1dbg"
foreach ($file in 'r1_english_319.txt', 'r1_english.txt', 'custom_localization.txt', 'iw4_quick_xanims.bin') {
    if (Test-Path "$Launcher\$file") { Copy-One "$Launcher\$file" "$Out\client\$file" }
}
Copy-One "$tree\tools\portable\r1xo.ini" "$Out\client\r1xo.ini"

# the game build stamp first_run.py verifies against accidental binary mix-ups
$buildFiles = [ordered]@{}
foreach ($file in 'codoMP_client_shipRetail.exe', 'codoMP_client_shipRetailBase.dll') {
    $buildFiles["game/$file"] = (Get-FileHash "$Out\game\$file" -Algorithm SHA256).Hash.ToLower()
}
[IO.File]::WriteAllText("$Out\client\dumps-build.json",
    ([ordered]@{ build = '3.19.26.22 (1649370)'; files = $buildFiles } | ConvertTo-Json))

Write-Host 'login service'
Copy-Tree "$ModRepo\backend\local_auth" "$Out\backend\local_auth" @('__pycache__') @('*.pyc')
Copy-Tree "$ModRepo\backend\publisher\319" "$Out\backend\publisher\319" @() @('*.r1mod-*', '*.bak*')
Copy-One "$ModRepo\data\319\tables\mp_coMarketplaceItems.csv" "$Out\data\319\tables\mp_coMarketplaceItems.csv"

Write-Host 'Python runtime and its one package (no download: from this PC''s package cache)'
Copy-Tree $Python "$Out\python" @('include', 'Lib\test', 'Lib\idlelib', 'Lib\tkinter', 'Lib\turtledemo', 'tcl') @('*.pyc', '*.pdb')
if (Test-Path "$Out\python\Lib\EXTERNALLY-MANAGED") { Remove-Item "$Out\python\Lib\EXTERNALLY-MANAGED" }
& uv pip install --offline --quiet --link-mode copy --python "$Out\python\python.exe" --target "$Out\python\Lib\site-packages" cryptography
if ($LASTEXITCODE) { throw 'cryptography is not in the local package cache; run once with a network: uv pip download' }

Write-Host 'server'
$packSrc = @("$dataSrc\base\main\r1xo_svr_scripts.iwd", "$dataSrc\home-template\common\main\r1xo_svr_scripts.iwd") |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $packSrc) { throw "missing staging data: r1xo_svr_scripts.iwd under $dataSrc (pass -DataRoot)" }
$s = "$Out\server"
New-Item -ItemType Directory -Force "$s\bin" | Out-Null
Copy-One "$tree\bin\codoMP_319.exe" "$s\bin\codoMP_319.exe"
Copy-Tree "$tree\config" "$s\config"
Copy-Tree "$tree\scripts" "$s\scripts" @() @('README*.md')
foreach ($file in 'start-server.ps1', 'start-server.sh', 'START-PRIVATE.cmd', 'License.md', 'copying.md', 'Copyright.md') { Copy-One "$tree\$file" "$s\$file" }
# Unified server data layout (same in dev and staged builds):
#   base\          optional c1_keys.bin only; the 3.19 IIPS set supplies every zone and
#                  streamed model, and first_run.py exports the keys from the host's own program
#   scripts\       base server GSC scripts
#   models\        decoded streamed models (used by both MP and ZM)
#   rawfiles\      the 40 server rawfiles actually read
#   home-template\, state\profiles\
# Left out: server homes, runtime cache (data\cache\zones\ is populated on demand from game\IIPS\IIPSDownload\ff_*.ifs),
# provenance measurements, player state, and keys of this PC.
$skipDataFiles = @('securitykey.bin', 'c1_keys.bin', 'game_admissions.txt', 'qa_cs_types.bin', 'local.json', '*.log', '*.tsv',
                   '*.bk2', 'iw_image_*.iwd', 'iw_imagestripped_*.iwd', 'iw_sound_*.iwd', 'localized_*.iwd')
foreach ($sub in 'models', 'rawfiles') {
    if (Test-Path "$dataSrc\$sub") { Copy-Tree "$dataSrc\$sub" "$s\data\$sub" @() $skipDataFiles }
}
New-Item -ItemType Directory -Force "$s\data\base\main" | Out-Null
Copy-One $packSrc "$s\data\base\main\r1xo_svr_scripts.iwd"
Copy-One "$tree\tools\botnames.txt" "$s\data\base\main\botnames.txt"
Copy-One "$tree\config\server.cfg" "$s\data\base\main\server.cfg"
# Profile directory starts empty: codoMP_319 synthesizes schema-valid default secure/public profiles in memory
New-Item -ItemType Directory -Force "$s\data\state\profiles" | Out-Null
New-Item -ItemType Directory -Force "$s\userraw\scripts" | Out-Null
@{ GameDir = '..\game' } | ConvertTo-Json -Compress | Set-Content "$s\data\local.json" -Encoding ascii
$commit = git -C $tree rev-parse --short HEAD
if (git -C $tree status --porcelain --untracked-files=no) { $commit = "$commit plus uncommitted changes" }
$serverVersion = (Select-String -Path "$tree\src\sys_cod4defs.h" -Pattern 'R1_SERVER_VERSION\s+"([^"]+)"').Matches[0].Groups[1].Value
Set-Content "$s\VERSION.txt" "r1xo-server $serverVersion (codoMP_319.exe from r1-server-319 $commit)"

Write-Host 'start files'
foreach ($file in 'play.cmd', 'host.cmd', 'stop.cmd') {
    $text = (Get-Content "$tree\tools\portable\$file" -Raw) -replace "`r?`n", "`r`n"
    [IO.File]::WriteAllText("$Out\$file", $text, [Text.Encoding]::ASCII)
}
Copy-One "$tree\tools\portable\first_run.py" "$Out\tools\first_run.py"
Copy-One "$tree\tools\codol_export_c1_keys.py" "$Out\tools\codol_export_c1_keys.py"
Copy-One "$tree\tools\portable\README.md" "$Out\README.md"
Copy-One "$tree\tools\portable\EXCEPTIONS.md" "$Out\EXCEPTIONS.md"
$size = (Get-ChildItem $Out -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1GB
Write-Host ('done: {0} ({1:N1} GB)' -f $Out, $size)
exit 0
