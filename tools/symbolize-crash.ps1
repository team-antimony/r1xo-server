<#
    Symbolize r1xo server crash logs (codol_crash.txt) or raw RVAs using DWARF
    debug info in bin\r1xo_dedrun_debug.exe (or a specified executable).

    Examples:
      powershell -ExecutionPolicy Bypass -File tools\symbolize-crash.ps1
      powershell -ExecutionPolicy Bypass -File tools\symbolize-crash.ps1 -All
      powershell -ExecutionPolicy Bypass -File tools\symbolize-crash.ps1 -CrashFile bin\codol_crash.txt
      powershell -ExecutionPolicy Bypass -File tools\symbolize-crash.ps1 -Address 0x34803f,0x33dd5e
#>
param(
    [string] $CrashFile = '',
    [string] $Exe = '',
    [string[]] $Address = @(),
    [switch] $All
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$addr2line = 'C:\msys64\mingw32\bin\addr2line.exe'
$objdump   = 'C:\msys64\mingw32\bin\objdump.exe'

if (-not (Test-Path $addr2line)) {
    throw "addr2line not found at $addr2line. Install MSYS2 mingw32 binutils."
}

function Get-PeImageBase([string] $ExePath) {
    if (Test-Path $objdump) {
        $line = & $objdump -p $ExePath 2>$null | Select-String -Pattern '^\s*ImageBase\s+([0-9a-fA-F]+)' | Select-Object -First 1
        if ($line) {
            return [Convert]::ToUInt64($line.Matches[0].Groups[1].Value, 16)
        }
    }
    return [uint64]0x00400000
}

function Resolve-Rva([string] $ExePath, [uint64] $ImageBase, [string] $RvaHex) {
    $clean = $RvaHex -replace '^0x', ''
    $rva = [Convert]::ToUInt64($clean, 16)
    $va  = '0x{0:x}' -f ($ImageBase + $rva)
    $out = & $addr2line -e $ExePath -f -i -p -C $va 2>$null
    if (-not $out) { return '(unresolved)' }
    return ($out -join '  <-  ')
}

if (-not $Exe) {
    $debugExe = Join-Path $repo 'bin\r1xo_dedrun_debug.exe'
    $relExe   = Join-Path $repo 'bin\r1xo_dedrun.exe'
    $Exe = if (Test-Path $debugExe) { $debugExe } elseif (Test-Path $relExe) { $relExe } else { '' }
}

if ($Address.Count -gt 0) {
    if (-not $Exe -or -not (Test-Path $Exe)) {
        throw 'No server executable found. Build first with tools\BUILD-CODOL-DEBUG.ps1 or pass -Exe.'
    }
    $imgBase = Get-PeImageBase $Exe
    Write-Host ("Exe: {0} (ImageBase 0x{1:x8})" -f $Exe, $imgBase) -ForegroundColor Cyan
    foreach ($a in $Address) {
        $sym = Resolve-Rva $Exe $imgBase $a
        Write-Host ("  +{0,-10} -> {1}" -f $a, $sym)
    }
    exit 0
}

if (-not $CrashFile) {
    $candidates = @(
        (Join-Path $repo 'bin\codol_crash.txt'),
        (Join-Path $repo 'codol_crash.txt')
    )
    $CrashFile = $candidates | Where-Object { Test-Path $_ } | Sort-Object { (Get-Item $_).LastWriteTimeUtc } -Descending | Select-Object -First 1
}

if (-not $CrashFile -or -not (Test-Path $CrashFile)) {
    Write-Host 'No codol_crash.txt found.' -ForegroundColor Yellow
    exit 0
}

$raw = Get-Content -Path $CrashFile -Raw
$blocks = @([regex]::Split($raw, '(?m)^={40,}\r?\n') | Where-Object { $_ -match 'r1xo server fatal|frame chain:' })
if ($blocks.Count -eq 0) {
    Write-Host "No crash blocks found in $CrashFile." -ForegroundColor Yellow
    exit 0
}

$selected = if ($All) { $blocks } else { @($blocks[-1]) }
$moduleBaseCache = @{}

function Resolve-RvaBatch([string] $ExePath, [uint64] $ImageBase, [string[]] $RvaHexList) {
    $map = @{}
    if (-not $RvaHexList -or $RvaHexList.Count -eq 0) { return $map }
    $unique = @($RvaHexList | Select-Object -Unique)
    $vas = @($unique | ForEach-Object {
        $clean = $_ -replace '^0x', ''
        '0x{0:x}' -f ($ImageBase + [Convert]::ToUInt64($clean, 16))
    })
    $out = @(& $addr2line -e $ExePath -f -p -C @vas 2>$null)
    for ($i = 0; $i -lt $unique.Count; $i++) {
        $map[$unique[$i]] = if ($i -lt $out.Count -and $out[$i]) { $out[$i] } else { '(unresolved)' }
    }
    return $map
}

Write-Host "Crash log: $CrashFile ($($blocks.Count) total block(s), showing $($selected.Count))" -ForegroundColor Cyan

foreach ($block in $selected) {
    Write-Host ('=' * 68) -ForegroundColor DarkGray

    # Prefer the exact module recorded in the crash block if it exists on disk.
    $targetExe = $Exe
    $targetName = if ($targetExe) { [IO.Path]::GetFileName($targetExe) } else { 'codoMP_319_debug.exe' }
    if ($block -match '(?m)^module\s+(.+?)\s+\(base\s+0x[0-9a-fA-F]+\)') {
        $recordedPath = $Matches[1].Trim()
        $recordedName = [IO.Path]::GetFileName($recordedPath)
        if (-not $PSBoundParameters.ContainsKey('Exe')) {
            if (Test-Path $recordedPath) {
                $targetExe = $recordedPath
                $targetName = $recordedName
            } elseif (Test-Path (Join-Path $repo "bin\$recordedName")) {
                $targetExe = Join-Path $repo "bin\$recordedName"
                $targetName = $recordedName
            }
        }
    }

    if (-not $targetExe -or -not (Test-Path $targetExe)) {
        Write-Warning "Executable not found for crash block (pass -Exe). Printing raw lines."
        Write-Host $block.Trim()
        continue
    }

    if (-not $moduleBaseCache.ContainsKey($targetExe)) {
        $moduleBaseCache[$targetExe] = Get-PeImageBase $targetExe
    }
    $imgBase = $moduleBaseCache[$targetExe]
    Write-Host ("Symbols: {0} (ImageBase 0x{1:x8})" -f $targetExe, $imgBase) -ForegroundColor DarkCyan

    $lines = @($block -split '\r?\n' | Where-Object { $_ -notmatch '^\s*$' })
    $pattern = [regex]::Escape($targetName) + '\+(0x[0-9a-fA-F]+)'
    $rvas = @()
    foreach ($line in $lines) {
        if ($line -match $pattern) { $rvas += $Matches[1] }
    }
    $resolved = Resolve-RvaBatch $targetExe $imgBase $rvas

    foreach ($line in $lines) {
        if ($line -match $pattern) {
            $rva = $Matches[1]
            $sym = $resolved[$rva]
            Write-Host ("{0}  =>  {1}" -f $line, $sym) -ForegroundColor White
        } else {
            Write-Host $line -ForegroundColor Gray
        }
    }
}
