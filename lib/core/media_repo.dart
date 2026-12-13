import 'dart:io';
import 'dart:isolate';

import 'models.dart';
import 'native.dart';
import 'utils.dart';

/// Loads photos / videos / audio / apps.
/// Android: MediaStore + PackageManager (native). Desktop: folder scan in an isolate.
class MediaRepo {
  static final Map<String, Future<List<MediaEntry>>> _cache = {};

  static Future<List<MediaEntry>> load(String type, {bool refresh = false}) {
    if (refresh) _cache.remove(type);
    return _cache.putIfAbsent(type, () => _load(type));
  }

  static Future<List<MediaEntry>> _load(String type) async {
    try {
      if (Platform.isAndroid) {
        if (type == 'apps') {
          final l = await Native.listApps();
          return l.map(MediaEntry.fromMap).toList();
        }
        final l = await Native.queryMedia(type);
        return l.map(MediaEntry.fromMap).toList();
      }
      final h = homeDir();
      final sep = Platform.pathSeparator;
      String d(String n) => '$h$sep$n';
      List<String> roots;
      Set<String> exts;
      var depth = 5;
      switch (type) {
        case 'image':
          roots = [d('Pictures'), d('Desktop'), d('Downloads'), d('Documents'), d('OneDrive${sep}Pictures')];
          exts = kImageExt;
          break;
        case 'video':
          roots = [d('Videos'), d('Desktop'), d('Downloads'), d('Documents')];
          exts = kVideoExt;
          break;
        case 'audio':
          roots = [d('Music'), d('Downloads'), d('Desktop'), d('Documents')];
          exts = kAudioExt;
          break;
        default:
          roots = [d('Downloads'), d('Desktop'), d('Documents')];
          exts = kAppExt;
          depth = 3;
      }
      final raw = await Isolate.run(() => scanFiles(roots, exts, depth, 6000));
      return raw.map(MediaEntry.fromMap).toList();
    } catch (_) {
      return [];
    }
  }
}

const Set<String> _skipDirs = {
  'appdata', 'node_modules', r'$recycle.bin', 'windows', 'program files', 'program files (x86)', '.git', '.cache', 'library'
};

/// Synchronous recursive scan (runs inside an isolate).
List<Map<String, Object>> scanFiles(List<String> roots, Set<String> exts, int maxDepth, int limit) {
  final out = <Map<String, Object>>[];
  final seen = <String>{};
  void walk(Directory dir, int depth) {
    if (out.length >= limit || depth > maxDepth) return;
    List<FileSystemEntity> list;
    try {
      list = dir.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in list) {
      if (out.length >= limit) return;
      final name = baseName(e.path);
      if (name.startsWith('.')) continue;
      if (e is Directory) {
        if (_skipDirs.contains(name.toLowerCase())) continue;
        walk(e, depth + 1);
      } else if (e is File) {
        if (!exts.contains(extOf(name))) continue;
        if (!seen.add(e.path)) continue;
        try {
          final st = e.statSync();
          out.add({
            'path': e.path,
            'name': name,
            'size': st.size,
            'date': st.modified.millisecondsSinceEpoch,
            'bucket': parentName(e.path),
          });
        } catch (_) {}
      }
    }
  }

  for (final r in roots) {
    final d = Directory(r);
    if (d.existsSync()) walk(d, 0);
  }
  return out;
}
