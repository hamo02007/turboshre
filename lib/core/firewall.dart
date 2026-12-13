import 'dart:convert';
import 'dart:io';

import 'constants.dart';

/// Windows Defender Firewall helper.
/// Checks whether Turbo Share's rules exist and can add them (UAC prompt).
class Firewall {
  static const rules = [
    'TurboShare-App-In',
    'TurboShare-App-Out',
    'TurboShare-TCP-In',
    'TurboShare-UDP-In',
    'TurboShare-UDP-Out',
  ];

  static bool get supported => Platform.isWindows;

  static Future<bool> _exists(String name) async {
    try {
      final r = await Process.run('netsh', ['advfirewall', 'firewall', 'show', 'rule', 'name=$name']);
      if (r.exitCode != 0) return false;
      // the TCP rule must include the new data ports
      if (name == 'TurboShare-TCP-In') return r.stdout.toString().contains('$kDataPort');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// true when the inbound rules exist (or not on Windows).
  static Future<bool> isAllowed() async {
    if (!supported) return true;
    return await _exists('TurboShare-TCP-In') && await _exists('TurboShare-UDP-In');
  }

  /// PowerShell script (same as TurboShare-Firewall.ps1).
  static String script(String exe) {
    final e = exe.replaceAll("'", "''");
    final ports = "'$kPort','$kDataPort','$kTlsPort','$kDataTlsPort','$kWebPort-${kWebPort + 9}'";
    return '''
\$ErrorActionPreference = 'SilentlyContinue'
\$exe = '$e'
foreach (\$n in @(${rules.map((r) => "'$r'").join(',')})) { Remove-NetFirewallRule -DisplayName \$n }
if (Test-Path \$exe) {
  New-NetFirewallRule -DisplayName 'TurboShare-App-In'  -Direction Inbound  -Program \$exe -Action Allow -Profile Any | Out-Null
  New-NetFirewallRule -DisplayName 'TurboShare-App-Out' -Direction Outbound -Program \$exe -Action Allow -Profile Any | Out-Null
}
New-NetFirewallRule -DisplayName 'TurboShare-TCP-In'  -Direction Inbound  -Protocol TCP -LocalPort $ports -Action Allow -Profile Any | Out-Null
New-NetFirewallRule -DisplayName 'TurboShare-UDP-In'  -Direction Inbound  -Protocol UDP -LocalPort '$kDiscoveryPort' -Action Allow -Profile Any | Out-Null
New-NetFirewallRule -DisplayName 'TurboShare-UDP-Out' -Direction Outbound -Protocol UDP -RemotePort '$kDiscoveryPort' -Action Allow -Profile Any | Out-Null
Enable-NetFirewallRule -Group '@FirewallAPI.dll,-32752'
''';
  }

  /// Shows a UAC prompt and adds the rules. Returns the new state.
  static Future<bool> allow() async {
    if (!supported) return true;
    final exe = Platform.resolvedExecutable;
    final ps1 = File('${Directory.systemTemp.path}\\turboshare_firewall.ps1');
    await ps1.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(script(exe))]);
    final p = ps1.path.replaceAll("'", "''");
    final cmd = "Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -WindowStyle Hidden "
        "-ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"$p\"'";
    try {
      await Process.run('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', cmd]);
    } catch (_) {}
    try {
      await ps1.delete();
    } catch (_) {}
    return isAllowed();
  }
}
