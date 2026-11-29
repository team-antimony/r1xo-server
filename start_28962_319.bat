@echo off
rem r1-server for 3.19 clients on UDP 28962. The settings live in start-server.ps1 and config\.
rem Starts the server once; it does not restart by itself.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-server.ps1" -Mode mp %*
if errorlevel 1 pause
