import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Bridge to the Android native side (MainActivity.kt).
/// On Windows / Linux every call is a safe no-op.
class Native {
  static const MethodChannel _ch = MethodChannel('turbo_share/native');
  static const EventChannel _scan = EventChannel('turbo_share/ble_scan');

  static bool get isAndroid => Platform.isAndroid;

  static Future<T?> _call<T>(String method, [Map<String, dynamic>? args]) async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> requestPerms(String group) async {
    if (!isAndroid) return true;
    try {
      return (await _call<bool>('requestPermissions', {'group': group})) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasAllFiles() async {
    if (!isAndroid) return true;
    try {
      return (await _call<bool>('hasAllFiles')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAllFilesSettings() async {
    try {
      await _call('openAllFilesSettings');
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _maps(List<dynamic>? raw) =>
      (raw ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  static Future<List<Map<String, dynamic>>> queryMedia(String type) async {
    try {
      return _maps(await _call<List<dynamic>>('queryMedia', {'type': type}));
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> listApps() async {
    try {
      return _maps(await _call<List<dynamic>>('listApps'));
    } catch (_) {
      return [];
    }
  }

  static Future<Uint8List?> videoThumb(String path) async {
    try {
      return await _call<Uint8List>('videoThumb', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<String> deviceName() async {
    try {
      return (await _call<String>('deviceName')) ?? 'Android';
    } catch (_) {
      return 'Android';
    }
  }

  static Future<String?> downloadsDir() async {
    try {
      return await _call<String>('downloadsDir');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> externalRoot() async {
    try {
      return await _call<String>('externalRoot');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> appExternalDir() async {
    try {
      return await _call<String>('appExternalDir');
    } catch (_) {
      return null;
    }
  }

  static Future<void> scanFile(String path) async {
    try {
      await _call('scanFile', {'path': path});
    } catch (_) {}
  }

  static Future<void> setMulticast(bool on) async {
    try {
      await _call('multicast', {'on': on});
    } catch (_) {}
  }

  static Future<void> keepAwake(bool on) async {
    try {
      await _call('keepAwake', {'on': on});
    } catch (_) {}
  }

  /// Starts an Android Local-Only Hotspot. Returns {ssid, pass, sec}.
  /// Throws PlatformException with an Arabic message on failure.
  static Future<Map<String, dynamic>> startHotspot() async {
    final r = await _call<Map<dynamic, dynamic>>('startHotspot');
    return Map<String, dynamic>.from(r ?? const {});
  }

  static Future<void> stopHotspot() async {
    try {
      await _call('stopHotspot');
    } catch (_) {}
  }

  static Future<bool> btEnabled() async {
    try {
      return (await _call<bool>('btEnabled')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> enableBt() async {
    try {
      await _call('enableBt');
    } catch (_) {}
  }

  /// Receiver: advertise over BLE and serve [payload] (JSON) through GATT.
  static Future<void> startBeacon(String payload, String name) async {
    await _call('startBeacon', {'payload': payload, 'name': name});
  }

  static Future<void> stopBeacon() async {
    try {
      await _call('stopBeacon');
    } catch (_) {}
  }

  /// Sender: stream of nearby receivers found over BLE {id, name, rssi}.
  static Stream<Map<String, dynamic>> bleScan() =>
      _scan.receiveBroadcastStream().map((e) => Map<String, dynamic>.from(e as Map));

  /// Sender: connect over BLE and read the receiver's connection info (JSON).
  static Future<String> blePair(String id) async {
    final r = await _call<String>('blePair', {'id': id});
    if (r == null) throw 'تعذّر قراءة بيانات الاتصال';
    return r;
  }

  /// Sender: join the receiver's hotspot (Android 10+ shows a system prompt).
  static Future<bool> connectWifi(String ssid, String pass, int sec) async {
    return (await _call<bool>('connectWifi', {'ssid': ssid, 'pass': pass, 'sec': sec})) ?? false;
  }

  static Future<void> releaseWifi() async {
    try {
      await _call('releaseWifi');
    } catch (_) {}
  }
}
