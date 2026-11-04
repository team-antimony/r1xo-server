# Build bin\codol_archive_replay.exe: tools/codol_archive.c with the zone replay harness (Windows, msys2 mingw32).
$env:TMP = Join-Path (Split-Path -Parent $PSScriptRoot) 'obj\_tmp'; New-Item -ItemType Directory -Force $env:TMP | Out-Null; $env:TEMP = $env:TMP
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH
Set-Location (Split-Path -Parent $PSScriptRoot)
$inc = (Get-ChildItem src\codol -Directory | ForEach-Object { "-Isrc/codol/$($_.Name)" }) + @('-Isrc')
$src = @('tools/codol_archive.c') + (@('assets','fastfile','client_crypto','load_blocks','xmodel_skeleton','xmodel_native',
    'xmodel_bounds','asset_stream','xmodel_collision') | ForEach-Object { "src/codol/assets/codol_$_.c" }) +
    (@('inflate','inffast','inftrees','adler32','crc32') | ForEach-Object { "src/zlib/$_.c" })
& gcc -m32 -O1 -DCODOL_ARCHIVE_REPLAY @inc @src -Llib -lmbedcrypto -lm -o bin/codol_archive_replay.exe
exit $LASTEXITCODE
