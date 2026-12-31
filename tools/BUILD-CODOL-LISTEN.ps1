<#
    Build the r1xo 3.19 in-process listen-server DLL (bin\r1xo-listen.dll or bin\r1xo-listen_debug.dll).

    Usage:
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-LISTEN.ps1
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-LISTEN.ps1 -DebugBuild
      powershell -ExecutionPolicy Bypass -File tools\BUILD-CODOL-LISTEN.ps1 -ObjectsOnly
#>
param(
    [switch] $ObjectsOnly,
    [switch] $DebugBuild,
    [switch] $Clean,
    [int] $Jobs = 4,
    [string[]] $MakeArgs = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$make = 'C:\msys64\usr\bin\make.exe'

if (-not (Test-Path $make)) {
    Write-Error "msys2 make not found at $make."
}

$tmp = Join-Path $repo 'obj\_tmp'
New-Item -ItemType Directory -Force $tmp | Out-Null
$env:TMP  = $tmp
$env:TEMP = $tmp
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH

$argsList = @('PROFILE=listen')
if ($DebugBuild) { $argsList += 'DEBUG=true' }
if ($MakeArgs.Count -gt 0) { $argsList += $MakeArgs }

$dllName = if ($DebugBuild) { 'r1xo-listen_debug.dll' } else { 'r1xo-listen.dll' }
$objSub  = if ($DebugBuild) { 'obj\codol319_listen-debug' } else { 'obj\codol319_listen' }

if ($Clean) {
    $objPath = Join-Path $repo $objSub
    if (Test-Path $objPath) {
        Write-Host "Cleaning $objPath..."
        Remove-Item -Recurse -Force $objPath
    }
}

Write-Host "repo    $repo"
Write-Host "profile LISTEN $(if ($DebugBuild) { 'DEBUG (-O0 -ggdb3)' } else { 'RELEASE (-O2)' })"
Write-Host "target  $(if ($ObjectsOnly) { 'objects-only' } else { "bin\$dllName" })"
Write-Host "jobs    $Jobs"
Write-Host ''

if ($ObjectsOnly) {
    & $make -C $repo -j $Jobs @argsList objects
} else {
    & $make -C $repo -j $Jobs @argsList
}

$code = $LASTEXITCODE
Write-Host ''
if ($code -eq 0) {
    Write-Host "build OK (exit 0)" -ForegroundColor Green
    $dll = Join-Path $repo "bin\$dllName"
    if (Test-Path $dll) {
        $f = Get-Item $dll
        Write-Host ("  {0}  {1:N0} bytes  {2}" -f $f.Name, $f.Length, $f.LastWriteTime)
    }
} else {
    Write-Host "build FAILED (exit $code)" -ForegroundColor Red
}
exit $code
