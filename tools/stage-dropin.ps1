<#
    Stages separate drop-in packages for users who already own a clean CoD Online 3.19.26.22 (1649370) installation:

      <Out>\r1xo-client\   launcher, DLLs, built-in listen server (listen\), local login backend, embedded Python, first_run.py, play.cmd, stop.cmd
      <Out>\r1xo-server\   r1xo_dedrun.exe, manifest.json, configs, scripts, clean server\data\, host.cmd, stop.cmd (no Python needed)

    Neither package contains the 25 GB 3.19.26.22 game installation. Users can unzip r1xo-client and r1xo-server
    into separate folders or merge both into one folder (enabling in-game private/hosted matches automatically).

      tools\stage-dropin.ps1 -Out D:\r1xo-dist [-Part both|client|server] [-Zip]
#>
param(
    [Parameter(Mandatory)] [string] $Out,
    [ValidateSet('both', 'client', 'server')] [string] $Part = 'both',
    [string] $ModRepo = $(if ($env:R1_CLIENT_REPO) { $env:R1_CLIENT_REPO } else { Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'r1xo-client' }),
    [string] $Launcher = '',   # defaults to <ModRepo>\build\bin\Win32\Release
    [string] $GameRef = $(if ($env:R1_GAME_DIR) { $env:R1_GAME_DIR } else { 'D:\CODOL_v3.19.26.22' }),   # only hashed for dumps-build.json; no game files are copied
    [string] $Python = "$env:USERPROFILE\tools\uv-python\cpython-3.14-windows-x86_64-none",
    [string] $DataRoot = '',   # server data source (defaults to <repo>\data); override when the repo has no data\
    [switch] $Zip
)
$ErrorActionPreference = 'Stop'
if (-not $Launcher) { $Launcher = Join-Path $ModRepo 'build\bin\Win32\Release' }
$tree = Split-Path $PSScriptRoot -Parent
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
New-Item -ItemType Directory -Force $Out | Out-Null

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
function Write-Cmd([string] $from, [string] $to) {
    $text = (Get-Content $from -Raw) -replace "`r?`n", "`r`n"
    [IO.File]::WriteAllText($to, $text, [Text.Encoding]::ASCII)
}

if ($Part -in 'both', 'client') {
    $c = Join-Path $Out 'r1xo-client'
    if ((Test-Path $c) -and (Get-ChildItem $c -Force)) { throw "$c is not empty" }
    foreach ($need in "$Launcher\r1xo.dll", "$Launcher\r1-iips.dll", "$Launcher\r1-version.dll",
                      "$Python\python.exe", "$ModRepo\backend\local_auth\server.py") {
        if (-not (Test-Path $need)) { throw "missing source: $need" }
    }

    Write-Host '=== Staging r1xo-client ==='
    foreach ($file in 'r1xo.dll', 'r1-iips.dll', 'r1-version.dll') { Copy-One "$Launcher\$file" "$c\client\$file" }
    if (Test-Path "$Launcher\r1xo.exe") { Copy-One "$Launcher\r1xo.exe" "$c\client\r1xo.exe" }
    foreach ($doc in 'LICENSE', 'NOTICE.md', 'CHANGELOG.md') {
        if (Test-Path "$ModRepo\$doc") { Copy-One "$ModRepo\$doc" "$c\$doc" }
    }
    if (Test-Path "$Launcher\mods\r1dbg") { Copy-Tree "$Launcher\mods\r1dbg" "$c\mods\r1dbg" }
    foreach ($file in 'r1xo-english.txt', 'iw4_quick_xanims.bin') {
        if (Test-Path "$Launcher\$file") { Copy-One "$Launcher\$file" "$c\client\$file" }
    }
    # Leave game_dir blank so first_run.py prompts for the user's 3.19.26.22 folder (or uses --game-dir / R1_GAME_DIR)
    $ini = (Get-Content "$tree\tools\portable\r1xo.ini" -Raw) -replace '(?m)^game_dir=.*$', 'game_dir='
    [IO.File]::WriteAllText("$c\client\r1xo.ini", ($ini -replace "`r?`n", "`r`n"), [Text.Encoding]::ASCII)

    if ((Test-Path "$GameRef\codoMP_client_shipRetail.exe") -and (Test-Path "$GameRef\codoMP_client_shipRetailBase.dll")) {
        $buildFiles = [ordered]@{}
        foreach ($file in 'codoMP_client_shipRetail.exe', 'codoMP_client_shipRetailBase.dll') {
            $buildFiles["game/$file"] = (Get-FileHash "$GameRef\$file" -Algorithm SHA256).Hash.ToLower()
        }
        [IO.File]::WriteAllText("$c\client\dumps-build.json",
            ([ordered]@{ build = '3.19.26.22 (1649370)'; files = $buildFiles } | ConvertTo-Json))
    }

    Copy-Tree "$ModRepo\backend\local_auth" "$c\backend\local_auth" @('__pycache__') @('*.pyc')
    if (Test-Path "$ModRepo\backend\economy") {
        Copy-Tree "$ModRepo\backend\economy" "$c\backend\economy" @('__pycache__') @('*.pyc')
    }

    Copy-Tree $Python "$c\python" @('include', 'Lib\test', 'Lib\idlelib', 'Lib\tkinter', 'Lib\turtledemo', 'tcl') @('*.pyc', '*.pdb')
    if (Test-Path "$c\python\Lib\EXTERNALLY-MANAGED") { Remove-Item "$c\python\Lib\EXTERNALLY-MANAGED" }
    & uv pip install --offline --quiet --link-mode copy --python "$c\python\python.exe" --target "$c\python\Lib\site-packages" cryptography
    if ($LASTEXITCODE) { throw 'cryptography is not in the local package cache; run once with a network: uv pip download' }

    Copy-One "$tree\tools\portable\first_run.py" "$c\tools\first_run.py"
    Copy-One "$tree\tools\codol_export_c1_keys.py" "$c\tools\codol_export_c1_keys.py"
    Write-Cmd "$tree\tools\portable\play.cmd" "$c\play.cmd"
    Write-Cmd "$tree\tools\portable\stop.cmd" "$c\stop.cmd"

    # Bundle built-in in-process listen server for private match / LAN functionality
    $listenDll = "$tree\bin\r1xo-listen.dll"
    $listenDataSrc = if ($DataRoot) { $DataRoot } else { "$tree\data" }
    $listenPackSrc = @("$listenDataSrc\base\main\r1xo_svr_scripts.iwd", "$listenDataSrc\home-template\common\main\r1xo_svr_scripts.iwd") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ((Test-Path -LiteralPath $listenDll) -and $listenPackSrc) {
        $lRoot = Join-Path $c 'listen'
        Copy-One $listenDll "$lRoot\bin\r1xo-listen.dll"
        Copy-Tree "$tree\config" "$lRoot\config"
        Copy-Tree "$tree\scripts" "$lRoot\scripts" @() @('README*.md')
        Copy-One $listenPackSrc "$lRoot\data\base\main\r1xo_svr_scripts.iwd"
        Copy-One "$tree\tools\botnames.txt" "$lRoot\data\base\main\botnames.txt"
        Copy-One "$tree\config\server.cfg" "$lRoot\data\base\main\server.cfg"
        if (Test-Path "$tree\data\bot_ai\r1xo_map_spatial_priors.bin") {
            Copy-One "$tree\data\bot_ai\r1xo_map_spatial_priors.bin" "$lRoot\data\bot_ai\r1xo_map_spatial_priors.bin"
        }
        & "$c\python\python.exe" -E -s "$tree\tools\gen_server_manifest.py" generate `
            --binary "$lRoot\bin\r1xo-listen.dll" --out "$lRoot\manifest.json" `
            --component r1xo-listen --profile listen --rel-path 'bin/r1xo-listen.dll' --repo $tree
        if ($LASTEXITCODE) { throw 'failed to generate listen/manifest.json' }
        & "$c\python\python.exe" -E -s "$tree\tools\gen_server_manifest.py" verify "$lRoot\manifest.json" `
            --component r1xo-listen --binary-name 'r1xo-listen.dll' --require-scripts
        if ($LASTEXITCODE) { throw 'listen/manifest.json self-verification failed' }
    }
    $clientReadme = @'
# r1xo-client (Call of Duty: Online 3.19.26.22)

> **Pre-release disclaimer:** r1xo is unfinished software under active development, provided "as is" without
> warranty. Features, network compatibility, and local profile formats may be incomplete or change between releases.

Drop-in client runtime and local platform service for your own local **Call of Duty: Online 3.19.26.22** (build
`1649370`) installation. This archive contains **no retail game files** and is not affiliated with, authorized, or
endorsed by Activision or Tencent.

## Usage

- **Recommended (`r1xo Launcher`):** download `r1xo.exe` (`r1xo-launcher`) from https://r1xo.imaginary.network/download
  or https://github.com/team-antimony/r1xo-launcher/releases, install or point it to this client package, and select
  your local `3.19.26.22` game folder on the **Play** tab.
- **Portable script (`play.cmd`):** unzip to a short writable ASCII path (not under `Program Files`) and run `play.cmd`.
  On first run it prompts for your local `3.19.26.22` folder; use `stop.cmd` to stop local services.

See `NOTICE.md` for third-party attributions and `LICENSE` (`GPL-3.0`) for licensing terms.
'@
    [IO.File]::WriteAllText("$c\README.md", ($clientReadme -replace "`r?`n", "`r`n"), [Text.Encoding]::UTF8)

    $cMb = (Get-ChildItem $c -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1MB
    Write-Host ('  done: {0} ({1:N1} MB)' -f $c, $cMb)
    if ($Zip) {
        $z = Join-Path $Out 'r1xo-client.zip'
        if (Test-Path $z) { Remove-Item $z -Force }
        & "$c\python\python.exe" -E -s "$tree\tools\zip_folder.py" $c $z
        if ($LASTEXITCODE) { throw "zip failed: $z" }
    }
}

if ($Part -in 'both', 'server') {
    $sRoot = Join-Path $Out 'r1xo-server'
    $s = Join-Path $sRoot 'server'
    if ((Test-Path $sRoot) -and (Get-ChildItem $sRoot -Force)) { throw "$sRoot is not empty" }
    $dataSrc = if ($DataRoot) { $DataRoot } else { "$tree\data" }
    $packSrc = @("$dataSrc\base\main\r1xo_svr_scripts.iwd", "$dataSrc\home-template\common\main\r1xo_svr_scripts.iwd") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $packSrc) { throw "missing staging data: r1xo_svr_scripts.iwd under $dataSrc (pass -DataRoot)" }
    if (-not (Test-Path -LiteralPath "$tree\scripts\overlay319")) { throw "missing staging data: $tree\scripts\overlay319" }
    # c1_keys.bin is not shipped: the server reads the two key blocks from the hoster's own 3.19 program
    # (codoMP_client_shipRetail.exe, packed or unpacked), and tools\codol_export_c1_keys.py writes a byte-identical
    # file if one is wanted instead.
    if (-not (Test-Path "$tree\bin\r1xo_dedrun.exe")) { throw "missing source: $tree\bin\r1xo_dedrun.exe" }

    Write-Host '=== Staging r1xo-server ==='
    New-Item -ItemType Directory -Force "$s\bin" | Out-Null
    Copy-One "$tree\bin\r1xo_dedrun.exe" "$s\bin\r1xo_dedrun.exe"
    Copy-Tree "$tree\config" "$s\config"
    Copy-Tree "$tree\scripts" "$s\scripts" @() @('README*.md')
    Copy-One "$tree\start-server.sh" "$s\start-server.sh"
    Copy-One "$tree\start-server.ps1" "$s\start-server.ps1"
    foreach ($doc in 'LICENSE', 'NOTICE.md', 'CHANGELOG.md') {
        if (Test-Path "$tree\$doc") { Copy-One "$tree\$doc" "$sRoot\$doc" }
    }

    $skipDataFiles = @('securitykey.bin', 'c1_keys.bin', 'game_admissions.txt', 'qa_cs_types.bin', 'local.json', '*.log', '*.tsv',
                       '*.bk2', 'iw_image_*.iwd', 'iw_imagestripped_*.iwd', 'iw_sound_*.iwd', 'localized_*.iwd')
    foreach ($sub in 'models', 'rawfiles') {
        if (Test-Path "$dataSrc\$sub") { Copy-Tree "$dataSrc\$sub" "$s\data\$sub" @() $skipDataFiles }
    }
    New-Item -ItemType Directory -Force "$s\data\base\main" | Out-Null
    Copy-One $packSrc "$s\data\base\main\r1xo_svr_scripts.iwd"
    Copy-One "$tree\tools\botnames.txt" "$s\data\base\main\botnames.txt"
    Copy-One "$tree\config\server.cfg" "$s\data\base\main\server.cfg"
    if (Test-Path "$tree\data\bot_ai\r1xo_map_spatial_priors.bin") {
        Copy-One "$tree\data\bot_ai\r1xo_map_spatial_priors.bin" "$s\data\bot_ai\r1xo_map_spatial_priors.bin"
    }
    if (Test-Path "$s\data\base\client_shipRetail") { Remove-Item -LiteralPath "$s\data\base\client_shipRetail" -Recurse -Force }
    New-Item -ItemType Directory -Force "$s\data\state\profiles" | Out-Null
    New-Item -ItemType Directory -Force "$s\userraw\scripts" | Out-Null


    $commit = git -C $tree rev-parse --short HEAD
    if (git -C $tree status --porcelain --untracked-files=no) { $commit = "$commit plus uncommitted changes" }
    $serverVersion = (Select-String -Path "$tree\src\sys_cod4defs.h" -Pattern 'R1XO_SERVER_VERSION\s+"([^"]+)"').Matches[0].Groups[1].Value
    Set-Content "$s\VERSION.txt" "r1xo-server $serverVersion (r1xo_dedrun.exe from r1xo-server $commit)"
    $pyManifest = if (Test-Path "$Python\python.exe") { "$Python\python.exe" } else { 'python' }
    & $pyManifest "$tree\tools\gen_server_manifest.py" generate `
        --binary "$s\bin\r1xo_dedrun.exe" --out "$s\manifest.json" `
        --component r1xo-server --version $serverVersion --profile dedicated --rel-path 'bin/r1xo_dedrun.exe' --repo $tree
    if ($LASTEXITCODE) { throw 'failed to generate server/manifest.json' }
    & $pyManifest "$tree\tools\gen_server_manifest.py" verify "$s\manifest.json" --binary "$s\bin\r1xo_dedrun.exe" --version $serverVersion --binary-name 'r1xo_dedrun.exe' --require-scripts
    if ($LASTEXITCODE) { throw 'server/manifest.json self-verification failed' }

    Copy-One "$tree\tools\portable\host.sh" "$sRoot\host.sh"
    Copy-One "$tree\tools\portable\stop.sh" "$sRoot\stop.sh"
    Write-Cmd "$tree\tools\portable\host.cmd" "$sRoot\host.cmd"
    Write-Cmd "$tree\tools\portable\stop.cmd" "$sRoot\stop.cmd"
    $serverReadme = (@'
# r1xo-server __VER__ (Call of Duty: Online 3.19.26.22)

> **Pre-release disclaimer:** r1xo-server is unfinished software under active development, provided "as is" without
> warranty. Gameplay parity, wire protocol compatibility (`r1_compat`), script APIs, and server configuration options
> may be incomplete or change between releases.

Standalone dedicated server (`server/bin/r1xo_dedrun.exe` + hash-verified `server/manifest.json`) for **Call of Duty: Online 3.19.26.22** (build `1649370`).
This archive contains **no retail game files** and is not affiliated with, authorized, or endorsed by Activision or
Tencent. At runtime, the server mounts `.ff` zones and `lf_*.ifs` streamed models directly in memory from your own local
`3.19.26.22` installation (`IIPS\IIPSDownload\*.ifs`) without modifying your game directory. No Python installation is
required.

## Quick start

- **Via r1xo Launcher:** install **r1xo Server** from the launcher's **Releases** tab to enable local private matches
  and one-click server hosting automatically.
- **Standalone Windows (`host.cmd`):**
  1. Extract to a writable ASCII folder (for example `C:\Games\r1xo-server`).
  2. First launch (records your local `3.19.26.22` game directory in `server\data\local.json`):
     ```
     host.cmd -GameDir "D:\Path\To\CODOL_3.19.26.22"
     ```
  3. Subsequent launches:
     - `host.cmd` (multiplayer, `war` on `mp_nuked`, UDP `28962`)
     - `host.cmd -Map mp_raid -Gametype dm -Port 28962`
  4. Run `stop.cmd` to stop server processes started from this folder.
- **Standalone Linux via Wine (`host.sh`):**
  ```
  ./host.sh -GameDir /path/to/CODOL_3.19.26.22
  ```

Documentation: https://r1xo.imaginary.network/install/server
See `NOTICE.md` for third-party attributions and script provenance, and `LICENSE` (`AGPL-3.0-or-later`) for licensing
terms (including AGPLv3 Section 13 network source-offer requirements for modified servers).
'@).Replace('__VER__', $serverVersion)
    [IO.File]::WriteAllText("$sRoot\README.md", ($serverReadme -replace "`r?`n", "`r`n"), [Text.Encoding]::UTF8)

    $sGb = (Get-ChildItem $sRoot -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1GB
    Write-Host ('  done: {0} ({1:N2} GB)' -f $sRoot, $sGb)
    if ($Zip) {
        $z = Join-Path $Out 'r1xo-server.zip'
        if (Test-Path $z) { Remove-Item $z -Force }
        $pyExe = if (Test-Path "$Out\r1xo-client\python\python.exe") { "$Out\r1xo-client\python\python.exe" } else { "$Python\python.exe" }
        & $pyExe -E -s "$tree\tools\zip_folder.py" $sRoot $z
        if ($LASTEXITCODE) { throw "zip failed: $z" }
    }
}
exit 0
