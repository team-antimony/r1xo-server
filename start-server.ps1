<#
    Starts codoMP_319 (r1-server for CoD Online 3.19 clients). Every path is inside this directory, except the
    3.19 client itself. Fill data\ first with tools\import-data.ps1.

      start-server.ps1                         multiplayer, UDP 28962, war on mp_nuked, listed with the local master
      start-server.ps1 -Map mp_raid -Gametype dm
      start-server.ps1 -Mode zm                zombies, UDP 28966, zm_asylum_sh
      start-server.ps1 -Mode private           private match, UDP 28970, devmap (sv_cheats 1), hidden window is -Hidden
      start-server.ps1 -DryRun                 print the executable and arguments, start nothing

    This is also what start_28962_319.bat and START-PRIVATE.cmd run, and the .ps1 form of r1-mod's
    private_server= launcher (-Port -Map -Gametype -Rcon -BindIp -Master -JoinPassword -Cheats -Hidden).
    Works with Windows PowerShell 5.1.

    The 3.19 client folder is, in order: -GameDir, the R1_GAME_DIR variable, the launcher's game_dir_319,
    data\local.json. A relative path in r1-mod.ini is relative to the ini's folder, one in data\local.json to this
    folder, and -GameDir / R1_GAME_DIR to the current folder.

    The server runs in bin\ and is given paths relative to it, in its arguments and in the config written to its home.
    A path on another drive stays absolute, and so do fs_basepath and fs_homepath (the server requires it).

    Launcher folder: when the folder above this one holds r1-mod.dll, the server is the launcher's. A client the
    launcher starts writes its table dumps beside the launcher, so they are read from there, as are the 3.19 folder
    picked in its settings (r1-mod.ini) and the login backend's security key.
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
    [switch] $Cheats,
    [switch] $Hidden,
    [string] $GameDir = '',
    [string] $Exe = '',
    [switch] $OldKeys,      # read the archive keys from 1.1.1.13's c1_keys.bin instead of the 3.19 client
    [switch] $QaModels,     # read streamed models from QA's folder before the 3.19 set, as before Phase 3
    [switch] $QaAnimTrees,  # multiplayer: QA's animated-prop and vehicle animation trees instead of 3.19's
    [switch] $First319,     # for a client check: 11 asset types come from the 3.19 zones first (not yet the default)
    [switch] $DryRun
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$data = "$root\data"
if (-not (Test-Path "$data\local.json")) { throw "$data is not filled yet: run tools\import-data.ps1 (see README.md)" }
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
if (-not $launcher -or -not (Test-Path (Join-Path $launcher 'r1-mod.dll'))) { $launcher = '' }
# the portable folder keeps the launcher beside the server, in client\, and the login service beside both
if (-not $launcher -and $above -and (Test-Path (Join-Path $above 'client\r1-mod.dll'))) {
    $launcher = Join-Path $above 'client'
}
if (-not $GameDir) { $GameDir = $env:R1_GAME_DIR }
if ($GameDir) { $GameDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($GameDir) }
if (-not $GameDir -and $launcher -and (Test-Path "$launcher\r1-mod.ini")) {
    $line = Select-String -Path "$launcher\r1-mod.ini" -Pattern '^\s*game_dir_319\s*=\s*(.*?)\s*$' | Select-Object -First 1
    if ($line) { $GameDir = Resolve-From $line.Matches[0].Groups[1].Value $launcher }
}
if (-not $GameDir) { $GameDir = Resolve-From (Get-Content "$data\local.json" -Raw | ConvertFrom-Json).GameDir $root }
$GameDir = $GameDir.TrimEnd('\')
if (-not (Test-Path "$GameDir\client_shipRetail\chinese")) { throw "not a 3.19 client folder: $GameDir" }
# where r1-mod's client writes its dumps (r1-mod_*319*, r1-mod_tables319\): beside the launcher, else in the game
$dumps = if ($launcher -and (Test-Path "$launcher\r1-mod_cstypes319.bin")) { $launcher } else { $GameDir }
$securityKey = "$data\state\securitykey.bin"
if ($launcher -and (Test-Path "$launcher\backend\state\securitykey.bin")) {
    $securityKey = "$launcher\backend\state\securitykey.bin"
}

# r1-mod's launcher contract passes -Port without -Mode: that is a private match
if ($PSBoundParameters.ContainsKey('Port') -and $PSBoundParameters.ContainsKey('Rcon') -and
    -not $PSBoundParameters.ContainsKey('Mode')) { $Mode = 'private' }
$zm = $Mode -eq 'zm'
$private = $Mode -eq 'private'
$defaultPort = @{ mp = 28962; zm = 28966; private = 28970 }[$Mode]
if (-not $Port) { $Port = $defaultPort }
if (-not $Map) { $Map = if ($zm) { 'zm_asylum_sh' } else { 'mp_nuked' } }
if (-not $Gametype) { $Gametype = if ($zm) { 'zm' } else { 'war' } }
# the dedicated servers are listed with the local master; a private match only when asked to
if (-not $Master -and -not $private -and -not $NoMaster) { $Master = '127.0.0.1:20810' }
if ($Mode -eq 'mp' -and $Cheats) { $Master = '' }

# which build. A private match runs the same exe as the dedicated server on 28962 when one is up
# (host and dedicated always match). R1_PRIVATE_EXE or -Exe overrides: a name in bin\ or a full path.
if (-not $Exe -and $private) { $Exe = $env:R1_PRIVATE_EXE }
if (-not $Exe -and $private) {
    # only a program of this folder: another folder's may be an older build that this launcher's settings do not fit
    $Exe = Get-CimInstance Win32_Process |
        Where-Object { $_.Name -like 'codoMP_319*' -and $_.CommandLine -match 'net_port 28962' -and
                       $_.ExecutablePath -like "$root\bin\*" } |
        Select-Object -First 1 -ExpandProperty ExecutablePath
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
$tables = "$rData\tables"
$base = "$rData\base-1.1.1.13"

$a = @(
    '+set codol_qaGamestateProbe 1', '+set codol_qaSnapshotProbe 1', '+set codol_qaUsermoveProbe 1',
    "+set codol_qaTypesPath $(Q "$rData\state\qa_cs_types.bin")", '+set codol_qaConstChecksum 4290080126',
    "+set codol_qaWeaponKeysPath $(Q "$tables\319\qa_client_weapon_keys.tsv")", '+set codol_pushSecureProfile 0',
    "+set codol_qaNcsPath $(Q "$tables\qa_ncs.tsv")", "+set codol_qaAnimsPath $(Q "$tables\qa_player_anims.tsv")",
    "+set codol_qaGunBasesPath $(Q "$tables\319\qa_gun_bases.tsv")",
    "+set codol_qaPartsPath $(Q "$tables\319\qa_parts.tsv")",
    "+set codol_qaReplicatedPath $(Q "$tables\qa_replicated_dvars.tsv")", '+set codol_qaEntityTypes 1',
    "+set codol_qaWeaponTimesPath $(Q "$tables\qa_weapon_times.tsv")",
    "+set codol_qaWeaponPartsPath $(Q "$tables\319\qa_weapon_parts.tsv")",
    "+set codol_qaWeaponCamosPath $(Q "$tables\319\qa_weapon_camos.tsv")",
    "+set codol_qaWeaponDefaultsPath $(Q "$tables\319\qa_weapon_defaults.tsv")", '+set codol_qaHud 1',
    '+set codol_scriptErrorsFatal 0', '+set codol_dtlsQa 1', "+set rcon_password $(Q $Rcon)", '+set dedicated 1',
    # these two must be full paths: with a relative one the server exits at once (code 3) before opening its log.
    # They are worked out here from this folder, so no config file holds them
    "+set fs_basepath $(Q "$data\base-1.1.1.13")", "+set fs_homepath $(Q $serverHome)",
    "+set codol_zonePath $(Q "$base\client_shipRetail\chinese")",
    "+set codol_qaZonePath $(Q "$rData\zones-qa-3.3.3.3")",
    '+set net_enabled 1', "+set net_ip $BindIp",
    "+set net_port $Port", "+set logfile $(if ($private) { 1 } else { 2 })", '+set developer 0',
    "+set sv_fps $(if ($zm) { 20 } else { 30 })",
    "+set codol_scriptPath $(Q "$rData\scripts-1.1.1.13")", "+set codol_scriptOverlay $(Q "$rData\overlays\r1dbg")",
    "+set codol_scriptNativeOverlay $(Q "$rRoot\scripts\overlay319")",
    "+set codol_scriptR1Path $(Q "$rRoot\scripts\r1")",
    "+set codol_securityKeyPath $(Q (Rel $securityKey))",
    "+set codol_admissionPath $(Q "$rData\state\game_admissions.txt")", '+set codol_admissionRequired 0',
    "+set codol_profilePath $(Q "$rData\state\profiles")", "+set codol_zoneType $(if ($zm) { 'zm' } else { 'mp' })"
)
# the archive keys come from the 3.19 client's own program, which every install has
$keyExe = "$GameDir\codoMP_client_shipRetail.exe"
if (-not $OldKeys -and (Test-Path -LiteralPath $keyExe)) { $a += "+set codol_clientExe $(Q (Rel $keyExe))" }
# streamed models: 3.19's own decoded set (every mode; the folder began as the zombies one). The server still asks
# 1.1.1.13's archives first. Without codol_qaModelPath it looks two levels above codol_qaZonePath, where data\ has none
$a += "+set codol_319ModelPath $(Q "$rData\zm\models-319")"
if ($QaModels) { $a += "+set codol_qaModelPath $(Q "$rData\models-qa-3.3.3.3")" }
if ($private) { $a = @("+set sv_hostname $(Q $(if ($Cheats) { 'r1 private match' } else { 'r1 hosted match' }))") + $a }
if (-not $zm) { $a += "+set codol_sessionMap $Map" }
# usermaps: the folder r1-mod's client reads (<game>\usermaps\<map>\<map>.ff); R1_USERMAPS overrides
$usermaps = if ($env:R1_USERMAPS) { $env:R1_USERMAPS } else { "$GameDir\usermaps" }
$usermaps = Resolve-From $usermaps $root
$a += @(
    '+exec codomp319.cfg', "+set codol_319ZonePath $(Q "$(Rel $GameDir)\client_shipRetail\chinese")",
    "+set codol_319MapZonePath $(Q "$rData\zones-319-maps")", "+set codol_usermapsPath $(Q (Rel $usermaps))",
    '+set bg_legacyTimings 1', '+set bg_legacyDoubleTap 1', '+set bg_legacyAnims 1'
)
if ($private) {
    # weapon tracing floods the log on every weapon switch; R1_PRIVATE_TRACE=1 turns it on
    $a += "+set codol_319TracePmWeapon $(if ($env:R1_PRIVATE_TRACE -eq '1') { 1 } else { 0 })"
}
if ($zm) {
    $a += @(
        "+set codol_319CategoryTables $(Q "$rData\zm\category-tables")",
        "+set sv_mapRotation `"map $Map`"", "+set sv_mapRotationCurrent `"map $Map`"", '+set scr_codol_bots 0'
    )
}
$a += @("+set g_gametype $Gametype", '+set codol_319WorldGunLink 1', '+set bg_bounces 1')
if ($Master -and $Master -ne '-') { $a += "+set sv_master1 $Master" }
if ($JoinPassword -and $JoinPassword -ne '-') { $a += "+set r1_joinPassword $(Q $JoinPassword)" }
$a += if ($Cheats) { "+devmap $Map" } else { "+map $Map" }

if ($First319) {
    # each tried on its own and together on all 84 maps. Left on the old order: effects and weapons (new warnings)
    # and model surfaces (a UAV model then fails to load)
    $a = @('+set codol_319FirstTypes "physpreset collmap tracer vehicle attachment soundcurve loadedsound sound material xmodel xanim"') + $a
}
if ($DryRun) { $Exe; $a; return }
if (Get-NetUDPEndpoint -LocalPort $Port -ErrorAction SilentlyContinue) {
    throw "UDP port $Port is already in use (another server?). Pick another with -Port."
}

# the home: scripts archive, bot names, anim trees and raw files from the template, config written fresh
New-Item -ItemType Directory -Force "$serverHome\main" | Out-Null
foreach ($file in 'sh1x_svr_scripts.iwd', 'botnames.txt') {
    Copy-Item "$template\main\$file" "$serverHome\main\" -Force
}
foreach ($sub in 'codol_animtrees', 'codol_rawfiles') {
    if ((Test-Path "$template\$sub") -and -not (Test-Path "$serverHome\$sub")) {
        Copy-Item "$template\$sub" "$serverHome\$sub" -Recurse
    }
}
$cfg = Get-Content "$root\config\codomp319.$(if ($zm) { 'zm' } else { 'mp' }).cfg.in" -Raw
$cfg = $cfg.Replace('{DATA}', (Rel $data)).Replace('{GAME}', (Rel $dumps))
# a map table the backend generated lands in the game folder; the server looks for it beside the other dumps
$mapTable = "r1-mod_ncs319_$Map.tsv"
if ($dumps -ne $GameDir -and -not (Test-Path "$dumps\$mapTable") -and (Test-Path "$GameDir\$mapTable")) {
    Copy-Item "$GameDir\$mapTable" "$dumps\"
}
# g_gametype is latched and the config runs last: the chosen mode goes into the config itself
$cfg = $cfg -replace '(?m)^set g_gametype .*$', "set g_gametype $Gametype"
# multiplayer reads 3.19's animated-prop and vehicle animation trees (the config template; checked with a client on
# mp_highrise). Published animation numbers point into the client's own trees
if ($QaAnimTrees) { $cfg = $cfg.Replace(' animtrees/animated_props.atr animtrees/vehicles.atr', '') }
[IO.File]::WriteAllText("$serverHome\main\codomp319.cfg", $cfg)

$env:CODOL_NO_ERROR_BOX = '1'   # a fatal error goes to the log, not a topmost box
$style = if ($Hidden) { 'Hidden' } else { 'Minimized' }
$p = Start-Process -FilePath $Exe -ArgumentList ($a -join ' ') -WorkingDirectory "$root\bin" -WindowStyle $style -PassThru
"codoMP_319 ($Mode) pid $($p.Id) on ${BindIp}:$Port, $Gametype on $Map. Log: $serverHome\main\qconsole.log"
