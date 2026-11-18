# Build obj\probe_zone319.exe: tools/probe_zone319.c with r1-server's own zone loader (fastfile, container, rawfile,
# stringtable), msys2 mingw32. Run: obj\probe_zone319.exe <c1_keys.bin or C1.exe> <3.19 zone.ff>... [--find <text>]
$env:TMP = Join-Path (Split-Path -Parent $PSScriptRoot) 'obj\_tmp'; New-Item -ItemType Directory -Force $env:TMP | Out-Null; $env:TEMP = $env:TMP
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH
Set-Location (Split-Path -Parent $PSScriptRoot)
$inc = (Get-ChildItem src\codol -Directory | ForEach-Object { "-Isrc/codol/$($_.Name)" }) + @('-Isrc')
$zlib = @('inflate','inffast','inftrees','adler32','crc32' | ForEach-Object { "src/zlib/$_.c" })
& gcc -m32 -O1 -D_GNU_SOURCE @inc tools/probe_zone319.c src/codol/assets/codol_assets.c src/codol/assets/codol_fastfile.c `
    src/codol/assets/codol_client_crypto.c src/codol/assets/codol_stringtable.c @zlib -Llib -lmbedcrypto -o obj/probe_zone319.exe
exit $LASTEXITCODE
