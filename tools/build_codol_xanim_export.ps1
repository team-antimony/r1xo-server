# Build obj\codol_xanim_export.exe: tools/codol_xanim_export.c linked with the archive registry and the zone replay (the
# asset test's source list from the makefile), msys2 mingw32, as tools/build_codol_qa_weapon_probe.ps1 does.
# Run: obj\codol_xanim_export.exe <C1.exe | c1_keys.bin> <names.txt | a,b> <out.bin> <zone.ff>...
# r1-mod's tools\data\make_quick_xanims.ps1 runs it for the IW4 quick clips (bg_weaponSwapStyle 1).
$env:TMP = Join-Path (Split-Path -Parent $PSScriptRoot) 'obj\_tmp'; New-Item -ItemType Directory -Force $env:TMP | Out-Null; $env:TEMP = $env:TMP
$env:PATH = 'C:\msys64\mingw32\bin;C:\msys64\usr\bin;' + $env:PATH
Set-Location (Split-Path -Parent $PSScriptRoot)
$inc = (Get-ChildItem src\codol -Directory | ForEach-Object { "-Isrc/codol/$($_.Name)" }) + @('-Isrc')
$line = (Get-Content makefile | Select-String '\$\(CC\).*tests/test_codol_assets\.c' | Select-Object -First 1).Line
$src = @([regex]::Matches($line, 'src/\S+?\.c(?:pp)?(?=\s|$)') | ForEach-Object { $_.Value })
$zlib = @('inflate','inffast','inftrees','adler32','crc32' | ForEach-Object { "src/zlib/$_.c" })
& gcc -m32 -O1 -g -c -ffunction-sections -fdata-sections -D_GNU_SOURCE -DCODOL_SERVER @inc src/codol/weapon/codol_qa_weapon_native.c -o obj/_tmp/qa_weapon_native_server.o
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& gcc -m32 -O1 -g -w -ffunction-sections -fdata-sections -D_GNU_SOURCE @inc tools/codol_xanim_export.c @src obj/_tmp/qa_weapon_native_server.o src/codol/weapon/codol_qa_damage_curve.c @zlib -Llib -lmbedcrypto -lstdc++ -lm '-Wl,--gc-sections' -o obj/codol_xanim_export.exe
exit $LASTEXITCODE
