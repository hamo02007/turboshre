@echo off
REM Turbo Share - allow through Windows Firewall (asks for Administrator).
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Requesting Administrator permission...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0TurboShare-Firewall.ps1" -ExePath "%~dp0turbo_share.exe"
pause
