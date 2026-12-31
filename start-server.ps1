<#
    Starts r1xo_dedrun (r1xo dedicated server for CoD Online 3.19.26.22).

      start-server.ps1                                    MP, UDP 28962, war on mp_nuked, listed with default master
      start-server.ps1 -Map mp_raid -Gametype dm
      start-server.ps1 -BindIp 0.0.0.0 -Master host:20810 public server on a remote master
      start-server.ps1 -NoMaster                          unlisted dedicated server
      start-server.ps1 -Mode private                      private match, UDP 28970 (-Hidden for background)
      start-server.ps1 -Debug [-Build] [-Trace weapon,net] debug build (r1xo_dedrun_debug.exe, UDP 28968, crash symbolizer)
      start-server.ps1 -DryRun                            print executable and arguments without starting

    3.19 game folder lookup: -GameDir -> $env:R1_GAME_DIR -> launcher r1xo.ini (game_dir) -> data\local.json.
    Works with Windows PowerShell 5.1.
#>
param(
    [ValidateSet('mp', 'private')] [string] $Mode = 'mp',
    [int] $Port = 0,
    [string] $Map = 'mp_nuked',
    [string] $Gametype = 'war',
    [string] $BindIp = '127.0.0.1',
    [string] $Rcon = 'r1modlocal',
    [string] $Master = '',
    [switch] $NoMaster,
    [string] $JoinPassword = '',
    [string] $Mod = '',
    [string] $FastDl = '',
    [string] $Motd = '',
    [string] $CustomTextColor = '',
    [switch] $Cheats,
    [switch] $Hidden,
    [string] $GameDir = '',
    [string] $Exe = '',
    [switch] $Debug,
    [switch] $Build,
    [switch] $NoWait,
    [switch] $Production,
    [switch] $StrictAsserts,
    [switch] $StrictSpec,
    [string[]] $Trace = @(),
    [string[]] $ExtraArgs = @(),
    [switch] $PrepareOnly,
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$data = "$root\data"
if (-not (Test-Path -LiteralPath $data)) { throw "$data is missing" }

function Resolve-From([string] $path, [string] $folder) {
    if (-not $path -or [IO.Path]::IsPathRooted($path)) { return $path }
    [IO.Path]::GetFullPath((Join-Path $folder $path))
}

function Rel([string] $path) {
    if ([IO.Path]::GetPathRoot($path) -ne [IO.Path]::GetPathRoot($root)) { return $path }
    $from = New-Object Uri("$root\bin\")
    $to = New-Object Uri($path)
    [Uri]::UnescapeDataString($from.MakeRelativeUri($to).ToString()).Replace('/', '\').TrimEnd('\')
}

function Q([string] $value) { '"' + $value + '"' }

# Locate sibling r1xo launcher folder (combined portable / drop-in layout)
$above = Split-Path $root -Parent
$launcher = @($above, (Join-Path $above 'client')) |
    Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ 'r1xo.dll')) } |
    Select-Object -First 1
$launcherIni = if ($launcher -and (Test-Path -LiteralPath "$launcher\r1xo.ini")) { "$launcher\r1xo.ini" } else { '' }

# Resolve 3.19 game directory
if (-not $GameDir) { $GameDir = $env:R1_GAME_DIR }
if ($GameDir) { $GameDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($GameDir) }
if (-not $GameDir -and $launcherIni) {
    $m = Select-String -Path $launcherIni -Pattern '^\s*game_dir\s*=\s*(.*?)\s*$' | Select-Object -First 1
    if ($m) { $GameDir = Resolve-From $m.Matches[0].Groups[1].Value $launcher }
}
if (-not $GameDir -and (Test-Path -LiteralPath "$data\local.json")) {
    $GameDir = Resolve-From (Get-Content "$data\local.json" -Raw | ConvertFrom-Json).GameDir $root
}
if (-not $GameDir) {
    throw '3.19 game folder not configured. Run host.cmd -GameDir "C:\Path\To\CODOL_3.19.26.22" once (saved in data\local.json).'
}
$GameDir = $GameDir.TrimEnd('\')
if (-not (Test-Path "$GameDir\client_shipRetail\chinese") -and -not (Test-Path "$GameDir\IIPS\IIPSDownload")) {
    throw "Not a 3.19 client folder (missing client_shipRetail\chinese and IIPS\IIPSDownload): $GameDir"
}
if ($PSBoundParameters.ContainsKey('GameDir') -and -not (Test-Path -LiteralPath "$data\local.json")) {
    @{ GameDir = $GameDir } | ConvertTo-Json -Compress | Set-Content "$data\local.json" -Encoding ascii
}

# Security key (shared with sibling backend when present; generated once otherwise)
$securityKey = @("$launcher\backend\state\securitykey.bin", "$above\backend\state\securitykey.bin") |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
    Select-Object -First 1
if (-not $securityKey) { $securityKey = "$data\state\securitykey.bin" }
if (-not (Test-Path -LiteralPath $securityKey)) {
    New-Item -ItemType Directory -Force (Split-Path $securityKey -Parent) | Out-Null
    $bytes = New-Object byte[] 16
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $rng.Dispose()
    [IO.File]::WriteAllBytes($securityKey, $bytes)
}
New-Item -ItemType Directory -Force "$data\state\profiles" | Out-Null

# Mode, port, master, and binary selection
if ($PSBoundParameters.ContainsKey('Port') -and $PSBoundParameters.ContainsKey('Rcon') -and
    -not $PSBoundParameters.ContainsKey('Mode')) { $Mode = 'private' }
$private = $Mode -eq 'private'
if ($Debug) {
    $NoMaster = $true
    $Cheats = $true
}
$defaultPort = if ($Debug) { 28968 } elseif ($private) { 28970 } else { 28962 }
if (-not $Port) { $Port = $defaultPort }

if (-not $Master -and -not $private -and -not $NoMaster) {
    if ($env:R1_MASTER) {
        $Master = $env:R1_MASTER
    } elseif ($launcherIni) {
        $m = Select-String -Path $launcherIni -Pattern '^\s*net_master\s*=\s*(.*?)\s*$' | Select-Object -First 1
        if ($m -and $m.Matches[0].Groups[1].Value) { $Master = $m.Matches[0].Groups[1].Value }
    }
    if (-not $Master) { $Master = 'master.imaginary.network:20810' }
}
if (-not $private -and $Cheats) { $Master = '' }

if (-not $Exe -and $Debug) { $Exe = 'r1xo_dedrun_debug.exe' }
if (-not $Exe -and $private) { $Exe = $env:R1_PRIVATE_EXE }
if (-not $Exe -and $private -and (Get-Process -Name 'r1xo_dedrun*' -ErrorAction SilentlyContinue)) {
    $Exe = Get-CimInstance Win32_Process -Filter "Name LIKE 'r1xo_dedrun%'" |
        Where-Object { $_.CommandLine -match 'net_port 28962' -and $_.ExecutablePath -like "$root\bin\*" } |
        Select-Object -First 1 -ExpandProperty ExecutablePath
}
if (-not $Exe) { $Exe = 'r1xo_dedrun.exe' }
if (-not [IO.Path]::IsPathRooted($Exe)) { $Exe = "$root\bin\$Exe" }
if ($Debug -and ($Build -or -not (Test-Path -LiteralPath $Exe))) {
    Write-Host 'Building debug server...' -ForegroundColor Cyan
    & "$root\tools\BUILD-CODOL-DEBUG.ps1"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
if (-not (Test-Path -LiteralPath $Exe)) { throw "Not built: $Exe" }

# Pre-launch manifest verification for release r1xo_dedrun.exe (prevents renamed/mismatched runs)
if (-not $Debug -and ([IO.Path]::GetFileName($Exe) -ieq 'r1xo_dedrun.exe')) {
    $manifestPath = @("$root\manifest.json", "$(Split-Path $Exe -Parent)\manifest.json") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $manifestPath) {
        throw "Missing r1xo-server manifest.json next to $Exe. Re-download the official r1xo-server release before running or reporting bugs."
    }
    $m = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($m.schema -ne 1 -or $m.component -ne 'r1xo-server' -or -not $m.binary -or -not $m.version -or -not $m.version_hash) {
        throw "Malformed manifest.json: $manifestPath"
    }
    if ($m.binary.name -ine 'r1xo_dedrun.exe') {
        throw "Manifest binary name mismatch: expected 'r1xo_dedrun.exe', got '$($m.binary.name)'"
    }
    $actualSha = (Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualSha -ne $m.binary.sha256.ToLowerInvariant()) {
        throw "r1xo_dedrun.exe SHA-256 mismatch against manifest.json (v$($m.version)): expected $($m.binary.sha256.Substring(0,16))..., got $($actualSha.Substring(0,16)).... Re-download a matching r1xo-server release."
    }
    $vhBytes = [Text.Encoding]::UTF8.GetBytes("r1xo-server|$($m.version)|$($m.binary.name)|$actualSha")
    $shaObj = [Security.Cryptography.SHA256]::Create()
    try {
        $computedVh = ([BitConverter]::ToString($shaObj.ComputeHash($vhBytes)) -replace '-', '').ToLowerInvariant()
    } finally {
        $shaObj.Dispose()
    }
    if ($computedVh -ne $m.version_hash.ToLowerInvariant()) {
        throw "manifest.json version_hash check failed for r1xo_dedrun.exe v$($m.version). Re-download the official r1xo-server release."
    }
}

# Base pack & archive keys preflight
$baseMain = "$data\base\main"
$basePack = "$baseMain\r1xo_svr_scripts.iwd"
if (-not (Test-Path -LiteralPath $basePack)) {
    throw "Missing server script pack: $basePack (use the release package)"
}
$keyExe = "$GameDir\codoMP_client_shipRetail.exe"
if (-not (Test-Path -LiteralPath "$data\base\c1_keys.bin") -and -not (Test-Path -LiteralPath $keyExe)) {
    throw "Missing archive keys: neither $data\base\c1_keys.bin nor $keyExe"
}

$name = if ($Debug) { "debug-$Port" } elseif ($private) { "private-$Port" } elseif ($Port -ne $defaultPort) { "$Mode-$Port" } else { $Mode }
$serverHome = "$data\home\$name"
$rData = Rel $data

# Build argument list
$a = @(
    "+set rcon_password $(Q $Rcon)", '+set dedicated 1',
    "+set fs_basepath $(Q "$data\base")", "+set fs_homepath $(Q $serverHome)",
    '+set net_enabled 1', "+set net_ip $BindIp", "+set net_port $Port",
    '+set logfile 1', '+set developer 0', '+set sv_fps 30',
    "+set codol_securityKeyPath $(Q (Rel $securityKey))",
    "+set codol_admissionPath $(Q "$rData\state\game_admissions.txt")",
    '+set codol_zoneType mp'
)
# 3.19 multiplayer is 18 slots: the Advanced Options odd bot counts leave the
# last slot for the host (17 bots + host = 18). Zombies keeps its own limit.
if ($Map -notmatch '^(zm_|za_)' -and $Gametype -notmatch '^(zm|zarena)$') { $a += '+set sv_maxclients 18' }
if (Test-Path -LiteralPath "$data\overlays\r1dbg") { $a += "+set codol_scriptOverlay $(Q "$rData\overlays\r1dbg")" }
if (Test-Path -LiteralPath "$data\models") { $a += "+set codol_319ModelPath $(Q "$rData\models")" }
if ($private) { $a = @("+set sv_hostname $(Q $(if ($Cheats) { 'r1xo private match' } else { 'r1xo hosted match' }))") + $a }

$levelMap = if ($Map -match '^coop_survival_(.+)$') { $Matches[1] } else { $Map }
$sessionMap = if ($Map -match '^coop_survival_') { $Map } elseif ($Gametype -eq 'coop') { "coop_survival_$Map" } else { $Map }
$usermaps = Resolve-From $(if ($env:R1_USERMAPS) { $env:R1_USERMAPS } else { "$GameDir\usermaps" }) $root

$a += @(
    "+set codol_sessionMap $sessionMap",
    '+exec codomp319.cfg',
    "+set codol_319IipsPath $(Q (Rel $GameDir))",
    "+set codol_319ZonePath $(Q "$(Rel $GameDir)\client_shipRetail\chinese")",
    "+set codol_usermapsPath $(Q (Rel $usermaps))"
)
if ($private) {
    $privateTrace = if ($env:R1_PRIVATE_TRACE -eq '1') { 1 }
                    elseif ($env:R1_PRIVATE_TRACE -eq '0') { 0 }
                    elseif ($Exe -match '_debug\.exe$') { 1 } else { 0 }
    $a += "+set codol_319TracePmWeapon $privateTrace"
    $a += '+set codol_quitAfterMatch 1'
}
$a += "+set g_gametype $Gametype"
if ($Master -and $Master -ne '-') { $a += "+set sv_master1 $Master" }
if ($JoinPassword -and $JoinPassword -ne '-') { $a += "+set r1_joinPassword $(Q $JoinPassword)" }
if ($Mod) {
    if ($Mod -notmatch '^[A-Za-z0-9_.-]+$' -or $Mod -match '\.\.') { throw "Invalid -Mod name: $Mod" }
    $modDir = @("$root\mods\$Mod", "$data\overlays\$Mod", "$above\client\mods\$Mod", "$above\mods\$Mod") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($modDir) {
        $a += "+set codol_scriptOverlay $(Q (Rel $modDir))"
        $a += "+set codol_modPath $(Q (Rel $modDir))"
    }
    $a += "+set r1_clientMod $(Q $Mod)"
}
if ($FastDl) {
    if ($FastDl -notmatch '^https?://') { throw "Invalid -FastDl URL (must start with http:// or https://): $FastDl" }
    $a += @('+set sv_wwwDownload 1', "+set sv_wwwBaseURL $(Q $FastDl.TrimEnd('/'))")
}
if ($Gametype -match '^(coop|survival)$') { $a += '+set fs_game coop' }
elseif ($Gametype -eq 'dmz') { $a += '+set fs_game dmz' }
$a += if ($Cheats) { "+devmap $levelMap" } else { "+map $levelMap" }

# Debug diagnostics & trace presets (appended last so they override release defaults)
$traceEnabled = @()
if ($Debug) {
    $devVal = if ($Production) { 0 } else { 1 }
    $a += @("+set developer $devVal", "+set developer_script $devVal", '+set logfile 2', '+set sv_cheats 1')
    $traceSet = @($Trace | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
    $validTraces = @('move', 'verbose', 'net', 'weapon', 'entities', 'all')
    foreach ($t in $traceSet) {
        if ($t -notin $validTraces) { throw "Invalid -Trace value '$t' (valid: $($validTraces -join ', '))" }
    }
    $all = $traceSet -contains 'all'
    if ($all -or ($traceSet -contains 'move')) {
        $a += '+set codol_debugTrace 1'; $traceEnabled += 'move'
    }
    if ($all -or ($traceSet -contains 'verbose')) {
        $a += '+set codol_debugTrace 2'; $traceEnabled += 'verbose'
    }
    if ($all -or ($traceSet -contains 'net')) {
        $a += @('+set codol_traceUsercmdBase 2', '+set codol_319TraceMove 1'); $traceEnabled += 'net'
    }
    if ($all -or ($traceSet -contains 'weapon')) {
        $a += @('+set codol_319TracePmWeapon 1', '+set codol_319TraceTorso 1', '+set bg_weaponTraceAds 1', '+set codol_traceMissiles 1')
        $traceEnabled += 'weapon'
    }
    if ($all -or ($traceSet -contains 'entities')) {
        $a += @('+set codol_319TraceActors 1', '+set codol_319TraceAnims 1', '+set codol_319TraceCorpses 1')
        $traceEnabled += 'entities'
    }
    if ($StrictSpec) { $a += '+set codol_specStrict 1'; $traceEnabled += 'strict-spec' }
}
if ($ExtraArgs.Count -gt 0) { $a += $ExtraArgs }

if ($DryRun) { $Exe; $a; return }

# Check UDP port (private matches replace any prior r1xo_dedrun on the same port)
function Test-UdpPortInUse([int] $p) {
    [bool]([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveUdpListeners() | Where-Object { $_.Port -eq $p })
}
if (Test-UdpPortInUse $Port) {
    if ($private) {
        Get-CimInstance Win32_Process -Filter "Name LIKE 'r1xo_dedrun%'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -match "(?:^|\s)net_port\s+$Port(?:\s|$)" } |
            ForEach-Object {
                Write-Host "Stopping existing private r1xo_dedrun (pid $($_.ProcessId)) on UDP $Port..."
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        while ((Test-UdpPortInUse $Port) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
    }
    if (Test-UdpPortInUse $Port) {
        throw "UDP port $Port is already in use (another server?). Pick another with -Port."
    }
}

# Write ephemeral runtime home & config
New-Item -ItemType Directory -Force "$serverHome\main" | Out-Null
$cfg = (Get-Content "$root\config\codomp319.mp.cfg.in" -Raw) -replace '(?m)^set g_gametype .*$', "set g_gametype $Gametype"
if ($private -and -not $PSBoundParameters.ContainsKey('Motd')) {
    $Motd = '^:r1xo ^<Custom Game ^7| Press ^5~ ^7console, ^5F6 ^7browser, ^5F8 ^7DevGui'
}
if ($private -and -not $PSBoundParameters.ContainsKey('CustomTextColor')) {
    $CustomTextColor = '1 0.7 0'
}
$cfgExtra = @()
if ($CustomTextColor) { $cfgExtra += "set sv_customTextColor `"$($CustomTextColor -replace '"', '')`"" }
if ($Motd) { $cfgExtra += "set sv_motd `"$($Motd -replace '"', "'")`"" }
if ($cfgExtra.Count -gt 0) { $cfg = $cfg.TrimEnd("`r", "`n") + "`r`n" + ($cfgExtra -join "`r`n") + "`r`n" }
[IO.File]::WriteAllText("$serverHome\main\codomp319.cfg", $cfg)

if ($PrepareOnly) { $Exe; $a; return }

$env:CODOL_NO_ERROR_BOX = '1'
if ($Debug -and $StrictAsserts) { $env:CODOL_ASSERT_FATAL = '1' }
else { Remove-Item Env:CODOL_ASSERT_FATAL -ErrorAction SilentlyContinue }

$binDir = "$root\bin"
$crashLog = "$binDir\codol_crash.txt"
$crashBefore = if ($Debug -and (Test-Path -LiteralPath $crashLog)) { (Get-Item $crashLog).Length } else { 0 }
$startTimeUtc = [DateTime]::UtcNow

$style = if ($Hidden) { 'Hidden' } elseif ($Debug) { 'Normal' } else { 'Minimized' }
$p = Start-Process -FilePath $Exe -ArgumentList ($a -join ' ') -WorkingDirectory $binDir -WindowStyle $style -PassThru

if (-not $Debug) {
    "codoMP_319 ($Mode) pid $($p.Id) on ${BindIp}:$Port, $Gametype on $Map. Log: $serverHome\main\qconsole.log"
    return
}

Write-Host "codoMP_319_debug ($Mode) pid $($p.Id) on ${BindIp}:$Port, $Gametype on $Map" -ForegroundColor Red
if ($traceEnabled.Count -gt 0) { Write-Host ("  Traces: {0}" -f ($traceEnabled -join ', ')) -ForegroundColor Yellow }
Write-Host "  Log: $serverHome\main\qconsole.log" -ForegroundColor Gray
if ($NoWait) { return }

Write-Host 'Waiting for debug server to exit (Ctrl+C to detach)...' -ForegroundColor DarkGray
$p.WaitForExit()
Write-Host ("Debug server exited with code {0} (0x{1:x8})." -f $p.ExitCode, ($p.ExitCode -band 0xffffffff)) -ForegroundColor Yellow

$newDumps = @(Get-ChildItem -Path $binDir -Filter 'codol_crash_*.dmp' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTimeUtc -ge $startTimeUtc.AddSeconds(-2) } |
    Sort-Object LastWriteTimeUtc -Descending)
foreach ($dmp in $newDumps) {
    Write-Host ("Minidump: {0} ({1:N0} bytes)" -f $dmp.FullName, $dmp.Length) -ForegroundColor Magenta
}
$crashAfter = if (Test-Path -LiteralPath $crashLog) { (Get-Item $crashLog).Length } else { 0 }
if ($crashAfter -gt $crashBefore -and (Test-Path -LiteralPath "$root\tools\symbolize-crash.ps1")) {
    Write-Host 'Crash detected in bin\codol_crash.txt -- symbolizing:' -ForegroundColor Red
    & "$root\tools\symbolize-crash.ps1" -CrashFile $crashLog -Exe $Exe
}
exit $p.ExitCode
