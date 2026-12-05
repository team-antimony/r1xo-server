<#
    Starts codoMP_319 (r1-server for CoD Online 3.19 clients). Every path is inside this directory, except the
    3.19 client itself. Fill data\ first with tools\import-data.ps1.

      start-server.ps1                         multiplayer, UDP 28962, war on mp_nuked, listed with the default master
      start-server.ps1 -Map mp_raid -Gametype dm
      start-server.ps1 -BindIp 0.0.0.0 -Master master.example.com:20810   public server listed on a remote master
      start-server.ps1 -NoMaster               dedicated server not listed with any master
      start-server.ps1 -Mode zm                zombies, UDP 28966, zm_asylum_sh
      start-server.ps1 -Mode private           private match, UDP 28970, devmap (sv_cheats 1), hidden window is -Hidden
      start-server.ps1 -DryRun                 print the executable and arguments, start nothing

    This is also what start_28962_319.bat and START-PRIVATE.cmd run, and the .ps1 form of r1-mod's
    private_server= launcher (-Port -Map -Gametype -Rcon -BindIp -Master -JoinPassword -Cheats -Hidden).
    Works with Windows PowerShell 5.1.

    The 3.19 client folder is, in order: -GameDir, the R1_GAME_DIR variable, the launcher's game_dir (r1xo.ini; old game_dir_319),
    data\local.json. A relative path in r1xo.ini is relative to the ini's folder, one in data\local.json to this
    folder, and -GameDir / R1_GAME_DIR to the current folder.

    The server runs in bin\ and is given paths relative to it, in its arguments and in the config written to its home.
    A path on another drive stays absolute, and so do fs_basepath and fs_homepath (the server requires it).

    Launcher folder: when the folder above this one holds r1xo.dll, the server is the launcher's. A client the
    launcher starts writes its table dumps beside the launcher, so they are read from there, as are the 3.19 folder
    picked in its settings (r1xo.ini) and the login backend's security key.
#>
param(
    [ValidateSet('mp', 'zm', 'private')] [string] $Mode = 'mp',
    [int] $Port = 0,
    [string] $Map = '',
    [string] $Gametype = '',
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
    [switch] $OldKeys,      # read the archive keys from 1.1.1.13's c1_keys.bin instead of the 3.19 client
    [switch] $QaModels,     # read streamed models from QA's folder before the 3.19 set, as before Phase 3
    [switch] $QaAnimTrees,  # multiplayer: QA's animated-prop and vehicle animation trees instead of 3.19's
    [switch] $First319,     # kept for compatibility (3.19-first is now the default)
    [switch] $LegacyAssetOrder, # revert to pre-3.19 asset search order instead of codol_319FirstTypes
    [switch] $PrepareOnly,      # prepare home/config and return exe + args without starting the process
    [switch] $DryRun
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$data = "$root\data"
if (-not (Test-Path $data)) { throw "$data is missing" }
# a path from a config file, made full against that file's folder
function Resolve-From([string] $path, [string] $folder) {
    if (-not $path -or [IO.Path]::IsPathRooted($path)) { return $path }
    [IO.Path]::GetFullPath((Join-Path $folder $path))
}
# the form the server gets: relative to bin\, where it runs; unchanged on another drive
function Rel([string] $path) {
    if ([IO.Path]::GetPathRoot($path) -ne [IO.Path]::GetPathRoot($root)) { return $path }
    $from = New-Object Uri("$root\bin\")
    $to = New-Object Uri($path)
    [Uri]::UnescapeDataString($from.MakeRelativeUri($to).ToString()).Replace('/', '\').TrimEnd('\')
}

$above = Split-Path $root -Parent
$launcher = $above
if (-not $launcher -or -not (Test-Path (Join-Path $launcher 'r1xo.dll'))) { $launcher = '' }
# the portable folder keeps the launcher beside the server, in client\, and the login service beside both
if (-not $launcher -and $above -and (Test-Path (Join-Path $above 'client\r1xo.dll'))) {
    $launcher = Join-Path $above 'client'
}
if (-not $GameDir) { $GameDir = $env:R1_GAME_DIR }
if ($GameDir) { $GameDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($GameDir) }
$launcherIni = ''
if ($launcher -and (Test-Path "$launcher\r1xo.ini")) { $launcherIni = "$launcher\r1xo.ini" }
elseif ($launcher -and (Test-Path "$launcher\r1-mod.ini")) { $launcherIni = "$launcher\r1-mod.ini" }
if (-not $GameDir -and $launcherIni) {
    $line = Select-String -Path $launcherIni -Pattern '^\s*(?:game_dir|game_dir_319)\s*=\s*(.*?)\s*$' | Select-Object -First 1
    if ($line) { $GameDir = Resolve-From $line.Matches[0].Groups[1].Value $launcher }
}
if (-not $GameDir -and (Test-Path "$data\local.json")) {
    $GameDir = Resolve-From (Get-Content "$data\local.json" -Raw | ConvertFrom-Json).GameDir $root
}
if (-not $GameDir) {
    throw '3.19 game folder not configured. Run host.cmd -GameDir "C:\Path\To\CODOL_3.19.26.22" once (saved in data\local.json).'
}
$GameDir = $GameDir.TrimEnd('\')
if (-not (Test-Path "$GameDir\client_shipRetail\chinese") -and -not (Test-Path "$GameDir\IIPS\IIPSDownload")) {
    throw "not a 3.19 client folder (missing client_shipRetail\chinese and IIPS\IIPSDownload): $GameDir"
}
if ($PSBoundParameters.ContainsKey('GameDir') -and -not (Test-Path "$data\local.json")) {
    @{ GameDir = $GameDir } | ConvertTo-Json -Compress | Set-Content "$data\local.json" -Encoding ascii
}
$securityKey = "$data\state\securitykey.bin"
if ($launcher -and (Test-Path "$launcher\backend\state\securitykey.bin")) {
    $securityKey = "$launcher\backend\state\securitykey.bin"
} elseif ($above -and (Test-Path "$above\backend\state\securitykey.bin")) {
    $securityKey = "$above\backend\state\securitykey.bin"
}
if (-not (Test-Path -LiteralPath $securityKey)) {
    New-Item -ItemType Directory -Force (Split-Path $securityKey -Parent) | Out-Null
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] 16
    $rng.GetBytes($bytes)
    $rng.Dispose()
    [IO.File]::WriteAllBytes($securityKey, $bytes)
}
New-Item -ItemType Directory -Force "$data\state\profiles" | Out-Null

# r1-mod's launcher contract passes -Port without -Mode: that is a private match
if ($PSBoundParameters.ContainsKey('Port') -and $PSBoundParameters.ContainsKey('Rcon') -and
    -not $PSBoundParameters.ContainsKey('Mode')) { $Mode = 'private' }
$zm = $Mode -eq 'zm'
$private = $Mode -eq 'private'
$defaultPort = @{ mp = 28962; zm = 28966; private = 28970 }[$Mode]
if (-not $Port) { $Port = $defaultPort }
if (-not $Map) { $Map = if ($zm) { 'zm_asylum_sh' } else { 'mp_nuked' } }
if (-not $Gametype) { $Gametype = if ($zm) { 'zm' } else { 'war' } }
# Dedicated servers list with -Master, R1_MASTER, the launcher's r1xo.ini net_master=, or master.imaginary.network:20810;
# private matches list only when explicitly passed -Master (e.g. from `host`).
if (-not $Master -and -not $private -and -not $NoMaster) {
    if ($env:R1_MASTER) {
        $Master = $env:R1_MASTER
    } elseif ($launcherIni) {
        $mLine = Select-String -Path $launcherIni -Pattern '^\s*(?:net_master|master)\s*=\s*(.*?)\s*$' | Select-Object -First 1
        if ($mLine -and $mLine.Matches[0].Groups[1].Value) { $Master = $mLine.Matches[0].Groups[1].Value }
    }
    if (-not $Master) { $Master = 'master.imaginary.network:20810' }
}
if ($Mode -eq 'mp' -and $Cheats) { $Master = '' }

# which build. A private match runs the same exe as the dedicated server on 28962 when one is up
# (host and dedicated always match). R1_PRIVATE_EXE or -Exe overrides: a name in bin\ or a full path.
if (-not $Exe -and $private) { $Exe = $env:R1_PRIVATE_EXE }
if (-not $Exe -and $private) {
    # only a program of this folder: another folder's may be an older build that this launcher's settings do not fit
    if (Get-Process -Name 'codoMP_319*' -ErrorAction SilentlyContinue) {
        $Exe = Get-CimInstance Win32_Process -Filter "Name LIKE 'codoMP_319%'" |
            Where-Object { $_.CommandLine -match 'net_port 28962' -and
                           $_.ExecutablePath -like "$root\bin\*" } |
            Select-Object -First 1 -ExpandProperty ExecutablePath
    }
}
if (-not $Exe) { $Exe = 'codoMP_319.exe' }
if (-not [IO.Path]::IsPathRooted($Exe)) { $Exe = "$root\bin\$Exe" }
if (-not (Test-Path -LiteralPath $Exe)) { throw "not built: $Exe" }

# the server home (logs, config, progress). A second server of a kind gets its own, by port.
$template = "$data\home-template\$(if ($zm) { 'zm' } else { 'mp' })"
$name = if ($private) { "private-$Port" } elseif ($Port -ne $defaultPort) { "$Mode-$Port" } else { $Mode }
$serverHome = "$data\home\$name"

function Q([string] $value) { '"' + $value + '"' }
$rData = Rel $data
$rRoot = '..'   # bin\ is directly inside this folder
$oldPack = "$data\home-template\common\main\sh1x_svr_scripts.iwd"
$newPack = "$data\home-template\common\main\r1xo_svr_scripts.iwd"
if ((Test-Path -LiteralPath $oldPack) -and -not (Test-Path -LiteralPath $newPack)) {
    Move-Item -LiteralPath $oldPack -Destination $newPack
}
foreach ($need in "$data\scripts",
                  "$data\home-template\common\main\r1xo_svr_scripts.iwd") {
    if (-not (Test-Path -LiteralPath $need)) {
        throw "missing unified server data: $need (run tools\unify-data.ps1 or tools\import-data.ps1)"
    }
}
# archive keys: data\base\c1_keys.bin, or the 3.19 program itself (every 3.19.26.22 build carries both key
# blocks, packed or unpacked); tools\codol_export_c1_keys.py writes the file from either.
$keyExe = "$GameDir\codoMP_client_shipRetail.exe"
if (-not (Test-Path -LiteralPath "$data\base\c1_keys.bin") -and -not (Test-Path -LiteralPath $keyExe)) {
    throw "missing archive keys: neither $data\base\c1_keys.bin nor $keyExe (run tools\import-data.ps1, or `"tools\codol_export_c1_keys.py`" `"$keyExe`" `"$data\base\c1_keys.bin`")"
}
$base = "$rData\base"

$a = @(
    '+set codol_qaGamestateProbe 1', '+set codol_qaSnapshotProbe 1', '+set codol_qaUsermoveProbe 1',
    '+set codol_qaConstChecksum 4290080126', '+set codol_pushSecureProfile 0',
    '+set codol_qaEntityTypes 1', '+set codol_qaHud 1',
    '+set codol_scriptErrorsFatal 0', '+set codol_dtlsQa 1', "+set rcon_password $(Q $Rcon)", '+set dedicated 1',
    # these two must be full paths: with a relative one the server exits at once (code 3) before opening its log.
    # They are worked out here from this folder, so no config file holds them
    "+set fs_basepath $(Q "$data\base")", "+set fs_homepath $(Q $serverHome)",
    "+set codol_zonePath $(Q "$base\client_shipRetail\chinese")",
    '+set net_enabled 1', "+set net_ip $BindIp",
    "+set net_port $Port", '+set logfile 1', '+set developer 0',
    "+set sv_fps $(if ($zm) { 20 } else { 30 })",
    "+set codol_scriptPath $(Q "$rData\scripts")", "+set codol_scriptOverlay $(Q "$rData\overlays\r1dbg")",
    "+set codol_scriptNativeOverlay $(Q "$rRoot\scripts\overlay319")",
    "+set codol_scriptR1Path $(Q "$rRoot\scripts\r1")",
    "+set codol_securityKeyPath $(Q (Rel $securityKey))",
    "+set codol_admissionPath $(Q "$rData\state\game_admissions.txt")", '+set codol_admissionRequired 0',
    "+set codol_profilePath $(Q "$rData\state\profiles")", "+set codol_zoneType $(if ($zm) { 'zm' } else { 'mp' })"
)
if (Test-Path "$data\zones-compat") { $a += "+set codol_qaZonePath $(Q "$rData\zones-compat")" }
# the archive keys are read from the 3.19 client's own program: both the packed retail exe (~7.5 MB) and the
# unpacked image carry the two key blocks, which the server locates by SHA-256. -OldKeys, or a program that
# cannot supply them, leaves codol_clientExe unset so the server reads data\base\c1_keys.bin instead.
if (-not $OldKeys -and (Test-Path -LiteralPath $keyExe)) {
    $a += "+set codol_clientExe $(Q (Rel $keyExe))"
}
# streamed models: prefer loose decoded data\models if present; otherwise decode lf_*.ifs in memory
if (Test-Path "$data\models") { $a += "+set codol_319ModelPath $(Q "$rData\models")" }
$a += "+set codol_319ModelCachePath $(Q "$rData\cache\models")"
if ($QaModels -and (Test-Path "$data\models-qa-3.3.3.3")) { $a += "+set codol_qaModelPath $(Q "$rData\models-qa-3.3.3.3")" }
if ($private) { $a = @("+set sv_hostname $(Q $(if ($Cheats) { 'r1xo private match' } else { 'r1xo hosted match' }))") + $a }
# the level is the map, or the mp_* level behind a coop_survival_<level> mission zone; the playlist may name
# either the mission zone (coop_survival_mp_x) or the level (mp_x), so normalize both for every mode.
$levelMap = $Map
if ($Map -match '^coop_survival_(.+)$') { $levelMap = $Matches[1] }
if (-not $zm) {
    $sessionMap = if ($Map -match '^coop_survival_') { $Map } elseif ($Gametype -eq 'coop') { "coop_survival_$Map" } else { $Map }
    $a += "+set codol_sessionMap $sessionMap"
}
# usermaps: the folder r1-mod's client reads (<game>\usermaps\<map>\<map>.ff); R1_USERMAPS overrides
$usermaps = if ($env:R1_USERMAPS) { $env:R1_USERMAPS } else { "$GameDir\usermaps" }
$usermaps = Resolve-From $usermaps $root
$a += @(
    '+exec codomp319.cfg', "+set codol_319ZonePath $(Q "$GameDir\client_shipRetail\chinese")",
    "+set codol_usermapsPath $(Q "$usermaps")",
    "+set codol_319IipsPath $(Q "$GameDir")", "+set codol_319CachePath $(Q "$rData\cache\zones")",
    "+set codol_319ReferencePath $(Q "$rData\319ref")"
)
if ($private) {
    # weapon tracing floods the log on every weapon switch; a release private
    # match leaves it off, the debug build keeps it on by default.
    # R1_PRIVATE_TRACE=1/0 forces it either way.
    $privateTrace = if ($env:R1_PRIVATE_TRACE -eq '1') { 1 }
                    elseif ($env:R1_PRIVATE_TRACE -eq '0') { 0 }
                    elseif ($Exe -match '_debug\.exe$') { 1 }
                    else { 0 }
    $a += "+set codol_319TracePmWeapon $privateTrace"
}
if ($zm) {
    $a += @(
        "+set sv_mapRotation `"map $Map`"", "+set sv_mapRotationCurrent `"map $Map`"", '+set scr_codol_bots 0'
    )
}
$a += @("+set g_gametype $Gametype", '+set codol_319WorldGunLink 1', '+set bg_bounces 0')
if ($Master -and $Master -ne '-') { $a += "+set sv_master1 $Master" }
if ($JoinPassword -and $JoinPassword -ne '-') { $a += "+set r1_joinPassword $(Q $JoinPassword)" }
if ($Mod) {
    if ($Mod -notmatch '^[A-Za-z0-9_.-]+$' -or $Mod -match '\.\.') { throw "Invalid -Mod name: $Mod" }
    $modCandidates = @(
        "$root\mods\$Mod",
        "$data\overlays\$Mod",
        (Join-Path (Split-Path $root -Parent) "client\mods\$Mod"),
        (Join-Path (Split-Path $root -Parent) "mods\$Mod")
    )
    $modDir = $modCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($modDir) { $a += "+set codol_scriptOverlay $(Q (Rel $modDir))" }
    $a += "+set r1_clientMod $(Q $Mod)"
}
if ($FastDl) {
    if ($FastDl -notmatch '^https?://') { throw "Invalid -FastDl URL (must start with http:// or https://): $FastDl" }
    $a += @('+set sv_wwwDownload 1', "+set sv_wwwBaseURL $(Q $FastDl.TrimEnd('/'))")
}
if ($Gametype -match '^(coop|survival)$') {
    # tells the server's asset-category resolver to mount common_gametype_coop for this mp_* level; the server
    # consumes it on the map spawn and resets fs_game itself
    $a += '+set fs_game coop'
}
$a += if ($Cheats) { "+devmap $levelMap" } else { "+map $levelMap" }

if (-not $LegacyAssetOrder) {
    # each tried on its own and together on all 84 maps. Left on the old order: effects and weapons (new warnings)
    # and model surfaces (a UAV model then fails to load)
    $a = @('+set codol_319FirstTypes "physpreset collmap tracer vehicle attachment soundcurve loadedsound sound material xmodel xanim"') + $a
}
if ($DryRun) { $Exe; $a; return }
function Test-UdpPortInUse([int] $p) {
    return [bool]([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveUdpListeners() | Where-Object { $_.Port -eq $p })
}
if (Test-UdpPortInUse $Port) {
    if ($private) {
        # Private matches (devmap / host on 28970) replace any older codoMP_319 server bound to the same port.
        $existing = Get-CimInstance Win32_Process -Filter "Name LIKE 'codoMP_319%'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -match "(?:^|\s)net_port\s+$Port(?:\s|$)" }
        foreach ($proc in $existing) {
            Write-Host "Stopping existing private codoMP_319 (pid $($proc.ProcessId)) on UDP $Port..."
            Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
        }
        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        while ((Test-UdpPortInUse $Port) -and [DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 100
        }
    }
    if (Test-UdpPortInUse $Port) {
        throw "UDP port $Port is already in use (another server?). Pick another with -Port."
    }
}

# the home: scripts archive, bot names, anim trees and raw files from the template, config written fresh
New-Item -ItemType Directory -Force "$serverHome\main" | Out-Null
$mainSrc = "$data\home-template\common\main"
$stalePack = "$serverHome\main\sh1x_svr_scripts.iwd"
if (Test-Path -LiteralPath $stalePack) { Remove-Item -LiteralPath $stalePack -Force }
foreach ($file in 'r1xo_svr_scripts.iwd', 'botnames.txt') {
    $src = Get-Item "$mainSrc\$file"
    $dstPath = "$serverHome\main\$file"
    if (-not (Test-Path $dstPath) -or (Get-Item $dstPath).Length -ne $src.Length -or (Get-Item $dstPath).LastWriteTimeUtc -ne $src.LastWriteTimeUtc) {
        Copy-Item $src.FullName $dstPath -Force
    }
}
foreach ($sub in 'codol_animtrees', 'codol_rawfiles') {
    if ((Test-Path "$template\$sub") -and -not (Test-Path "$serverHome\$sub")) {
        Copy-Item "$template\$sub" "$serverHome\$sub" -Recurse
    }
}
$cfg = Get-Content "$root\config\codomp319.$(if ($zm) { 'zm' } else { 'mp' }).cfg.in" -Raw
$rawDir = if (Test-Path "$data\rawfiles") { "$rData\rawfiles" } elseif (Test-Path "$data\319raw") { "$rData\319raw" } else { '' }
$cfg = $cfg.Replace('{DATA}', $rData).Replace('{RAW}', $rawDir).Replace('{GAME}', (Rel $GameDir))
# g_gametype is latched and the config runs last: the chosen mode goes into the config itself
$cfg = $cfg -replace '(?m)^set g_gametype .*$', "set g_gametype $Gametype"
# multiplayer reads 3.19's animated-prop and vehicle animation trees (the config template; checked with a client on
# mp_highrise). Published animation numbers point into the client's own trees
if ($QaAnimTrees) { $cfg = $cfg.Replace(' animtrees/animated_props.atr animtrees/vehicles.atr', '') }
if ($private -and -not $PSBoundParameters.ContainsKey('Motd')) {
    # ^: = rainbow, ^< = server custom colour (sv_customTextColor; safe alias for ^; in getinfo and cfg)
    $Motd = '^:r1xo ^<Custom Game ^7| Press ^5~ ^7console, ^5F6 ^7browser, ^5F8 ^7DevGui'
}
if ($private -and -not $PSBoundParameters.ContainsKey('CustomTextColor')) {
    $CustomTextColor = '1 0.7 0'
}
$cfgExtra = @()
if ($CustomTextColor) { $cfgExtra += "set sv_customTextColor `"$($CustomTextColor -replace '"', '')`"" }
if ($Motd) { $cfgExtra += "set sv_motd `"$($Motd -replace '"', "'")`"" }
if ($cfgExtra.Count -gt 0) {
    $cfg = $cfg.TrimEnd("`r", "`n") + "`r`n" + ($cfgExtra -join "`r`n") + "`r`n"
}
[IO.File]::WriteAllText("$serverHome\main\codomp319.cfg", $cfg)

if ($PrepareOnly) { $Exe; $a; return }

$env:CODOL_NO_ERROR_BOX = '1'   # a fatal error goes to the log, not a topmost box
$style = if ($Hidden) { 'Hidden' } else { 'Minimized' }
$p = Start-Process -FilePath $Exe -ArgumentList ($a -join ' ') -WorkingDirectory "$root\bin" -WindowStyle $style -PassThru
"codoMP_319 ($Mode) pid $($p.Id) on ${BindIp}:$Port, $Gametype on $Map. Log: $serverHome\main\qconsole.log"
