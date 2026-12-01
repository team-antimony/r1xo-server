@echo off
rem Adds the two seed profiles a CoD Online 3.19 server needs before it can accept a client:
rem   server\data\state\profiles\mpdata                    (public profile / class-gun stand-in)
rem   server\data\state\profiles\mpdata_s.ranklevel31.proposed   (secure profile seed)
rem Without them the server drops every player who connects with
rem "Secure player profile unavailable; reconnect from the lobby".
rem
rem Usage: run it from the portable folder (double-click), put it in tools\, or pass the folder:
rem   fix-secure-profile.cmd D:\Games\codol
rem Existing per-player files (mpdata_s.<uid>, match reports) are not touched. Safe to run again.
setlocal
set "R1FIXROOT=%~1"
set "R1FIXDIR=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$src=[IO.File]::ReadAllText((Get-Item -LiteralPath '%~f0').FullName); $a='@PS'+'START@'; $b='@PS'+'END@'; $code=[regex]::Match($src,'(?s)'+[regex]::Escape($a)+'(.*?)'+[regex]::Escape($b)).Groups[1].Value; if(-not $code -or $code.Length -lt 100){ throw 'could not read the repair block from this file' }; Invoke-Expression $code"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo.
  echo The fix did not complete.
  pause
)
if "%~1"=="" if "%RC%"=="0" pause
exit /b %RC%
@PSSTART@
$ErrorActionPreference = 'Stop'

function Test-Root([string] $p) {
    return ($p -and (Test-Path -LiteralPath (Join-Path $p 'server\bin\codoMP_319.exe')))
}

$root = $null
if ($env:R1FIXROOT) { $root = [IO.Path]::GetFullPath($env:R1FIXROOT) }
if (-not (Test-Root $root)) {
    $here = [IO.Path]::GetFullPath($env:R1FIXDIR)
    if (Test-Root $here) { $root = $here }
    else {
        $up = Split-Path $here -Parent
        if (Test-Root $up) { $root = $up }
    }
}
if (-not (Test-Root $root)) {
    throw "This is not the portable folder (no server\bin\codoMP_319.exe). Run the file from inside it, or pass the folder: fix-secure-profile.cmd D:\Games\codol"
}

$dir = Join-Path $root 'server\data\state\profiles'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$payload = @(
    @{ Name = 'mpdata'; Sha = 'f76266458fd97db2b82f039730d241b10c2eadf43e1682a6472e0269010e7059'; B64 = @'
eAHt1t1LFFEYx/FnmpFz4FQTrIZIFwP9AxL9A11EN1IQ/Q8SoYTeSRCEYNGVEN0FRRSC5LaYBhkUvYmIoBi0UFCI11pSKFic
zrzsLm0jIitMwffAzsuZZ37znM/swlaHuhc+iUjn+V+rbhfJm9Lrkshb92EggAACCCCAwP8uUJbv3rD0yYjcktsyKkNyVe7m
LGpCfniXpV/uyHUZkPtyRW7KYE7dY1d30rvhXZIpeSonvEmpyHhOHVMIIIAAAgggUKzAsD/iX5DIL7YLno4AAgj8WwJe1k5w
5F74IBwLH4WV4EXwzLwysya+1K17dFlbN0657aL6rNbURf1BxTPWdgVVdVZvZGfWbrujNXUtuf7RHZvgSfA8iLMf/pH9Lsmu
qjO6L8necrWLyb3ratnt47Hh52XH11dULXumKXvGzJu5LPurOqR79ZJL+6bSvhvZm376jJ22B13fzdkvzRdTrWdbm2anJta+
r/f90/VtbVuyrjh/OzFbd3Np34dzshfMqlnJss9ld26pv/tuc97HdJp91NU1stOVdCTZjW9YGJ2OGmetHrVHx/cxrdVu9nb/
gb2VU12IQO33KDLNv7VC3gAPRQABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBBBAAAEE
EEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBBBAAAEEEEAAAQQQQAABBHYR
+A1NXB+u
'@ },
    @{ Name = 'mpdata_s.ranklevel31.proposed'; Sha = '4f92e46a1e4a62b96b0de91609af8f39104874a7afd8d4c402dca608cee75fc5'; B64 = @'
eAHt2DENgDAQQNGDDRDBgBoUIIIVLLAwYIEBMchBApXQiYbkNWm6NOnl5U9dr3vvImI65iYd1gcCz7CMNgMNaEADGtCABjSg
AQ1oQAMa0EDZBnK/ANrci+4RKCxwblX0aYa68ByeJ0CAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAEC
BAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAECBAgQIECAAAEC
BAgQIPBngRf3jhoN
'@ }
)

foreach ($file in $payload) {
    $b64 = (($file.B64 -split "`r?`n") | Where-Object { $_ }) -join ''
    $bytes = [Convert]::FromBase64String($b64)
    $path = Join-Path $dir $file.Name
    [IO.File]::WriteAllBytes($path, $bytes)
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $file.Sha) { throw "hash mismatch after writing $($file.Name)" }
    $input = New-Object IO.MemoryStream(,$bytes)
    [void] $input.Seek(2, [IO.SeekOrigin]::Begin)
    $deflate = New-Object IO.Compression.DeflateStream($input, [IO.Compression.CompressionMode]::Decompress)
    $plain = New-Object IO.MemoryStream
    $deflate.CopyTo($plain)
    $deflate.Dispose(); $input.Dispose()
    if ($plain.Length -ne 32768) { throw "$($file.Name) does not decode to a 32768-byte profile" }
}
@PSEND@
