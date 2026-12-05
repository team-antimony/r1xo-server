<#
    Fills r1xo-server's data\ folder (git-ignored) with everything codoMP_319 needs from outside this directory,
    apart from the 3.19 client itself, which the server keeps reading in place (IIPS zones, usermaps, the client's table dumps).

    data\ holds game files, key material and private extracts. It must never be committed or published.

      tools\import-data.ps1 -GameDir <3.19 client> -CompatPack r1xo_c1_compat.zip -R1xo <r1xo client folder>
                            -StateDir <old server state folder>

      tools\import-data.ps1 -GameDir <3.19 client> -Client1113 <1.1.1.13 client> -Scripts1113 <codol_rawfiles>
                            -R1xo <r1xo client folder> (alias -R1Mod) -StateDir <old server state folder>   (builds the pack instead)

    -CompatPack replaces the 1.1.1.13 install: it holds that client's model IWDs, GSC baseline, rawfile
    fallback and home template, produced once by tools\codol_build_compat_pack.ps1. With it, a
    3.19.26.22 install is the only game input. It carries no zones; 3.19 supplies those from IIPS. -R1xo (alias -R1Mod) and -StateDir are optional: they add the r1dbg overlay,
    the 3.19 Atlas rawfiles/models, a shared login key, and migrate player state from an old server folder.

    3.19 zones are read from the client's IIPS set in place; no QA zone directory is imported.
    data\base\c1_keys.bin is copied from the 1.1.1.13 client when present, otherwise exported from the 3.19
    program (tools\codol_export_c1_keys.py): every 3.19.26.22 build carries the same two key blocks.
    -StateDir is the old codol-dw\state folder: qa_cs_types.bin and the old server homes (sh1x_home_codomp319,
    _zm, _private). Run again to refresh. Player state in data\ (profiles, progress) is only replaced by a newer file.
#>
param(
    [Parameter(Mandatory)] [string] $GameDir,
    [string] $CompatPack = '',
    [string] $Client1113 = '',
    [string] $Scripts1113 = '',
    [Alias('R1Mod')]
    [string] $R1xo = '',
    [string] $StateDir = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $root 'data'
if ($CompatPack) {
    Need $CompatPack | Out-Null
} elseif (-not $Client1113 -or -not $Scripts1113) {
    throw 'give -CompatPack <r1xo_c1_compat.zip>, or both -Client1113 and -Scripts1113 for a 1.1.1.13 install'
}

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

Write-Host 'model/config archives and server scripts'
if ($CompatPack) {
    # the pack is a zip written by tools\codol_build_compat_pack.ps1: base\main, scripts, home-template
    $expand = Join-Path ([IO.Path]::GetTempPath()) ('r1xo-compat-' + [guid]::NewGuid().ToString('N'))
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($CompatPack, $expand)
        foreach ($part in 'base\main', '319ref', '319dump', 'scripts') {
            if (-not (Test-Path -LiteralPath "$expand\$part")) { throw "compat pack is missing $part" }
            Copy-Tree "$expand\$part" "$data\$part"
        }
        if (Test-Path -LiteralPath "$expand\home-template") {
            Copy-Tree "$expand\home-template" "$data\home-template"
        } else {
            Write-Host '  compat pack has no home-template: bots lose the script IWD and waypoints'
        }
    } finally { Remove-Item -LiteralPath $expand -Recurse -Force -ErrorAction SilentlyContinue }
} else {
    # only the archives the server mounts: a client folder also carries other programs' files
    New-Item -ItemType Directory -Force "$data\base\main" | Out-Null
    foreach ($pattern in 'iw_config_*.iwd', 'iw_model_*.iwd') {
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Client1113 'main') -File -Filter $pattern) {
            Copy-One $file.FullName "$data\base\main\$($file.Name)"
        }
    }
    $keys = Join-Path $Client1113 'c1_keys.bin'
    if (Test-Path -LiteralPath $keys) {
        Copy-One $keys "$data\base\c1_keys.bin"
    } else {
        # a 1.1.1.13 install does not ship c1_keys.bin: export it from the 3.19 program, which carries the same two
        # key blocks (tools\codol_export_c1_keys.py); no manual step and no C1.exe needed for the keys.
        $carrier = Join-Path $GameDir 'codoMP_client_shipRetail.exe'
        $py = Get-Command python -ErrorAction SilentlyContinue
        $pyArgs = @('-E', '-s')
        if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue; $pyArgs = @('-3', '-E', '-s') }
        if (-not $py) {
            throw "no c1_keys.bin in $Client1113 and no python on PATH: run tools\codol_export_c1_keys.py `"$carrier`" `"$data\base\c1_keys.bin`""
        }
        Write-Host "  $carrier -> $data\base\c1_keys.bin"
        & $py.Source @pyArgs (Join-Path $PSScriptRoot 'codol_export_c1_keys.py') $carrier "$data\base\c1_keys.bin"
        if ($LASTEXITCODE) { throw 'c1_keys.bin export failed' }
    }
    Copy-Tree $Scripts1113 "$data\scripts"
    if (-not (Test-Path "$data\319ref")) {
        Write-Host '  319ref: no source in a direct build; use -CompatPack or copy data\319ref'
    }
}

# The mounted C1 challenge table's zm_* rows and the developer-only playerConnectedTest probe are fixed the same
# way in a direct compat-pack build; tools\codol_patch_scripts.ps1 is the one copy.
. (Join-Path $PSScriptRoot 'codol_patch_scripts.ps1')
Update-ServerScripts (Join-Path $data 'scripts')

if (Test-Path "$data\base\client_shipRetail") {
    Remove-Item -LiteralPath "$data\base\client_shipRetail" -Recurse -Force
    Write-Host 'removed stale base\client_shipRetail zones (3.19 IIPS supplies them)'
}
Write-Host 'legacy QA fallback zones: skipped (3.19 IIPS zones are read in place)'

Write-Host 'script overlay and 3.19 rawfiles (40 server files)'
$r1dbg = ''
if ($R1xo) {
    $r1dbg = "$R1xo\build\bin\Win32\Release\mods\r1dbg"
    if (-not (Test-Path $r1dbg)) { $r1dbg = "$R1xo\mods\r1dbg" }
}
if ($r1dbg -and (Test-Path $r1dbg)) {
    Copy-Tree $r1dbg "$data\overlays\r1dbg"
} else {
    Write-Host '  r1dbg overlay: not present, skipped'
}
Write-Host 'streamed 3.19 models'
if ($R1xo -and (Test-Path "$R1xo\private\models319")) {
    Copy-Tree "$R1xo\private\models319" "$data\models"
} else {
    Write-Host '  not present, skipped (lf_*.ifs decode in memory)'
}

Write-Host 'server home templates (deduplicated common\main\)'
if ($StateDir) {
    $homes = @{ mp = 'sh1x_home_codomp319'; zm = 'sh1x_home_codomp319_zm' }
    Copy-One (Join-Path $StateDir 'sh1x_home_codomp319\main\sh1x_svr_scripts.iwd') "$data\home-template\common\main\r1xo_svr_scripts.iwd"
    Copy-One (Join-Path $StateDir 'sh1x_home_codomp319\main\botnames.txt') "$data\home-template\common\main\botnames.txt"
    foreach ($mode in $homes.Keys) {
        $old = Join-Path $StateDir $homes[$mode]
        $new = "$data\home-template\$mode"
        foreach ($sub in 'codol_animtrees', 'codol_rawfiles') {
            if (Test-Path "$old\$sub") { Copy-Tree "$old\$sub" "$new\$sub" }
        }
    }
} elseif (-not (Test-Path "$data\home-template\common\main\r1xo_svr_scripts.iwd")) {
    Write-Host '  home template: no -StateDir and no copy in the compatibility pack; bots lose their script pack'
} else {
    Write-Host '  home template: kept from the compatibility pack'
}

Write-Host 'state (only a newer file replaces player state in data\)'
# the key the server shares with the login backend; the backend's copy is the original
if ($R1xo -and (Test-Path "$R1xo\backend\state\securitykey.bin")) {
    Copy-One "$R1xo\backend\state\securitykey.bin" "$data\state\securitykey.bin"
} elseif (-not (Test-Path "$data\state\securitykey.bin")) {
    New-Item -ItemType Directory -Force "$data\state" | Out-Null
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $key = New-Object byte[] 16
    $rng.GetBytes($key)
    $rng.Dispose()
    [IO.File]::WriteAllBytes("$data\state\securitykey.bin", $key)
    Write-Host '  login key: generated a new 16-byte key (no -R1xo)'
}
New-Item -ItemType Directory -Force "$data\state\profiles" | Out-Null
if ($StateDir -and (Test-Path "$StateDir\profiles")) {
    Copy-Tree "$StateDir\profiles" "$data\state\profiles" @('/XO', '/XF', 'match_report.*')
}
$progress = @{ mp = 'sh1x_home_codomp319'; zm = 'sh1x_home_codomp319_zm'; 'private-28970' = 'sh1x_home_codomp319_private' }
if ($StateDir) {
    foreach ($name in $progress.Keys) {
        $old = Join-Path $StateDir "$($progress[$name])\codol_progress"
        if (Test-Path $old) { Copy-Tree $old "$data\home\$name\codol_progress" @('/XO') }
    }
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
