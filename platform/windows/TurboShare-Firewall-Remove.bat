@echo off
REM Turbo Share - remove the firewall rules.
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "foreach ($n in @('TurboShare-App-In','TurboShare-App-Out','TurboShare-TCP-In','TurboShare-UDP-In','TurboShare-UDP-Out')) { Remove-NetFirewallRule -DisplayName $n -ErrorAction SilentlyContinue }; Write-Host 'Removed.'"
pause
