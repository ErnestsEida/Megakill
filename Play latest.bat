@echo off
cd /d "%~dp0"
if not exist "exports\v0.4.0\windows\REDLINE.exe" powershell -NoProfile -Command "Expand-Archive -Force exports\v0.4.0\REDLINE_Windows.zip exports\v0.4.0\windows"
start "" "exports\v0.4.0\windows\REDLINE.exe"
