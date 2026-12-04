<#
    Build the r1xo 3.19 DEBUG dedicated server (bin\codoMP_319_debug.exe).

    Delegates to tools\BUILD-CODOL.ps1 -DebugBuild so MSYS2 PATH, writable TMP,
    and windres selection stay in one place. Produces an isolated debug binary
    (obj\codol319-debug\, never touching bin\codoMP_319.exe) with:
      - Red developer icon (src\win32\r1xo-server-dev.ico) & [DEBUG] title
      - -O0 -ggdb3 (full DWARF3+ variables, macros, exact file:line, no inlining)
      - -fno-omit-frame-pointer (clean EBP stack walks in codol_crash.txt)
      - -fstack-protector-strong (catches stack buffer overflows immediately)
      - Assertions enabled (NDEBUG not defined)
      - Linker symbol map (bin\codoMP_319_debug.map) for offline RVA lookup

    Usage:
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-DEBUG.ps1
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-DEBUG.ps1 -Clean
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-DEBUG.ps1 -ObjectsOnly
#>
param(
    [switch] $ObjectsOnly,
    [switch] $Clean,
    [int] $Jobs = 4,
    [string[]] $MakeArgs = @()
)

$ErrorActionPreference = 'Stop'
$buildScript = Join-Path $PSScriptRoot 'BUILD-CODOL.ps1'
if (-not (Test-Path $buildScript)) {
    throw "Required build script not found: $buildScript"
}

$params = @{
    DebugBuild = $true
    Jobs       = $Jobs
}
if ($ObjectsOnly) { $params.ObjectsOnly = $true }
if ($Clean)       { $params.Clean       = $true }
if ($MakeArgs.Count -gt 0) { $params.MakeArgs = $MakeArgs }

& $buildScript @params
$code = $LASTEXITCODE
if ($code -ne 0 -or $ObjectsOnly) {
    exit $code
}

$repo = Split-Path -Parent $PSScriptRoot
$exe  = Join-Path $repo 'bin\codoMP_319_debug.exe'
$objdump = 'C:\msys64\mingw32\bin\objdump.exe'

if ((Test-Path $exe) -and (Test-Path $objdump)) {
    $hasDebugInfo = & $objdump -h $exe | Select-String -Pattern '\.debug_info' -Quiet
    if ($hasDebugInfo) {
        Write-Host '  DWARF .debug_info verified (addr2line / tools\symbolize-crash.ps1 ready).' -ForegroundColor Cyan
    } else {
        Write-Warning '  bin\codoMP_319_debug.exe is missing .debug_info sections!'
    }
}

Write-Host ''
Write-Host 'Next steps:' -ForegroundColor Gray
Write-Host '  Run debug server : powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1'
Write-Host '  Symbolize crash  : powershell -ExecutionPolicy Bypass -File tools\symbolize-crash.ps1'
exit 0
