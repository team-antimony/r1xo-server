<#
    Migrates an existing legacy r1-server-319 data\ directory in-place to the unified version-free layout:

      data\base\                 17 base zones (tools\portable\server-zones.txt), iw_model_*.iwd, iw_config_00.iwd, c1_keys.bin
      data\scripts\              base server GSC scripts (was scripts-1.1.1.13\)
      data\zones-compat\         4 fallback common zones (was zones-qa-3.3.3.3\)
      data\models\               decoded 3.19 streamed models (was zm\models-319\)
      data\rawfiles\             40 server rawfiles (was playeranim-319\)
      data\home-template\common\main\  deduplicated r1xo_svr_scripts.iwd & botnames.txt
      data\home-template\{mp,zm}\      mode-specific animtrees / rawfiles
      data\overlays\r1dbg\       debug GSC overlay
      data\cache\zones\          runtime on-demand IIPS .ff cache
      data\state\, data\home\, data\local.json

    Idempotent: safe to re-run (e.g. after stopping a running codoMP_319.exe that held data\base-1.1.1.13 open).
    Pass -KeepLegacy to leave old legacy folders untouched instead of removing them after verification.
#>
param(
    [switch] $KeepLegacy
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $root 'data'
if (-not (Test-Path -LiteralPath $data)) { throw "missing $data" }

function Copy-Tree([string] $from, [string] $to, [string[]] $skipDirs = @(), [string[]] $skipFiles = @()) {
    $options = @('/E', '/R:1', '/W:1', '/NP', '/NFL', '/NDL', '/NJH', '/NJS')
    if ($skipDirs) { $options += '/XD'; $options += $skipDirs | ForEach-Object { Join-Path $from $_ } }
    if ($skipFiles) { $options += '/XF'; $options += $skipFiles }
    robocopy $from $to @options | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $from -> $to" }
}
function Copy-One([string] $from, [string] $to) {
    New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to -Force
}

$zones = @(Get-Content "$root\tools\portable\server-zones.txt" | Where-Object { $_ -and $_ -notmatch '^#' })

# 1. base\ (from base-1.1.1.13\)
if ((Test-Path "$data\base-1.1.1.13") -and -not (Test-Path "$data\base\c1_keys.bin")) {
    Write-Host 'Migrating base-1.1.1.13 -> base (filtered)'
    $skipBase = @('*.log', '*.bk2', 'iw_image_*.iwd', 'iw_imagestripped_*.iwd', 'iw_sound_*.iwd', 'localized_*.iwd')
    Copy-One "$data\base-1.1.1.13\c1_keys.bin" "$data\base\c1_keys.bin"
    Copy-Tree "$data\base-1.1.1.13\main" "$data\base\main" @('video', 'downloaded_video', 'demo') $skipBase
    foreach ($z in $zones | Where-Object { $_ -like 'base/*' }) {
        $rel = $z.Substring('base/'.Length).Replace('/', '\')
        $src = Join-Path "$data\base-1.1.1.13" $rel
        if (-not (Test-Path -LiteralPath $src)) { throw "missing base zone: $src" }
        Copy-One $src (Join-Path "$data\base" $rel)
    }
}

# 2. scripts\ (from scripts-1.1.1.13\)
if ((Test-Path "$data\scripts-1.1.1.13") -and -not (Test-Path "$data\scripts")) {
    Write-Host 'Migrating scripts-1.1.1.13 -> scripts'
    Move-Item -LiteralPath "$data\scripts-1.1.1.13" -Destination "$data\scripts"
}

# 3. zones-compat\ (from zones-qa-3.3.3.3\)
if ((Test-Path "$data\zones-qa-3.3.3.3") -and -not (Test-Path "$data\zones-compat\common_mp.ff")) {
    Write-Host 'Migrating zones-qa-3.3.3.3 -> zones-compat (4 zones)'
    foreach ($z in $zones | Where-Object { $_ -like 'zones-compat/*' }) {
        $rel = $z.Substring('zones-compat/'.Length).Replace('/', '\')
        $src = Join-Path "$data\zones-qa-3.3.3.3" $rel
        if (-not (Test-Path -LiteralPath $src)) { throw "missing compat zone: $src" }
        Copy-One $src (Join-Path "$data\zones-compat" $rel)
    }
}

# 4. models\ (from zm\models-319\)
if ((Test-Path "$data\zm\models-319") -and -not (Test-Path "$data\models")) {
    Write-Host 'Migrating zm\models-319 -> models'
    Move-Item -LiteralPath "$data\zm\models-319" -Destination "$data\models"
}

# 5. rawfiles\ (40 server rawfiles from playeranim-319\)
$raw319Files = @(
    'mp\playeranim_defines.script', 'mp\playeranim.script', 'mp\playeranimtypes.txt',
    'animtrees\multiplayer.atr', 'animtrees\destructibles.atr', 'animtrees\dog.atr',
    'animtrees\fxanim_props.atr', 'animtrees\animated_props.atr', 'animtrees\vehicles.atr',
    'info\bullet_penetration_mp', 'info\mp_lochit_dmgtable',
    'radiant\keys.txt', 'vehicle\default_accel.graph'
)
if ((Test-Path "$data\playeranim-319") -and -not (Test-Path "$data\rawfiles\mp\playeranim.script")) {
    Write-Host 'Migrating playeranim-319 -> rawfiles (40 files)'
    foreach ($rf in $raw319Files) {
        $src = "$data\playeranim-319\$rf"
        if (-not (Test-Path -LiteralPath $src)) { throw "missing rawfile: $src" }
        Copy-One $src "$data\rawfiles\$rf"
    }
    Copy-Tree "$data\playeranim-319\shock" "$data\rawfiles\shock"
}

# 6. Deduplicate home-template\common\main\ (and migrate the old compat pack name)
foreach ($d in "$data\home-template\common\main", "$data\home-template\mp\main", "$data\home-template\zm\main") {
    $old = Join-Path $d 'sh1x_svr_scripts.iwd'
    $new = Join-Path $d 'r1xo_svr_scripts.iwd'
    if ((Test-Path -LiteralPath $old) -and -not (Test-Path -LiteralPath $new)) { Move-Item -LiteralPath $old -Destination $new }
}
if ((Test-Path "$data\home-template\mp\main\r1xo_svr_scripts.iwd") -and -not (Test-Path "$data\home-template\common\main\r1xo_svr_scripts.iwd")) {
    Write-Host 'Deduplicating home-template\common\main'
    Copy-Tree "$data\home-template\mp\main" "$data\home-template\common\main"
}

# Verify unified layout before removing legacy folders
foreach ($z in $zones) {
    if (-not (Test-Path -LiteralPath "$data\$($z.Replace('/', '\'))")) { throw "verification failed: missing $data\$z" }
}
foreach ($rf in $raw319Files) {
    if (-not (Test-Path -LiteralPath "$data\rawfiles\$rf")) { throw "verification failed: missing $data\rawfiles\$rf" }
}
foreach ($req in "$data\base\c1_keys.bin", "$data\scripts", "$data\models",
                 "$data\rawfiles\shock", "$data\home-template\common\main\r1xo_svr_scripts.iwd") {
    if (-not (Test-Path -LiteralPath $req)) { throw "verification failed: missing $req" }
}
Write-Host 'Verified unified data\ layout.'

if (-not $KeepLegacy) {
    $legacy = @(
        "$data\home-template\mp\main",
        "$data\home-template\zm\main",
        "$data\scripts-1.1.1.13",
        "$data\zones-qa-3.3.3.3",
        "$data\models-qa-3.3.3.3",
        "$data\zm",
        "$data\playeranim-319",
        "$data\zones-319-maps",
        "$data\base-1.1.1.13"
    )
    $locked = @()
    foreach ($dir in $legacy) {
        if (Test-Path -LiteralPath $dir) {
            try {
                Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction Stop
                Write-Host "  removed legacy: $dir"
            } catch {
                $locked += $dir
                Write-Warning "  could not remove $dir (in use by a running server?): $($_.Exception.Message)"
            }
        }
    }
    if ($locked.Count -gt 0) {
        Write-Warning "Re-run tools\unify-data.ps1 after stopping running codoMP_319.exe processes to clean up remaining legacy folders."
    }
}
exit 0
