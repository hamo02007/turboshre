import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'utils.dart';

/// Persistent storage (SharedPreferences) with an in-memory fallback
/// so the app never crashes if the plugin is unavailable.
class Store {
  static SharedPreferences? _p;
  static final Map<String, Object> _mem = {};

  static Future<void> init() async {
    try {
      _p = await SharedPreferences.getInstance();
    } catch (_) {
      _p = null;
    }
  }

  static String? getStr(String k) {
    final p = _p;
    if (p != null) return p.getString(k);
    final v = _mem[k];
    return v is String ? v : null;
  }

  static void setStr(String k, String v) {
    final p = _p;
    if (p != null) {
      p.setString(k, v);
    } else {
      _mem[k] = v;
    }
  }

  static bool getBool(String k, bool def) {
    final p = _p;
    if (p != null) return p.getBool(k) ?? def;
    final v = _mem[k];
    return v is bool ? v : def;
  }

  static void setBool(String k, bool v) {
    final p = _p;
    if (p != null) {
      p.setBool(k, v);
    } else {
      _mem[k] = v;
    }
  }

  static int getInt(String k, int def) {
    final p = _p;
    if (p != null) return p.getInt(k) ?? def;
    final v = _mem[k];
    return v is int ? v : def;
  }

  static void setInt(String k, int v) {
    final p = _p;
    if (p != null) {
      p.setInt(k, v);
    } else {
      _mem[k] = v;
    }
  }

  static void remove(String k) {
    final p = _p;
    if (p != null) {
      p.remove(k);
    } else {
      _mem.remove(k);
    }
  }

  static Map<String, String> loadTrusted() {
    try {
      final s = getStr('trusted');
      if (s == null) return {};
      final m = jsonDecode(s) as Map;
      return m.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  static void saveTrusted(Map<String, String> m) => setStr('trusted', jsonEncode(m));

  static List<HistoryEntry> loadHistory() {
    try {
      final s = getStr('history');
      if (s == null) return [];
      final l = jsonDecode(s) as List;
      return l.map((e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  static void saveHistory(List<HistoryEntry> h) {
    final list = h.length > 600 ? h.sublist(0, 600) : h;
    setStr('history', jsonEncode(list.map((e) => e.toJson()).toList()));
  }
}

/// Live settings snapshot used by the core (network) layer.
class Cfg {
  static String id = '';
  static String name = '';
  static int avatar = 0;
  static bool autoAcceptAll = false;
  static bool encrypt = false;
  static bool verify = true;
  static int streams = 4;
  static bool alwaysVisible = false;
  static String customDir = '';
  static String receiveDir = '';
  static Map<String, String> trusted = {};

  static Future<void> load() async {
    var i = Store.getStr('id');
    if (i == null || i.isEmpty) {
      i = randomHex(8);
      Store.setStr('id', i);
    }
    id = i;
    name = Store.getStr('name') ?? '';
    avatar = Store.getInt('avatar', 0);
    autoAcceptAll = Store.getBool('autoAcceptAll', false);
    encrypt = Store.getBool('encrypt', false);
    verify = Store.getBool('verify', true);
    streams = Store.getInt('streams', 4).clamp(1, 8).toInt();
    alwaysVisible = Store.getBool('alwaysVisible', !Platform.isAndroid);
    customDir = Store.getStr('customDir') ?? '';
    trusted = Store.loadTrusted();
  }
}
