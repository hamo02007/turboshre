# ============================================================
#  Turbo Share - Windows Defender Firewall rules
#  Run as Administrator (TurboShare-Firewall.bat does it for you).
#  Allows on Private AND Public networks:
#    TCP 48620 (control) / 48622 (high-speed data) / 48623-48624 (encrypted)
#    TCP 48630-48639 (WebShare)   UDP 48621 (auto-discovery, in + out)
#    turbo_share.exe itself (in + out)
#  + enables the built-in "Network Discovery" group.
# ============================================================
param([string]$ExePath = "")

$ErrorActionPreference = 'SilentlyContinue'
if (-not $ExePath) { $ExePath = Join-Path $PSScriptRoot 'turbo_share.exe' }

$names = @('TurboShare-App-In','TurboShare-App-Out','TurboShare-TCP-In','TurboShare-UDP-In','TurboShare-UDP-Out')
foreach ($n in $names) { Remove-NetFirewallRule -DisplayName $n }

if (Test-Path $ExePath) {
  New-NetFirewallRule -DisplayName 'TurboShare-App-In'  -Direction Inbound  -Program $ExePath -Action Allow -Profile Any | Out-Null
  New-NetFirewallRule -DisplayName 'TurboShare-App-Out' -Direction Outbound -Program $ExePath -Action Allow -Profile Any | Out-Null
  Write-Host "[ok] Program rules: $ExePath"
} else {
  Write-Host "[!] turbo_share.exe not found next to this script - only port rules will be added."
}

New-NetFirewallRule -DisplayName 'TurboShare-TCP-In'  -Direction Inbound  -Protocol TCP -LocalPort '48620','48622','48623','48624','48630-48639' -Action Allow -Profile Any | Out-Null
New-NetFirewallRule -DisplayName 'TurboShare-UDP-In'  -Direction Inbound  -Protocol UDP -LocalPort '48621' -Action Allow -Profile Any | Out-Null
New-NetFirewallRule -DisplayName 'TurboShare-UDP-Out' -Direction Outbound -Protocol UDP -RemotePort '48621' -Action Allow -Profile Any | Out-Null
Write-Host "[ok] Port rules (TCP 48620, 48622-48624, 48630-48639 / UDP 48621)"

Enable-NetFirewallRule -Group '@FirewallAPI.dll,-32752'
Write-Host "[ok] Network Discovery enabled"

Write-Host ""
Write-Host "Done. Turbo Share is allowed through Windows Firewall."
