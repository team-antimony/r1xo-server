<#
    Fills r1xo-server's data\ folder (git-ignored) with everything codoMP_319 needs from outside this directory,
    apart from the 3.19 client itself, which the server keeps reading in place (IIPS zones, usermaps, r1-mod's dumps).

    data\ holds game files, key material and private extracts. It must never be committed or published.

      tools\import-data.ps1 -GameDir <3.19 client> -Client1113 <1.1.1.13 client> -Scripts1113 <codol_rawfiles>
                            [-QaZones <QA 3.3.3.3 client_shipRetail\chinese>] -R1Mod <r1-mod folder>
                            -StateDir <old server state folder>

    -QaZones is optional: 3.19 zones are read from the client's IIPS set in place, so only the legacy QA
    fallbacks (-QaModels / -QaAnimTrees at run time) ever look at zones-compat\.
    -StateDir is the old codol-dw\state folder: qa_cs_types.bin and the old server homes (sh1x_home_codomp319,
    _zm, _private). Run again to refresh. Player state in data\ (profiles, progress) is only replaced by a newer file.
#>
param(
    [Parameter(Mandatory)] [string] $GameDir,
    [Parameter(Mandatory)] [string] $Client1113,
    [Parameter(Mandatory)] [string] $Scripts1113,
    [string] $QaZones = '',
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

if (-not (Test-Path (Join-Path $GameDir 'client_shipRetail\chinese')) -and
    -not (Test-Path (Join-Path $GameDir 'IIPS\IIPSDownload'))) {
    throw "not a 3.19 client folder (missing client_shipRetail\chinese and IIPS\IIPSDownload): $GameDir"
}
New-Item -ItemType Directory -Force $data | Out-Null

Write-Host 'base zones, model/config archives, keys, and server scripts'
$skipBaseFiles = @('*.log', '*.bk2', 'iw_image_*.iwd', 'iw_imagestripped_*.iwd', 'iw_sound_*.iwd', 'localized_*.iwd')
Copy-Tree (Join-Path $Client1113 'client_shipRetail') "$data\base\client_shipRetail"
Copy-Tree (Join-Path $Client1113 'main') "$data\base\main" (@('/XD', 'video', 'downloaded_video', 'demo', '/XF') + $skipBaseFiles)
Copy-One (Join-Path $Client1113 'c1_keys.bin') "$data\base\c1_keys.bin"
Copy-Tree $Scripts1113 "$data\scripts"

# The mounted C1 challenge table ends with zm_* rows. _missions::buildChallegeInfo asserts every
# row starts ch_/pr_ and dies on the first zm row, which aborts rank/challenge init on every MP
# map (qconsole 2026-12-03). The zm rows belong to _zombiemode_challenges; skip them here.
$missions = Join-Path $data 'scripts\maps\mp\gametypes\_missions.gsc'
if (Test-Path -LiteralPath $missions) {
    $text = [IO.File]::ReadAllText($missions)
    $old = 'assertEx( isSubStr( refString, "ch_" ) || isSubStr( refString, "pr_" ), "Invalid challenge name: " + refString + " found in " + tableName );'
    $loop = $text.IndexOf('for ( index = 1; refString != ""; index++ )')
    $pos = if ($loop -ge 0) { $text.IndexOf($old, $loop) } else { -1 }
    if ($pos -ge 0) {
        $new = "`t`tif ( !isSubStr( refString, `"ch_`" ) && !isSubStr( refString, `"pr_`" ) )`r`n`t`t{`r`n`t`t`trefString = tableLookupByRow( tableName, index, CH_REF_COL );`r`n`t`t`tcontinue;`r`n`t`t}"
        $text = $text.Substring(0, $pos) + $new + $text.Substring($pos + $old.Length)
        [IO.File]::WriteAllText($missions, $text)
        Write-Host '  patched _missions.gsc: skip non-MP challenge rows'
    }
}

# _teams.gsc's developer-only playerConnectedTest reads getPlayerData("experience") for every
# level player. Bots and unbound test clients have no secure profile, so developer 1 floods the
# log with a script error. Gate the probe behind an opt-in dvar; the function stays available.
$teams = Join-Path $data 'scripts\maps\mp\gametypes\_teams.gsc'
if (Test-Path -LiteralPath $teams) {
    $text = [IO.File]::ReadAllText($teams)
    if ($text.Contains('thread playerConnectedTest();') -and
        -not $text.Contains('scr_playerConnectedTest')) {
        $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
        $old = "`tthread playerConnectedTest();"
        $new = "`tif ( getdvarint( `"scr_playerConnectedTest`" ) == 1 )${nl}`t`tthread playerConnectedTest();"
        [IO.File]::WriteAllText($teams, $text.Replace($old, $new))
        Write-Host '  patched _teams.gsc: playerConnectedTest is opt-in'
    }
}

if ($QaZones) {
    Write-Host 'legacy QA fallback zones (filtered to portable\server-zones.txt)'
    Copy-Tree $QaZones "$data\zones-compat" @('*.ff')
} else {
    Write-Host 'legacy QA fallback zones: skipped (3.19 IIPS zones are read in place)'
}
$zones = @(Get-Content "$root\tools\portable\server-zones.txt" | Where-Object { $_ -and $_ -notmatch '^#' })
foreach ($dir in 'base', 'zones-compat') {
    if (-not (Test-Path "$data\$dir")) { continue }
    Get-ChildItem "$data\$dir" -Recurse -File -Filter *.ff |
        Where-Object { ($_.FullName.Substring("$data\".Length).Replace('\', '/')) -notin $zones } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName }
}
foreach ($zone in $zones) { if (-not (Test-Path "$data\$zone")) { throw "a needed zone is missing: $zone" } }

Write-Host 'script overlay and 3.19 rawfiles (40 server files)'
$r1dbg = "$R1Mod\build\bin\Win32\Release\mods\r1dbg"
if (-not (Test-Path $r1dbg)) { $r1dbg = "$R1Mod\mods\r1dbg" }
Copy-Tree $r1dbg "$data\overlays\r1dbg"
$raw319Files = @(
    'mp\playeranim_defines.script', 'mp\playeranim.script', 'mp\playeranimtypes.txt',
    'animtrees\multiplayer.atr', 'animtrees\destructibles.atr', 'animtrees\dog.atr',
    'animtrees\fxanim_props.atr', 'animtrees\animated_props.atr', 'animtrees\vehicles.atr',
    'info\bullet_penetration_mp', 'info\mp_lochit_dmgtable',
    'radiant\keys.txt', 'vehicle\default_accel.graph'
)
foreach ($rawFile in $raw319Files) {
    Copy-One "$R1Mod\build\atlas319_data\rawfiles\$rawFile" "$data\rawfiles\$rawFile"
}
Copy-Tree "$R1Mod\build\atlas319_data\rawfiles\shock" "$data\rawfiles\shock"

Write-Host 'streamed 3.19 models'
Copy-Tree "$R1Mod\private\models319" "$data\models"

Write-Host 'server home templates (deduplicated common\main\)'
$homes = @{ mp = 'sh1x_home_codomp319'; zm = 'sh1x_home_codomp319_zm' }
Copy-One (Join-Path $StateDir 'sh1x_home_codomp319\main\sh1x_svr_scripts.iwd') "$data\home-template\common\main\sh1x_svr_scripts.iwd"
Copy-One (Join-Path $StateDir 'sh1x_home_codomp319\main\botnames.txt') "$data\home-template\common\main\botnames.txt"
foreach ($mode in $homes.Keys) {
    $old = Join-Path $StateDir $homes[$mode]
    $new = "$data\home-template\$mode"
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
