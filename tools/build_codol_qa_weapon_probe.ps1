# Build obj\codol_qa_weapon_probe.exe: tools/codol_qa_weapon_probe.c linked with the archive registry, the zone replay and
# the QA weapon modules (the asset test's source list from the makefile), msys2 mingw32. The QA weapon module is built
# with CODOL_SERVER for the server's inventory table, the rest as in the asset test.
# Run: obj\codol_qa_weapon_probe.exe <c1_keys.bin> csg12ss_mp,altfirecsg12ss_mp <QA common_mp.ff>
$env:TMP = Join-Path (Split-Path -Parent $PSScriptRoot) 'obj\_tmp'; New-Item -ItemType Directory -Force $env:TMP | Out-Null; $env:TEMP = $env:TMP
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH
Set-Location (Split-Path -Parent $PSScriptRoot)
$inc = (Get-ChildItem src\codol -Directory | ForEach-Object { "-Isrc/codol/$($_.Name)" }) + @('-Isrc')
$line = (Get-Content makefile | Select-String '\$\(CC\).*tests/test_codol_assets\.c' | Select-Object -First 1).Line
$src = @([regex]::Matches($line, 'src/\S+?\.c(?:pp)?(?=\s|$)') | ForEach-Object { $_.Value })
$zlib = @('inflate','inffast','inftrees','adler32','crc32' | ForEach-Object { "src/zlib/$_.c" })
& gcc -m32 -O1 -g -c -ffunction-sections -fdata-sections -D_GNU_SOURCE -DCODOL_SERVER @inc src/codol/weapon/codol_qa_weapon_native.c -o obj/_tmp/qa_weapon_native_server.o
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& gcc -m32 -O1 -g -ffunction-sections -fdata-sections -D_GNU_SOURCE @inc tools/codol_qa_weapon_probe.c @src obj/_tmp/qa_weapon_native_server.o src/codol/weapon/codol_qa_damage_curve.c @zlib -Llib -lmbedcrypto -lstdc++ -lm '-Wl,--gc-sections' -o obj/codol_qa_weapon_probe.exe
exit $LASTEXITCODE
