import 'dart:async';
import 'dart:io';

import 'native.dart';

String fmtSize(num bytes) {
  if (bytes < 1024) return '${bytes.toInt()} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double v = bytes / 1024;
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[i]}';
}

String fmtSpeed(double bps) => '${fmtSize(bps)}/ث';

String fmtDuration(Duration? d) {
  if (d == null) return '--';
  final s = d.inSeconds;
  if (s < 60) return '$s ث';
  final m = s ~/ 60;
  if (m < 60) return '$m د ${s % 60} ث';
  return '${m ~/ 60} س ${m % 60} د';
}

String baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).toList();
  return parts.isEmpty ? path : parts.last;
}

/// Cleans a relative path coming from the network (no "..", no illegal chars).
String safeRel(String rel) {
  final parts = rel
      .split(RegExp(r'[\\/]+'))
      .where((p) => p.isNotEmpty && p != '.' && p != '..')
      .map((p) => p.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_').trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'file';
  return parts.join(Platform.pathSeparator);
}

String safeName(String name) {
  final n = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
  return n.isEmpty ? 'file' : n;
}

/// Returns a path that does not exist yet: "name (1).ext", "name (2).ext" ...
String uniquePath(String path) {
  if (!File(path).existsSync() && !Directory(path).existsSync()) return path;
  final sep = Platform.pathSeparator;
  final idx = path.lastIndexOf(sep);
  final dir = idx >= 0 ? path.substring(0, idx) : '.';
  final name = idx >= 0 ? path.substring(idx + 1) : path;
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 1; i < 100000; i++) {
    final p = '$dir$sep$base ($i)$ext';
    if (!File(p).existsSync()) return p;
  }
  return '$dir$sep$base ${DateTime.now().millisecondsSinceEpoch}$ext';
}

/// Local IPv4 addresses, hotspot interfaces first, mobile-data interfaces skipped.
Future<List<String>> localIPv4s() async {
  final first = <String>[];
  final rest = <String>[];
  try {
    final ifs = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final i in ifs) {
      final n = i.name.toLowerCase();
      if (n.startsWith('rmnet') ||
          n.startsWith('ccmni') ||
          n.startsWith('dummy') ||
          n.startsWith('docker') ||
          n.startsWith('veth') ||
          n.startsWith('br-') ||
          n.contains('tun')) {
        continue;
      }
      for (final a in i.addresses) {
        final ip = a.address;
        if (ip.startsWith('169.254.') || ip.startsWith('127.')) continue;
        final hotspotLike = n.startsWith('ap') ||
            n.startsWith('swlan') ||
            n.contains('softap') ||
            ip.startsWith('192.168.137.') ||
            ip.startsWith('192.168.43.');
        if (hotspotLike) {
          first.add(ip);
        } else {
          rest.add(ip);
        }
      }
    }
  } catch (_) {}
  return [...first, ...rest];
}

String errMsg(Object e) {
  if (e is String) return e;
  if (e is TimeoutException) return 'انتهت المهلة';
  if (e is SocketException) return 'انقطع الاتصال بالجهاز التاني';
  if (e is FileSystemException) return 'مشكلة في قراءة/كتابة الملف: ${e.path ?? ''}';
  return e.toString();
}

/// Where received files are saved. Tries Downloads/TurboShare first.
Future<String> resolveReceiveDir() async {
  final sep = Platform.pathSeparator;
  final cands = <String>[];
  if (Platform.isAndroid) {
    final d = await Native.downloadsDir();
    if (d != null) cands.add('$d${sep}TurboShare');
    final e = await Native.appExternalDir();
    if (e != null) cands.add('$e${sep}Received');
  } else if (Platform.isWindows) {
    final h = Platform.environment['USERPROFILE'];
    if (h != null) cands.add('$h\\Downloads\\TurboShare');
  } else {
    final h = Platform.environment['HOME'];
    if (h != null) cands.add('$h/Downloads/TurboShare');
  }
  cands.add('${Directory.systemTemp.path}${sep}TurboShare');
  for (final c in cands) {
    try {
      await Directory(c).create(recursive: true);
      final t = File('$c$sep.ts_probe');
      await t.writeAsString('ok');
      await t.delete();
      return c;
    } catch (_) {}
  }
  return cands.last;
}
