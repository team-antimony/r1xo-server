@echo off
rem Dedicated 3.19 server. Arguments go to server\start-server.ps1, e.g.:
rem   host.cmd -GameDir "D:\CODOL_3.19.26.22"   first time (saved in server\data\local.json)
rem   host.cmd                                  MP, war on mp_nuked, UDP 28962
rem   host.cmd -Map mp_raid -Gametype dm
cd /d "%~dp0"
if exist "%~dp0python\python.exe" if exist "%~dp0tools\first_run.py" (
    "%~dp0python\python.exe" -E -s "%~dp0tools\first_run.py"
    if errorlevel 1 (pause & exit /b 1)
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0server\start-server.ps1" %*
set RESULT=%ERRORLEVEL%
if "%~1"=="" pause
exit /b %RESULT%
