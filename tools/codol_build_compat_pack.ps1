<#
    Builds r1xo_c1_compat.zip: the 1.1.1.13-derived files the server needs, so that no 1.1.1.13 install is needed
    again. Publish the zip with a release and every later checkout imports with

      tools\import-data.ps1 -CompatPack r1xo_c1_compat.zip -GameDir <3.19 client> -R1xo <r1xo client checkout>
                            -StateDir <old server state folder>

    Build it directly from a 1.1.1.13 install and the GSC tree (one command, no data\ needed):

      tools\codol_build_compat_pack.ps1 -Client1113 <1.1.1.13 client> -Scripts <codol_rawfiles>
                                        -Out r1xo_c1_compat.zip

    or rebuild it from a data\ folder that import-data.ps1 already filled:

      tools\codol_build_compat_pack.ps1 [-Data <repo>\data] [-Out r1xo_c1_compat.zip]

    The pack holds exactly:
      base\client_shipRetail\chinese\  the 1.1.1.13 base zones the server mounts as fallbacks
      base\main\*.iwd                  the 1.1.1.13 iw_model_*.iwd / iw_config_00.iwd archives
      scripts\                         the 1.1.1.13 GSC baseline, with the two server fixes applied
      319raw\                          rawfiles the retained parsers read by name when no zones are mounted
                                       (hitloc table, bullet penetration, gametype text)
      home-template\                   server home template: script IWD, bot names, anim trees and rawfiles
      PROVENANCE.txt                   zone magic/version, per-file digests, script-tree roots

    These are version-locked: the zone loader reads fastfile 334 (1.1.1.13) and 423 (QA), not another build's
    archives, and the GSC tree and model IWDs carry 1.1.1.13 asset names. Any 1.1.1.13 install works; 3.19
    supplies its own zones from IIPS and is never a source for this pack.

    It is published as its own release asset, never in the repository and never inside the server zip: a
    stage-dropin/stage-portable package already contains the same data\, so only a source build needs it.

    It does not hold c1_keys.bin: every 3.19.26.22 program carries the two key blocks, and
    tools\codol_export_c1_keys.py can write a standalone file from any of them. data\ is git-ignored; the zip is a
    local release artifact and must never be committed (it holds game data).

    SPDX-License-Identifier: AGPL-3.0-or-later
#>
param(
    [string] $Data = '',
    [string] $Client1113 = '',
    [string] $Scripts = '',
    [string] $Raw319 = '',
    [string] $HomeTemplate = '',
    [string] $Out = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not $Out) { $Out = Join-Path (Get-Location).Path 'r1xo_c1_compat.zip' }
if ($Client1113 -and -not $Scripts) { throw 'give -Scripts <codol_rawfiles> with -Client1113' }
if (-not $Client1113 -and -not $Data) { $Data = Join-Path $root 'data' }
if ($Data) { $Data = $Data.TrimEnd('\') }

$stage = ''
# A zone is 1.1.1.13 only if its header says so: magic IWff0100/IWffu100 and fastfile version 334. The loader
# accepts exactly 334, 423 (QA) and 461 (3.19), so a wrong install would otherwise be packed silently.
function Assert-C1Zone([string] $path) {
    $bytes = New-Object byte[] 12
    $stream = [IO.File]::OpenRead($path)
    try { [void]$stream.Read($bytes, 0, 12) } finally { $stream.Dispose() }
    $magic = [Text.Encoding]::ASCII.GetString($bytes, 0, 8)
    $version = [BitConverter]::ToUInt32($bytes, 8)
    if (($magic -ne 'IWff0100' -and $magic -ne 'IWffu100') -or $version -ne 334) {
        throw "$path is not a 1.1.1.13 zone (magic '$magic', version $version)"
    }
}
function Hash-File([string] $path) {
    $stream = [IO.File]::OpenRead($path)
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLower() } finally { $sha.Dispose() }
    } finally { $stream.Dispose() }
}
function Hash-Text([string] $text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).Replace('-', '').ToLower() } finally { $sha.Dispose() }
}
if ($Client1113) {
    # stage only the files the pack carries, straight from the install and the script tree
    $stage = Join-Path ([IO.Path]::GetTempPath()) ('r1xo-compat-src-' + [guid]::NewGuid().ToString('N'))
    try {
        $zones = @(Get-Content "$root\tools\portable\server-zones.txt" |
            Where-Object { $_ -and $_ -notmatch '^#' -and $_ -like 'base/client_shipRetail/*' })
        foreach ($relative in $zones) {
            $src = Join-Path (Join-Path $Client1113 'client_shipRetail') ($relative.Substring('base/client_shipRetail/'.Length).Replace('/', '\'))
            if (-not (Test-Path -LiteralPath $src)) { throw "missing zone: $src" }
            $dst = Join-Path $stage ($relative.Replace('/', '\'))
            New-Item -ItemType Directory -Force (Split-Path $dst -Parent) | Out-Null
            Copy-Item -LiteralPath $src -Destination $dst
        }
        New-Item -ItemType Directory -Force "$stage\base\main" | Out-Null
        foreach ($pattern in 'iw_config_*.iwd', 'iw_model_*.iwd') {
            foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Client1113 'main') -File -Filter $pattern) {
                Copy-Item -LiteralPath $file.FullName -Destination "$stage\base\main\$($file.Name)"
            }
        }
        robocopy $Scripts "$stage\scripts" /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $Scripts" }
        $rawSource = if ($Raw319) { $Raw319 } elseif (Test-Path (Join-Path $root 'data\319raw')) { Join-Path $root 'data\319raw' } else { '' }
        if ($rawSource) {
            if (-not (Test-Path $rawSource)) { throw "missing 319raw folder: $rawSource" }
            robocopy $rawSource "$stage\319raw" /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $rawSource" }
        } else {
            Write-Warning 'no 319raw folder: the pack will not carry the IIPS-only rawfile fallback'
        }
        $homeSource = if ($HomeTemplate) { $HomeTemplate } elseif (Test-Path (Join-Path $root 'data\home-template')) { Join-Path $root 'data\home-template' } else { '' }
        if ($homeSource -and (Test-Path $homeSource)) {
            robocopy $homeSource "$stage\home-template" /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE): $homeSource" }
        } else {
            Write-Warning 'no home-template folder: bots will have no script IWD or waypoints'
        }
        . (Join-Path $PSScriptRoot 'codol_patch_scripts.ps1')
        Update-ServerScripts "$stage\scripts"
        $Data = $stage
    } catch {
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        throw
    }
}

try {
    if (-not (Test-Path -LiteralPath $Data)) { throw "missing data folder: $Data (run tools\import-data.ps1 first)" }
    $parts = @('base\client_shipRetail', 'scripts')
    foreach ($part in $parts) {
        if (-not (Test-Path -LiteralPath "$Data\$part")) { throw "missing $Data\$part" }
    }
    $homeTemplate = Join-Path $Data 'home-template'
    $homeFiles = @()
    if (Test-Path -LiteralPath $homeTemplate) {
        $parts += 'home-template'
        $homeFiles = [IO.Directory]::GetFiles($homeTemplate, '*', [IO.SearchOption]::AllDirectories)
        [Array]::Sort($homeFiles, [StringComparer]::Ordinal)
    } else {
        Write-Warning "no ${homeTemplate}: bots will have no script IWD or waypoints"
    }
    $zoneFiles = @(Get-ChildItem -LiteralPath (Join-Path $Data 'base\client_shipRetail') -Recurse -File -Filter '*.ff')
    foreach ($zone in $zoneFiles) { Assert-C1Zone $zone.FullName }
    $iwdFiles = @(Get-ChildItem -LiteralPath (Join-Path $Data 'base\main') -File -Filter '*.iwd')
    $raw319 = Join-Path $Data '319raw'
    $rawFiles = @()
    if (Test-Path -LiteralPath $raw319) {
        $rawFiles = [IO.Directory]::GetFiles($raw319, '*', [IO.SearchOption]::AllDirectories)
        [Array]::Sort($rawFiles, [StringComparer]::Ordinal)
    }
    # ordinal path order, so a verifier in any language reproduces the digest
    $scriptPaths = [IO.Directory]::GetFiles((Join-Path $Data 'scripts'), '*', [IO.SearchOption]::AllDirectories)
    [Array]::Sort($scriptPaths, [StringComparer]::Ordinal)

    # PROVENANCE.txt: every claim the pack makes, with the digests that make it checkable.
    $scriptLines = New-Object Text.StringBuilder
    foreach ($path in $scriptPaths) {
        [void]$scriptLines.Append($path.Substring($Data.Length + 1).Replace('\', '/') + ' ' + (Hash-File $path) + "`n")
    }
    $provenance = New-Object Text.StringBuilder
    [void]$provenance.AppendLine('r1xo_c1_compat.zip')
    [void]$provenance.AppendLine('built ' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
    if ($Client1113) {
        [void]$provenance.AppendLine('sources: 1.1.1.13 install ' + $Client1113 + '; GSC tree ' + $Scripts)
    } else {
        [void]$provenance.AppendLine('sources: data folder ' + $Data)
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('zones (fastfile magic and version checked at build time; 334 is 1.1.1.13):')
    foreach ($file in $zoneFiles) {
        $bytes = New-Object byte[] 12
        $stream = [IO.File]::OpenRead($file.FullName)
        try { [void]$stream.Read($bytes, 0, 12) } finally { $stream.Dispose() }
        [void]$provenance.AppendLine('  ' + $file.FullName.Substring($Data.Length + 1).Replace('\', '/') +
            ' magic=' + [Text.Encoding]::ASCII.GetString($bytes, 0, 8) +
            ' version=' + [BitConverter]::ToUInt32($bytes, 8) +
            ' size=' + $file.Length + ' sha256=' + (Hash-File $file.FullName))
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('main archives (no in-file version stamp; the 1.1.1.13 main\ layout, 3.19 keeps assets in IIPS):')
    foreach ($file in $iwdFiles) {
        [void]$provenance.AppendLine('  ' + $file.FullName.Substring($Data.Length + 1).Replace('\', '/') +
            ' size=' + $file.Length + ' sha256=' + (Hash-File $file.FullName))
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('scripts:')
    [void]$provenance.AppendLine('  files=' + $scriptPaths.Count)
    [void]$provenance.AppendLine('  digest=' + (Hash-Text $scriptLines.ToString()) + ' (sha256 over UTF-8 lines "<relative path> <lowercase sha256>\n", paths sorted by ordinal)')
    $collation = Join-Path $Data 'scripts\COLLATION_MANIFEST.json'
    if (Test-Path -LiteralPath $collation) {
        $roots = (Get-Content -LiteralPath $collation -Raw | ConvertFrom-Json).roots
        [void]$provenance.AppendLine('  collation vendor=' + $roots.vendor + '; overlay=' + $roots.overlay + '; native=' + $roots.native)
        [void]$provenance.AppendLine('  collation manifest sha256=' + (Hash-File $collation))
    } else {
        [void]$provenance.AppendLine('  collation manifest: not present')
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('home template (server home seed; script IWD, bot names, anim trees, rawfiles):')
    if ($homeFiles.Count) {
        foreach ($homeFile in $homeFiles) {
            [void]$provenance.AppendLine('  ' + $homeFile.Substring($homeTemplate.Length + 1).Replace('\', '/') +
                ' size=' + (Get-Item -LiteralPath $homeFile).Length + ' sha256=' + (Hash-File $homeFile))
        }
    } else {
        [void]$provenance.AppendLine('  not present')
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('rawfile fallback (319raw, served when no zone carries the name):')
    if ($rawFiles.Count) {
        foreach ($raw in $rawFiles) {
            [void]$provenance.AppendLine('  ' + '319raw/' + $raw.Substring($raw319.Length + 1).Replace('\', '/') +
                ' size=' + (Get-Item -LiteralPath $raw).Length + ' sha256=' + (Hash-File $raw))
        }
    } else {
        [void]$provenance.AppendLine('  not present')
    }
    [void]$provenance.AppendLine('')
    [void]$provenance.AppendLine('c1_keys.bin is not included: the server reads the two key blocks from the 3.19 program.')

    if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($Out, [IO.Compression.ZipArchiveMode]::Create)
    $count = 0
    try {
        $entry = $zip.CreateEntry('PROVENANCE.txt', [IO.Compression.CompressionLevel]::Optimal)
        $writer = New-Object IO.StreamWriter($entry.Open(), (New-Object Text.UTF8Encoding($false)))
        try { $writer.Write($provenance.ToString()) } finally { $writer.Dispose() }
        $count++
        foreach ($part in $parts) {
            $base = Join-Path $Data $part
            Get-ChildItem -LiteralPath $base -Recurse -File |
                Where-Object {
                    $name = $_.Name
                    $name -notlike '*.log' -and $name -notlike '*.log.*' -and $name -notlike '*.bk2' -and $name -notlike '*.dmp'
                } |
                ForEach-Object {
                    $relative = $_.FullName.Substring($Data.Length + 1).Replace('\', '/')
                    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                        $zip, $_.FullName, $relative, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
                    $count++
                }
        }
        # base\main: only the .iwd archives the server mounts
        foreach ($file in $iwdFiles) {
            $relative = $file.FullName.Substring($Data.Length + 1).Replace('\', '/')
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $file.FullName, $relative, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
            $count++
        }
        foreach ($raw in $rawFiles) {
            $relative = '319raw/' + $raw.Substring($raw319.Length + 1).Replace('\', '/')
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $raw, $relative, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
            $count++
        }
    } finally {
        $zip.Dispose()
    }
    Write-Host ('wrote {0} ({1} files, {2:N1} MB zipped)' -f $Out, $count, ((Get-Item -LiteralPath $Out).Length / 1MB))
    Write-Host 'Publish it beside the release; never commit it (it holds game data).'
} finally {
    if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}
