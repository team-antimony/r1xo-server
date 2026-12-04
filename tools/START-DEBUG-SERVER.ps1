<#
    Launch the r1xo 3.19 DEBUG dedicated server (bin\codoMP_319_debug.exe)
    configured for maximum bug-hunting visibility:
      - Uses port 28968 by default (-NoMaster, -Cheats) so it never collides
        with live servers (28962 / 28970).
      - Enables +set developer 1, +set developer_script 1, +set logfile 2.
      - Optional opt-in subsystem trace presets (all OFF by default), all gated
        on the single codol_debugTrace master switch:
          -TraceMove     : codol_debugTrace 1 (movement / prediction only)
          -TraceVerbose  : codol_debugTrace 2 (C1 pmove step/ground/slide, mantle
                           start/end, bot and weapon state)
          -TraceNet      : codol_traceUsercmdBase 2, codol_319TraceMove 1
          -TraceWeapon   : codol_319TracePmWeapon 1, codol_319TraceTorso 1,
                           bg_weaponTraceAds 1, codol_traceMissiles 1
          -TraceEntities : codol_319TraceActors 1, codol_319TraceAnims 1,
                           codol_319TraceCorpses 1
          -TraceAll      : enables every preset above
      - -Production runs the retail script semantics: developer 0 makes the GSC
        compiler drop /# ... #/ developer blocks (with developer 1 _teams.gsc's
        developer-only getPlayerData loop runs and floods the log). Use it for a
        spec capture; keep the developer default for bisecting a C-side bug.
      - Reuses start-server.ps1 -PrepareOnly for all paths/configs/home setup.
      - Automatically runs tools\symbolize-crash.ps1 and reports any newly
        written .dmp minidump if the server crashes on exit.

    Usage:
      powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1
      powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1 -Build -Map mp_raid -Gametype dm
      powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1 -TraceWeapon -TraceNet
      powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1 -Production -TraceAll
      powershell -ExecutionPolicy Bypass -File tools\START-DEBUG-SERVER.ps1 -Hidden -NoWait
#>
param(
    [ValidateSet('mp', 'zm', 'private')] [string] $Mode = 'mp',
    [int] $Port = 28968,
    [string] $Map = '',
    [string] $Gametype = '',
    [string] $BindIp = '127.0.0.1',
    [string] $GameDir = '',
    [switch] $Build,
    [switch] $Hidden,
    [switch] $NoWait,
    [switch] $TraceMove,
    [switch] $TraceVerbose,
    [switch] $TraceNet,
    [switch] $TraceWeapon,
    [switch] $TraceEntities,
    [switch] $TraceAll,
    [switch] $Production,
    [switch] $StrictAsserts,
    [switch] $StrictSpec,
    [string[]] $ExtraArgs = @()
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$binDir = Join-Path $repo 'bin'
$debugExe = Join-Path $binDir 'codoMP_319_debug.exe'
$buildDebug = Join-Path $PSScriptRoot 'BUILD-CODOL-DEBUG.ps1'
$symbolize  = Join-Path $PSScriptRoot 'symbolize-crash.ps1'
$startMain  = Join-Path $repo 'start-server.ps1'

if ($Build -or -not (Test-Path $debugExe)) {
    Write-Host 'Building debug server first...' -ForegroundColor Cyan
    & $buildDebug
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

# Prepare home/config via start-server.ps1 -PrepareOnly so all paths and cfg
# stay in sync with the main launcher without duplicating config logic.
$prepParams = @{
    Mode        = $Mode
    Port        = $Port
    BindIp      = $BindIp
    NoMaster    = $true
    Cheats      = $true
    Exe         = $debugExe
    PrepareOnly = $true
}
if ($Map)      { $prepParams.Map      = $Map }
if ($Gametype) { $prepParams.Gametype = $Gametype }
if ($GameDir)  { $prepParams.GameDir  = $GameDir }

$prepOut = & $startMain @prepParams
if (-not $prepOut -or $prepOut.Count -lt 2) {
    throw 'start-server.ps1 -PrepareOnly did not return executable and arguments.'
}

$exePath = $prepOut[0]
$argsList = @($prepOut[1..($prepOut.Count - 1)])

# Base bug-hunting cvars (injected ahead of +map so diagnostics fire during map load).
$debugCvars = @(
    '+set developer 1',
    '+set developer_script 1',
    '+set logfile 2',
    '+set sv_cheats 1'
)
if ($Production) {
    # Retail script semantics: the GSC compiler drops /# ... #/ developer blocks.
    $debugCvars = $debugCvars -replace '^\+set developer 1$', '+set developer 0'
    $debugCvars = $debugCvars -replace '^\+set developer_script 1$', '+set developer_script 0'
}

$traceEnabled = @()
if ($TraceMove -or $TraceAll) {
    $debugCvars += '+set codol_debugTrace 1'
    $traceEnabled += 'Move(codol_debugTrace=1)'
}
if ($TraceVerbose -or $TraceAll) {
    # The master gate: C1 pmove substeps, mantle start/end, bot and weapon state.
    $debugCvars += '+set codol_debugTrace 2'
    $traceEnabled += 'Verbose(codol_debugTrace=2)'
}
if ($TraceNet -or $TraceAll) {
    $debugCvars += '+set codol_traceUsercmdBase 2'
    $debugCvars += '+set codol_319TraceMove 1'
    $traceEnabled += 'Net(codol_traceUsercmdBase=2, codol_319TraceMove=1)'
}
if ($TraceWeapon -or $TraceAll) {
    $debugCvars += '+set codol_319TracePmWeapon 1'
    $debugCvars += '+set codol_319TraceTorso 1'
    $debugCvars += '+set bg_weaponTraceAds 1'
    $debugCvars += '+set codol_traceMissiles 1'
    $traceEnabled += 'Weapon(codol_319TracePmWeapon=1, codol_319TraceTorso=1, bg_weaponTraceAds=1, codol_traceMissiles=1)'
}
if ($TraceEntities -or $TraceAll) {
    $debugCvars += '+set codol_319TraceActors 1'
    $debugCvars += '+set codol_319TraceAnims 1'
    $debugCvars += '+set codol_319TraceCorpses 1'
    $traceEnabled += 'Entities(codol_319TraceActors=1, codol_319TraceAnims=1, codol_319TraceCorpses=1)'
}
if ($StrictSpec) {
    $debugCvars += '+set codol_specStrict 1'
    $traceEnabled += 'StrictSpec(codol_specStrict=1)'
}
if ($ExtraArgs.Count -gt 0) {
    $debugCvars += $ExtraArgs
}

# start-server.ps1 sets developer 0 / logfile 1 / trace 0 for a normal private
# match; the debug cvars must come last so this launcher actually overrides them.
$finalArgs = $argsList + $debugCvars

$crashLog = Join-Path $binDir 'codol_crash.txt'
$crashBefore = if (Test-Path $crashLog) { (Get-Item $crashLog).Length } else { 0 }
$startTimeUtc = [DateTime]::UtcNow

$env:CODOL_NO_ERROR_BOX = '1'
if ($StrictAsserts) {
    $env:CODOL_ASSERT_FATAL = '1'
} else {
    Remove-Item Env:CODOL_ASSERT_FATAL -ErrorAction SilentlyContinue
}
$winStyle = if ($Hidden) { 'Hidden' } else { 'Normal' }

Write-Host "Starting DEBUG server: $exePath" -ForegroundColor Red
Write-Host ("  Port={0} Mode={1} developer=1 developer_script=1 logfile=2 (RCON: codol_spec_report)" -f $Port, $Mode) -ForegroundColor Gray
if ($traceEnabled.Count -gt 0) {
    Write-Host ("  Traces: {0}" -f ($traceEnabled -join '; ')) -ForegroundColor Yellow
}

$proc = Start-Process -FilePath $exePath -ArgumentList ($finalArgs -join ' ') -WorkingDirectory $binDir -WindowStyle $winStyle -PassThru
Write-Host "  PID $($proc.Id)"

if ($NoWait) {
    exit 0
}

Write-Host 'Waiting for debug server to exit (Ctrl+C to detach)...' -ForegroundColor DarkGray
$proc.WaitForExit()
Write-Host ("Debug server exited with code {0} (0x{1:x8})." -f $proc.ExitCode, ($proc.ExitCode -band 0xffffffff)) -ForegroundColor Yellow

$crashAfter = if (Test-Path $crashLog) { (Get-Item $crashLog).Length } else { 0 }
$newDumps = @(Get-ChildItem -Path $binDir -Filter 'codol_crash_*.dmp' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTimeUtc -ge $startTimeUtc.AddSeconds(-2) } |
    Sort-Object LastWriteTimeUtc -Descending)

if ($newDumps.Count -gt 0) {
    Write-Host ''
    foreach ($dmp in $newDumps) {
        Write-Host ("Minidump written: {0} ({1:N0} bytes)" -f $dmp.FullName, $dmp.Length) -ForegroundColor Magenta
    }
}

if ($crashAfter -gt $crashBefore) {
    Write-Host ''
    Write-Host 'New crash detected in bin\codol_crash.txt -- symbolizing:' -ForegroundColor Red
    & $symbolize -CrashFile $crashLog -Exe $exePath
}
exit $proc.ExitCode
