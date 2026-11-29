@echo off
rem Stops the game, launcher, login service and servers that run from THIS folder. Nothing else is touched.
set "R1ROOT=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$root=$env:R1ROOT; $mine=@(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) }); foreach($p in $mine){ Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue; 'stopped ' + $p.Name }; if(-not $mine){ 'nothing from this folder is running' }"
