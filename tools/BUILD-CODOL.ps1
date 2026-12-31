<#
    Build the CoDOL (r1xo) dedicated server.

    Run it yourself:   powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL.ps1

    This exists because three environment traps on this machine each make the
    build fail in a way that looks like a code error:

      1. gcc's default temp directory is C:\WINDOWS, which is not writable
         here -- "Cannot create temporary file in C:\WINDOWS\: Permission
         denied".  TMP/TEMP must point somewhere writable, and setting them
         from Git Bash does NOT reach gcc; it has to be the Windows
         environment, which is what this script does.
      2. msys2 must be on PATH or make dies with
         "make: echo: No such file or directory" before compiling anything.
      3. The default target LINKS, and ld DELETES its output when the link
         fails.  A bare `make` on 2026-09-17 destroyed bin\codol_dedrun.exe
         that way.  -ObjectsOnly below compiles without linking.

    WHAT IT WRITES.  The default target is bin\codol_dedrun.exe (makefile
    TARGETNAME=codol_dedrun).  It does NOT touch bin\codol_dedrun_next.exe,
    which is what START-CODOL-SERVER.cmd actually launches -- promote a new
    build to the live name yourself, deliberately, after it links:

        copy /y bin\codol_dedrun.exe bin\codol_dedrun_next.exe

    Keep a rollback copy first; bin\rollback\ is where previous ones live.
#>
param(
    # Compile every object but do not link. Safe to run at any time.
    [switch] $ObjectsOnly,
    # Build the dedicated debug binary (bin\codoMP_319_debug.exe + .map, red dev icon, -O0 -ggdb3, stack protector).
    [switch] $DebugBuild,
    # Remove the selected profile's object directory before building.
    [switch] $Clean,
    # Parallel jobs. Lower it if a parallel build races on the shared obj dir.
    [int] $Jobs = 4,
    # Extra make arguments, e.g. -MakeArgs 'V=1'
    [string[]] $MakeArgs = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$make = 'C:\msys64\usr\bin\make.exe'

if (-not (Test-Path $make)) {
    Write-Error "msys2 make not found at $make. Install msys2 or edit this script."
}

# Trap 1: a writable temp for gcc/nasm.
$tmp = Join-Path $repo 'obj\_tmp'
New-Item -ItemType Directory -Force $tmp | Out-Null
$env:TMP  = $tmp
$env:TEMP = $tmp

# Trap 2: msys2 tools ahead of anything else on PATH.
# mingw32/bin FIRST: both it and usr/bin ship a `windres`, and only the
# mingw32 one targets i686. usr/bin still supplies make, sh and coreutils.
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH

$isDebug = $DebugBuild -or ($MakeArgs -contains 'DEBUG=true')
if ($DebugBuild -and ($MakeArgs -notcontains 'DEBUG=true')) {
    $MakeArgs = @('DEBUG=true') + $MakeArgs
}

$exeName = if ($isDebug) { 'r1xo_dedrun_debug.exe' } elseif ($MakeArgs -contains 'PROFILE=worker') { 'r1xo_dedrun_worker.exe' } else { 'r1xo_dedrun.exe' }
$objSub  = if ($isDebug) { 'obj\codol319-debug' } elseif ($MakeArgs -contains 'PROFILE=worker') { 'obj\codol319_worker' } else { 'obj\codol319' }

if ($Clean) {
    $objPath = Join-Path $repo $objSub
    if (Test-Path $objPath) {
        Write-Host "Cleaning $objPath..."
        Remove-Item -Recurse -Force $objPath
    }
}

$target = if ($ObjectsOnly) { 'objects-only' } else { "default (links bin\$exeName)" }
Write-Host "repo    $repo"
Write-Host "profile $(if ($isDebug) { 'DEBUG (red dev icon, -O0 -ggdb3, asserts, stack-protector, .map)' } else { 'RELEASE (amber server icon, -O2)' })"
Write-Host "target  $target"
Write-Host "jobs    $Jobs"
Write-Host ''

if ($ObjectsOnly) {
    # Trap 3: the makefile's `objects` target builds every object and never
    # links, so a failure here can never remove or replace a deployed binary.
    & $make -C $repo -j $Jobs @MakeArgs objects
} else {
    Write-Host "NOTE: this links, and a FAILED link deletes bin\$exeName." -ForegroundColor Yellow
    Write-Host ''
    & $make -C $repo -j $Jobs @MakeArgs
}

$code = $LASTEXITCODE
Write-Host ''
if ($code -eq 0) {
    Write-Host "build OK (exit 0)" -ForegroundColor Green
    $exe = Join-Path $repo "bin\$exeName"
    if (Test-Path $exe) {
        $f = Get-Item $exe
        Write-Host ("  {0}  {1:N0} bytes  {2}" -f $f.Name, $f.Length, $f.LastWriteTime)
    }
    if ($isDebug) {
        $map = Join-Path $repo 'bin\r1xo_dedrun_debug.map'
        if (Test-Path $map) {
            $mf = Get-Item $map
            Write-Host ("  {0}  {1:N0} bytes  {2}" -f $mf.Name, $mf.Length, $mf.LastWriteTime)
        }
    } elseif ($exeName -eq 'r1xo_dedrun.exe' -and (Test-Path $exe)) {
        $genManifest = Join-Path $repo 'tools\gen_server_manifest.py'
        $pyExe = @('C:\Program Files\Python314\python.exe', (Join-Path (Split-Path (Split-Path $repo -Parent) -Parent) 'r1xo-client\python\python.exe')) |
            Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $pyExe) {
            $pyCmd = Get-Command python -ErrorAction SilentlyContinue
            if ($pyCmd -and $pyCmd.Source -notlike '*WindowsApps*') { $pyExe = $pyCmd.Source }
        }
        if ((Test-Path $genManifest) -and $pyExe) {
            & $pyExe $genManifest generate --binary $exe --out (Join-Path $repo 'bin\manifest.json') --rel-path 'r1xo_dedrun.exe' --repo $repo
        }
    }
} else {
    Write-Host "build FAILED (exit $code)" -ForegroundColor Red
    Write-Host "  If it failed at the LINK stage, bin\$exeName has been removed by ld."
}
exit $code
