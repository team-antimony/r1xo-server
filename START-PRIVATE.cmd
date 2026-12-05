@echo off
rem Private match server for r1-mod's `devmap` / `host` (r1xo.ini net_private_server=).
rem Usage: START-PRIVATE.cmd <port> <map> <gametype> <rcon_password> [bind ip] [master|-] [join password|-] [map|devmap]
rem The settings live in start-server.ps1; this only translates the launcher arguments.
setlocal
set PORT=%~1
set MAP=%~2
set GT=%~3
set RCON=%~4
set BINDIP=%~5
if "%PORT%"=="" set PORT=28970
if "%MAP%"=="" set MAP=mp_nuked
if "%GT%"=="" set GT=war
if "%RCON%"=="" set RCON=r1modlocal
if "%BINDIP%"=="" set BINDIP=127.0.0.1
set EXTRA=
if not "%~6"=="" if not "%~6"=="-" set EXTRA=%EXTRA% -Master %~6
if not "%~7"=="" if not "%~7"=="-" set EXTRA=%EXTRA% -JoinPassword %~7
if /i not "%~8"=="map" set EXTRA=%EXTRA% -Cheats
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-server.ps1" -Mode private -Port %PORT% -Map %MAP% -Gametype %GT% -Rcon %RCON% -BindIp %BINDIP% %EXTRA%
