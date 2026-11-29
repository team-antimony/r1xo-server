<#
    Writes MANIFEST.sha256 into a staged folder (every file's SHA-256, size and relative path), zips the folder, and
    checks the zip by extracting it to a new folder and comparing every file with the manifest.

      tools\finalize-portable.ps1 -Folder D:\r1-portable -Zip D:\r1-portable.zip -CheckInto D:\r1-unzip-check

    The folder must be freshly staged (never launched): the manifest would otherwise record keys and player data.
    The zip holds game files: private use only.
#>
param(
    [Parameter(Mandatory)] [string] $Folder,
    [Parameter(Mandatory)] [string] $Zip,
    [Parameter(Mandatory)] [string] $CheckInto
)
$ErrorActionPreference = 'Stop'
$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\')
foreach ($made in 'build', 'backend\state', 'backend\logs', 'server\data\home', 'server\data\state\securitykey.bin',
                  'game\players', 'client\profiles', 'client\r1-mod.log') {
    if (Test-Path "$Folder\$made") { throw "$made exists: this folder has been used. Stage a new one." }
}
if (Test-Path $Zip) { throw "$Zip exists" }
if (Test-Path $CheckInto) { throw "$CheckInto exists" }
$tar = "$env:SystemRoot\System32\tar.exe"

Write-Host 'manifest'
$manifest = "$Folder\MANIFEST.sha256"
if (Test-Path $manifest) { Remove-Item -LiteralPath $manifest }
$lines = Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
    '{0}  {1}  {2}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Length,
        $_.FullName.Substring($Folder.Length + 1).Replace('\', '/')
}
[IO.File]::WriteAllLines($manifest, [string[]]$lines)
Write-Host ("  {0} files" -f $lines.Count)

Write-Host 'zip (Windows tar.exe; the game packs barely compress, so this mostly takes disk speed)'
$name = Split-Path $Folder -Leaf
& $tar -a -c -f $Zip -C (Split-Path $Folder -Parent) $name
if ($LASTEXITCODE) { throw "tar failed ($LASTEXITCODE)" }
Write-Host ('  {0:N1} GB' -f ((Get-Item $Zip).Length / 1GB))

Write-Host 'extract and compare'
New-Item -ItemType Directory $CheckInto | Out-Null
& $tar -x -f $Zip -C $CheckInto
if ($LASTEXITCODE) { throw "extracting failed ($LASTEXITCODE)" }
$root = "$CheckInto\$name"
$bad = 0
foreach ($line in $lines) {
    $hash, $size, $relative = $line -split '  ', 3
    $path = Join-Path $root $relative.Replace('/', '\')
    if (-not (Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower() -ne $hash) {
        Write-Host "  MISMATCH $relative"; $bad++
    }
}
$extra = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force).Count - $lines.Count - 1   # the manifest itself
Write-Host "  $($lines.Count - $bad) of $($lines.Count) files match; unexpected extra files: $extra"
if ($bad -or $extra) { exit 1 }
exit 0
