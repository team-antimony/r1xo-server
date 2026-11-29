@echo off
rem Starts the game launcher. The launcher starts the login service itself.
cd /d "%~dp0"
"%~dp0python\python.exe" -E -s "%~dp0tools\first_run.py"
if errorlevel 1 (pause & exit /b 1)
start "" /d "%~dp0client" "%~dp0client\r1-mod.exe"
