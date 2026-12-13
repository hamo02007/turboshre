import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'utils.dart';

/// Remembers half-received files (which chunks already arrived) on disk,
/// so a transfer can resume even after the app or the connection restarts.
class Partials {
  static String _file = '';
  static Map<String, Map<String, dynamic>> _m = {};
  static Timer? _t;

  static Future<void> load(String receiveDir) async {
    _file = joinPath(receiveDir, '.turboshare-partials.json');
    _m = {};
    try {
      final f = File(_file);
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        j.forEach((k, v) {
          if (v is Map) _m[k.toString()] = Map<String, dynamic>.from(v);
        });
      }
    } catch (_) {
      _m = {};
    }
  }

  static String key(String peerId, String name, int size) => '$peerId|$name|$size';

  /// Returns the part-file path, or null.
  static String? partPath(String key) {
    final e = _m[key];
    if (e == null) return null;
    return e['p']?.toString();
  }

  static List<int> chunks(String key) {
    final e = _m[key];
    if (e == null) return const [];
    final l = e['c'];
    if (l is! List) return const [];
    return l.whereType<num>().map((e) => e.toInt()).toList();
  }

  static void put(String key, String part, Set<int> chunks) {
    _m[key] = {'p': part, 'c': chunks.toList()};
    _schedule();
  }

  static void remove(String key) {
    if (_m.remove(key) != null) _schedule();
  }

  static void _schedule() {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 800), _save);
  }

  static Future<void> _save() async {
    if (_file.isEmpty) return;
    try {
      await File(_file).writeAsString(jsonEncode(_m), flush: true);
    } catch (_) {}
  }
}
