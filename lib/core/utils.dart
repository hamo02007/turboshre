import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'native.dart';

final Random _rnd = Random.secure();

String randomHex(int bytes) {
  final sb = StringBuffer();
  for (var i = 0; i < bytes; i++) {
    sb.write(_rnd.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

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

String fmtSpeed(double bps) => '${fmtSize(bps < 0 ? 0 : bps)}/s';

String fmtDuration(Duration? d) {
  if (d == null) return '--';
  final s = d.inSeconds;
  if (s < 60) return '$s ث';
  final m = s ~/ 60;
  if (m < 60) return '$m د ${s % 60} ث';
  return '${m ~/ 60} س ${m % 60} د';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Milliseconds -> 3:07 or 1:02:03
String fmtMs(int ms) {
  if (ms <= 0) return '';
  final s = ms ~/ 1000;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  return h > 0 ? '$h:${_two(m)}:${_two(sec)}' : '$m:${_two(sec)}';
}

String fmtDate(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}/${_two(d.month)}/${_two(d.day)}  ${_two(d.hour)}:${_two(d.minute)}';
}

String baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).toList();
  return parts.isEmpty ? path : parts.last;
}

String parentName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).toList();
  return parts.length < 2 ? '' : parts[parts.length - 2];
}

String extOf(String name) {
  final b = baseName(name);
  final dot = b.lastIndexOf('.');
  return dot > 0 ? b.substring(dot + 1).toLowerCase() : '';
}

const Set<String> kImageExt = {
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'svg', 'tif', 'tiff', 'raw', 'dng', 'ico', 'avif', 'jfif'
};
const Set<String> kVideoExt = {
  'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp', 'm4v', 'ts', 'mpeg', 'mpg', 'vob', 'm2ts'
};
const Set<String> kAudioExt = {
  'mp3', 'wav', 'aac', 'm4a', 'flac', 'ogg', 'opus', 'wma', 'amr', 'mid', 'midi', 'aiff', 'alac'
};
const Set<String> kArchiveExt = {'zip', 'rar', '7z', 'tar', 'gz', 'xz', 'bz2', 'iso', 'tgz', 'zst'};
const Set<String> kDocExt = {
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf', 'odt', 'ods', 'odp', 'csv', 'md', 'epub', 'json', 'xml', 'html'
};
const Set<String> kAppExt = {'apk', 'apks', 'xapk', 'aab', 'exe', 'msi', 'msix', 'appx', 'deb', 'rpm', 'appimage'};

/// image | video | audio | doc | archive | app | other
String kindOf(String name) {
  final e = extOf(name);
  if (kImageExt.contains(e)) return 'image';
  if (kVideoExt.contains(e)) return 'video';
  if (kAudioExt.contains(e)) return 'audio';
  if (kDocExt.contains(e)) return 'doc';
  if (kArchiveExt.contains(e)) return 'archive';
  if (kAppExt.contains(e)) return 'app';
  return 'other';
}

String joinPath(String a, String b) {
  final sep = Platform.pathSeparator;
  if (a.isEmpty) return b;
  if (a.endsWith('/') || a.endsWith('\\')) return '$a$b';
  return '$a$sep$b';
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

String homeDir() {
  final h = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  return h ?? Directory.current.path;
}

/// Local IPv4 addresses. Wi-Fi Direct / hotspot interfaces first (fastest
/// direct links), mobile-data and virtual interfaces skipped.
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
          n.contains('vmware') ||
          n.contains('virtualbox') ||
          n.contains('vethernet') ||
          n.contains('tun')) {
        continue;
      }
      for (final a in i.addresses) {
        final ip = a.address;
        if (ip.startsWith('169.254.') || ip.startsWith('127.')) continue;
        final direct = n.startsWith('p2p') ||
            n.startsWith('ap') ||
            n.startsWith('swlan') ||
            n.contains('softap') ||
            ip.startsWith('192.168.49.') ||
            ip.startsWith('192.168.137.') ||
            ip.startsWith('192.168.43.');
        if (direct) {
          first.add(ip);
        } else {
          rest.add(ip);
        }
      }
    }
  } catch (_) {}
  first.sort((a, b) => (b.startsWith('192.168.49.') ? 1 : 0) - (a.startsWith('192.168.49.') ? 1 : 0));
  return [...first, ...rest];
}

String errMsg(Object e) {
  if (e is String) return e;
  if (e is TimeoutException) return 'انتهت المهلة';
  if (e is HandshakeException) return 'فشل التشفير بين الجهازين (اقفل "التشفير" من الإعدادات وجرب)';
  if (e is SocketException) return 'انقطع الاتصال بالجهاز التاني';
  if (e is FileSystemException) return 'مشكلة في قراءة/كتابة الملف: ${e.path ?? ''}';
  return e.toString();
}

/// Where received files are saved. Tries Downloads/TurboShare first.
Future<String> resolveReceiveDir([String? custom]) async {
  final sep = Platform.pathSeparator;
  final cands = <String>[];
  if (custom != null && custom.isNotEmpty) cands.add(custom);
  if (Platform.isAndroid) {
    final d = await Native.downloadsDir();
    if (d != null) cands.add('$d${sep}TurboShare');
    final e = await Native.appExternalDir();
    if (e != null) cands.add('$e${sep}Received');
  } else {
    cands.add('${homeDir()}${sep}Downloads${sep}TurboShare');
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

/// Opens a file with the system's default app (or installs an APK).
/// Returns null on success, or an Arabic error message.
Future<String?> openFileExternal(String path) async {
  if (!File(path).existsSync() && !Directory(path).existsSync()) return 'الملف مش موجود (ممكن اتمسح أو اتنقل)';
  try {
    if (Platform.isAndroid) {
      final r = await Native.openFile(path);
      if (r == 'ok') return null;
      if (r == 'need_install_permission') return 'اسمح لـ Turbo Share بتثبيت التطبيقات من الشاشة اللي اتفتحت وبعدين جرّب تاني';
      if (r == 'no_app') return 'مفيش تطبيق على الجهاز يفتح النوع ده من الملفات';
      return 'تعذّر فتح الملف';
    }
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [path]);
      return null;
    }
    if (Platform.isLinux) {
      await Process.start('xdg-open', [path]);
      return null;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [path]);
      return null;
    }
  } catch (e) {
    return errMsg(e);
  }
  return 'مش مدعوم';
}

/// Shows the file inside its folder (desktop only).
Future<void> revealInFolder(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', ['/select,$path']);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [File(path).parent.path]);
    } else if (Platform.isMacOS) {
      await Process.start('open', ['-R', path]);
    }
  } catch (_) {}
}
