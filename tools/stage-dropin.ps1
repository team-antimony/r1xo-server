<#
    Stages separate drop-in packages for users who already own a clean CoD Online 3.19.26.22 (1649370) installation:

      <Out>\r1xo-client\   launcher, DLLs, local login backend, embedded Python, first_run.py, play.cmd, stop.cmd
      <Out>\r1xo-server\   codoMP_319.exe, configs, scripts, clean server\data\, host.cmd, stop.cmd (no Python needed)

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
    foreach ($need in "$Launcher\r1xo.exe", "$Launcher\r1xo.dll", "$Launcher\r1-iips.dll", "$Launcher\r1-version.dll",
                      "$Python\python.exe", "$ModRepo\backend\local_auth\server.py") {
        if (-not (Test-Path $need)) { throw "missing source: $need" }
    }

    Write-Host '=== Staging r1xo-client ==='
    foreach ($file in 'r1xo.exe', 'r1xo.dll', 'r1-iips.dll', 'r1-version.dll') { Copy-One "$Launcher\$file" "$c\client\$file" }
    if (Test-Path "$Launcher\mods\r1dbg") { Copy-Tree "$Launcher\mods\r1dbg" "$c\mods\r1dbg" }
    foreach ($file in 'r1_english_319.txt', 'custom_localization.txt', 'iw4_quick_xanims.bin') {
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

    Copy-Tree $Python "$c\python" @('include', 'Lib\test', 'Lib\idlelib', 'Lib\tkinter', 'Lib\turtledemo', 'tcl') @('*.pyc', '*.pdb')
    if (Test-Path "$c\python\Lib\EXTERNALLY-MANAGED") { Remove-Item "$c\python\Lib\EXTERNALLY-MANAGED" }
    & uv pip install --offline --quiet --link-mode copy --python "$c\python\python.exe" --target "$c\python\Lib\site-packages" cryptography
    if ($LASTEXITCODE) { throw 'cryptography is not in the local package cache; run once with a network: uv pip download' }

    Copy-One "$tree\tools\portable\first_run.py" "$c\tools\first_run.py"
    Copy-One "$tree\tools\codol_export_c1_keys.py" "$c\tools\codol_export_c1_keys.py"
    Write-Cmd "$tree\tools\portable\play.cmd" "$c\play.cmd"
    Write-Cmd "$tree\tools\portable\stop.cmd" "$c\stop.cmd"
    $clientReadme = @'
# r1xo-client (CoD Online 3.19.26.22)

Drop-in client, launcher, and local login service for a clean retail CoD Online 3.19.26.22 (1649370) installation.
No game files are included in this archive.

## First-time setup

1. Unzip to a short ASCII path (for example `C:\Games\r1xo`). Do not put it under Program Files.
2. Run `play.cmd`. On the first run it asks for the path to your clean `3.19.26.22` game folder (or pass
   `python\python.exe -E -s tools\first_run.py --game-dir "D:\Path\To\CODOL_3.19.26.22"`).
3. Start the game from the `r1xo` launcher.
4. Optional: unzip `r1xo-server` into the **same** folder to enable in-game private/hosted matches (`devmap` / Custom Game).

Use `stop.cmd` to stop all processes started from this folder.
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
    if (-not (Test-Path "$tree\bin\codoMP_319.exe")) { throw "missing source: $tree\bin\codoMP_319.exe" }

    Write-Host '=== Staging r1xo-server ==='
    New-Item -ItemType Directory -Force "$s\bin" | Out-Null
    Copy-One "$tree\bin\codoMP_319.exe" "$s\bin\codoMP_319.exe"
    Copy-Tree "$tree\config" "$s\config"
    Copy-Tree "$tree\scripts" "$s\scripts" @() @('README*.md')
    Copy-One "$tree\start-server.sh" "$s\start-server.sh"
    foreach ($file in 'start-server.ps1', 'START-PRIVATE.cmd', 'License.md', 'copying.md', 'Copyright.md') {
        Copy-One "$tree\$file" "$s\$file"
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
    if (Test-Path "$s\data\base\client_shipRetail") { Remove-Item -LiteralPath "$s\data\base\client_shipRetail" -Recurse -Force }
    New-Item -ItemType Directory -Force "$s\data\state\profiles" | Out-Null
    New-Item -ItemType Directory -Force "$s\userraw\scripts" | Out-Null


    $commit = git -C $tree rev-parse --short HEAD
    if (git -C $tree status --porcelain --untracked-files=no) { $commit = "$commit plus uncommitted changes" }
    $serverVersion = (Select-String -Path "$tree\src\sys_cod4defs.h" -Pattern 'R1_SERVER_VERSION\s+"([^"]+)"').Matches[0].Groups[1].Value
    Set-Content "$s\VERSION.txt" "r1xo-server $serverVersion (codoMP_319.exe from r1-server-319 $commit)"

    Copy-One "$tree\tools\portable\host.sh" "$sRoot\host.sh"
    Copy-One "$tree\tools\portable\stop.sh" "$sRoot\stop.sh"
    Write-Cmd "$tree\tools\portable\host.cmd" "$sRoot\host.cmd"
    Write-Cmd "$tree\tools\portable\stop.cmd" "$sRoot\stop.cmd"
    Copy-One "$tree\tools\portable\EXCEPTIONS.md" "$sRoot\EXCEPTIONS.md"
    $serverReadme = @'
# r1xo-server (CoD Online 3.19.26.22)

Drop-in dedicated server (`codoMP_319.exe`) for a clean retail CoD Online 3.19.26.22 (1649370) installation.
Works directly against a stock IIPS-only installation (`IIPS\IIPSDownload\ff_*.ifs`), extracting only the `.ff`
zones it needs on demand into `server\data\cache\zones\`. No Python required.

## First-time setup

1. Unzip to a short ASCII path (for example `C:\Games\r1xo-server`), or merge into your `r1xo-client` folder.
2. First launch (saves your 3.19.26.22 game folder into `server\data\local.json`):
   ```
   host.cmd -GameDir "C:\Path\To\CODOL_3.19.26.22"
   ```
3. Subsequent launches:
   - `host.cmd` (multiplayer, `war` on `mp_nuked`, UDP 28962)
   - `host.cmd -Map mp_raid -Gametype dm`
   - Zombies (`-Mode zm`) is not supported yet: the ZM constant-configstring set is not shipped.
4. Use `stop.cmd` to stop all servers started from this folder.
'@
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
