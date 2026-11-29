@echo off
rem A dedicated 3.19 server. Arguments go to server\start-server.ps1, e.g.:
rem   host.cmd                            multiplayer, war on mp_nuked, UDP 28962
rem   host.cmd -Map mp_raid -Gametype dm
rem   host.cmd -Mode zm                   zombies, UDP 28966
cd /d "%~dp0"
"%~dp0python\python.exe" -E -s "%~dp0tools\first_run.py"
if errorlevel 1 (pause & exit /b 1)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0server\start-server.ps1" %*
set RESULT=%ERRORLEVEL%
if "%~1"=="" pause
exit /b %RESULT%
