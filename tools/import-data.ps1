<#
    Fills r1-server's data\ folder (git-ignored) with everything codoMP_319 needs from outside this directory,
    apart from the 3.19 client itself, which the server keeps reading in place (zones, usermaps, r1-mod's dumps).

    data\ holds game files, key material and private extracts. It must never be committed or published.

      tools\import-data.ps1 -GameDir <3.19 client> -Client1113 <1.1.1.13 client> -Scripts1113 <codol_rawfiles>
                            -QaZones <QA 3.3.3.3 client_shipRetail\chinese> -R1Mod <r1-mod folder>
                            -StateDir <old server state folder>

    -StateDir is the old codol-dw\state folder: qa_cs_types.bin and the old server homes (sh1x_home_codomp319,
    _zm, _private). Run again to refresh. Player state in data\ (profiles, progress) is only replaced by a newer file.
#>
param(
    [Parameter(Mandatory)] [string] $GameDir,
    [Parameter(Mandatory)] [string] $Client1113,
    [Parameter(Mandatory)] [string] $Scripts1113,
    [Parameter(Mandatory)] [string] $QaZones,
    [Parameter(Mandatory)] [string] $R1Mod,
    [Parameter(Mandatory)] [string] $StateDir
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $root 'data'

function Need([string] $path) {
    if (-not (Test-Path -LiteralPath $path)) { throw "missing source: $path" }
    $path
}
function Copy-Tree([string] $from, [string] $to, [string[]] $extra = @()) {
    Need $from | Out-Null
    Write-Host "  $from -> $to"
    robocopy $from $to /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS @extra | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $from" }
}
function Copy-One([string] $from, [string] $to) {
    Need $from | Out-Null
    New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to -Force
}

Need (Join-Path $GameDir 'client_shipRetail\chinese') | Out-Null
New-Item -ItemType Directory -Force $data | Out-Null

Write-Host '1.1.1.13 base and server scripts'
Copy-Tree (Join-Path $Client1113 'client_shipRetail') "$data\base-1.1.1.13\client_shipRetail"
Copy-Tree (Join-Path $Client1113 'main') "$data\base-1.1.1.13\main" @('/XF', '*.log')
Copy-One (Join-Path $Client1113 'c1_keys.bin') "$data\base-1.1.1.13\c1_keys.bin"
Copy-Tree $Scripts1113 "$data\scripts-1.1.1.13"

Write-Host 'QA zones and decoded 3.19 map zones'
Copy-Tree $QaZones "$data\zones-qa-3.3.3.3" @('*.ff')
# QA's loose streamed models, <game>\main\models beside <game>\client_shipRetail\<language>
Copy-Tree (Join-Path (Split-Path (Split-Path $QaZones -Parent) -Parent) 'main\models') "$data\models-qa-3.3.3.3"
Copy-Tree "$R1Mod\private\zones319_ifs" "$data\zones-319-maps"

Write-Host 'script overlay and 3.19 player animation files'
$r1dbg = "$R1Mod\build\bin\Win32\Release\mods\r1dbg"
if (-not (Test-Path $r1dbg)) { $r1dbg = "$R1Mod\mods\r1dbg" }
Copy-Tree $r1dbg "$data\overlays\r1dbg"
Copy-Tree "$R1Mod\build\atlas319_data\rawfiles" "$data\playeranim-319"

Write-Host 'streamed 3.19 models'
Copy-Tree "$R1Mod\private\models319" "$data\zm\models-319"

Write-Host 'server home templates'
$homes = @{ mp = 'sh1x_home_codomp319'; zm = 'sh1x_home_codomp319_zm' }
foreach ($mode in $homes.Keys) {
    $old = Join-Path $StateDir $homes[$mode]
    $new = "$data\home-template\$mode"
    Copy-One "$old\main\sh1x_svr_scripts.iwd" "$new\main\sh1x_svr_scripts.iwd"
    Copy-One "$old\main\botnames.txt" "$new\main\botnames.txt"
    foreach ($sub in 'codol_animtrees', 'codol_rawfiles') {
        if (Test-Path "$old\$sub") { Copy-Tree "$old\$sub" "$new\$sub" }
    }
}

Write-Host 'state (only a newer file replaces player state in data\)'
# the key the server shares with the login backend; the backend's copy is the original
Copy-One "$R1Mod\backend\state\securitykey.bin" "$data\state\securitykey.bin"
New-Item -ItemType Directory -Force "$data\state\profiles" | Out-Null
if (Test-Path "$StateDir\profiles") {
    Copy-Tree "$StateDir\profiles" "$data\state\profiles" @('/XO', '/XF', 'match_report.*')
}
$progress = @{ mp = 'sh1x_home_codomp319'; zm = 'sh1x_home_codomp319_zm'; 'private-28970' = 'sh1x_home_codomp319_private' }
foreach ($name in $progress.Keys) {
    $old = Join-Path $StateDir "$($progress[$name])\codol_progress"
    if (Test-Path $old) { Copy-Tree $old "$data\home\$name\codol_progress" @('/XO') }
}

# recorded relative to this server folder; a client on another drive has no relative form
$game = (Resolve-Path -LiteralPath $GameDir).ProviderPath.TrimEnd('\')
if ([IO.Path]::GetPathRoot($game) -eq [IO.Path]::GetPathRoot($root)) {
    $from = New-Object Uri("$root\")
    $game = [Uri]::UnescapeDataString($from.MakeRelativeUri((New-Object Uri($game))).ToString()).Replace('/', '\')
}
@{ GameDir = $game } | ConvertTo-Json | Set-Content "$data\local.json"
Write-Host "done. 3.19 client: $GameDir (recorded in data\local.json as $game)"
exit 0   # robocopy's "files were copied" code must not become the script's
