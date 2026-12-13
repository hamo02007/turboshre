import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Bridge to the Android native side (MainActivity.kt / TransferService.kt).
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

  static Future<T?> _safe<T>(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _call<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>> _maps(List<dynamic>? raw) =>
      (raw ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  // ---------------------------------------------------------------- system
  static Future<int> sdkInt() async => (await _safe<int>('sdkInt')) ?? 0;

  /// group: media | nearby | notify
  static Future<bool> requestPerms(String group) async {
    if (!isAndroid) return true;
    return (await _safe<bool>('requestPermissions', {'group': group})) ?? false;
  }

  static Future<bool> hasPerms(String group) async {
    if (!isAndroid) return true;
    return (await _safe<bool>('hasPermissions', {'group': group})) ?? false;
  }

  static Future<bool> hasAllFiles() async {
    if (!isAndroid) return true;
    return (await _safe<bool>('hasAllFiles')) ?? false;
  }

  static Future<void> openAllFilesSettings() async => _safe('openAllFilesSettings');

  static Future<bool> canInstall() async {
    if (!isAndroid) return true;
    return (await _safe<bool>('canInstall')) ?? false;
  }

  static Future<void> openInstallSettings() async => _safe('openInstallSettings');

  static Future<bool> locationOn() async {
    if (!isAndroid) return true;
    return (await _safe<bool>('locationOn')) ?? true;
  }

  static Future<void> openLocationSettings() async => _safe('openLocationSettings');

  static Future<String> deviceName() async => (await _safe<String>('deviceName')) ?? 'Android';

  static Future<String?> downloadsDir() => _safe<String>('downloadsDir');
  static Future<String?> externalRoot() => _safe<String>('externalRoot');
  static Future<String?> appExternalDir() => _safe<String>('appExternalDir');

  static Future<void> scanFile(String path) async => _safe('scanFile', {'path': path});

  /// 'ok' | 'no_app' | 'need_install_permission' | 'error'
  static Future<String> openFile(String path) async =>
      (await _safe<String>('openFile', {'path': path})) ?? 'error';

  // ---------------------------------------------------------------- media
  static Future<List<Map<String, dynamic>>> queryMedia(String type) async =>
      _maps(await _safe<List<dynamic>>('queryMedia', {'type': type}));

  static Future<List<Map<String, dynamic>>> listApps() async => _maps(await _safe<List<dynamic>>('listApps'));

  static Future<Uint8List?> videoThumb(String path) => _safe<Uint8List>('videoThumb', {'path': path});

  // ---------------------------------------------------------------- background transfer
  static Future<void> fgStart(String title, String text) async =>
      _safe('fgStart', {'title': title, 'text': text});

  static Future<void> fgUpdate(String title, String text, int progress) async =>
      _safe('fgUpdate', {'title': title, 'text': text, 'progress': progress});

  static Future<void> fgStop() async => _safe('fgStop');

  // ---------------------------------------------------------------- wifi
  static Future<void> setMulticast(bool on) async => _safe('multicast', {'on': on});

  /// High-performance + low-latency Wi-Fi locks during transfers.
  static Future<void> keepAwake(bool on) async => _safe('keepAwake', {'on': on});

  static Future<bool> wifiOn() async => (await _safe<bool>('wifiOn')) ?? true;

  /// {freq (MHz), mbps, tx, rx, wifiOn, p2p}
  static Future<Map<String, dynamic>> linkInfo() async {
    final r = await _safe<Map<dynamic, dynamic>>('linkInfo');
    return Map<String, dynamic>.from(r ?? const {});
  }

  /// Android Local-Only Hotspot. Returns {ssid, pass, sec}. Throws PlatformException.
  static Future<Map<String, dynamic>> startHotspot() async {
    final r = await _call<Map<dynamic, dynamic>>('startHotspot');
    return Map<String, dynamic>.from(r ?? const {});
  }

  static Future<void> stopHotspot() async => _safe('stopHotspot');

  /// TURBO: Wi-Fi Direct group (5 GHz when possible). Returns {ssid, pass, freq}.
  static Future<Map<String, dynamic>> p2pCreate() async {
    final r = await _call<Map<dynamic, dynamic>>('p2pCreate');
    return Map<String, dynamic>.from(r ?? const {});
  }

  /// Join a Wi-Fi Direct group without any prompt (Android 10+).
  static Future<bool> p2pJoin(String ssid, String pass) async {
    try {
      return (await _call<bool>('p2pJoin', {'ssid': ssid, 'pass': pass})) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> p2pRemove() async => _safe('p2pRemove');

  /// Join a normal hotspot (Android 10+ shows a system prompt).
  static Future<bool> connectWifi(String ssid, String pass, int sec) async {
    return (await _call<bool>('connectWifi', {'ssid': ssid, 'pass': pass, 'sec': sec})) ?? false;
  }

  static Future<void> releaseWifi() async => _safe('releaseWifi');

  // ---------------------------------------------------------------- bluetooth
  static Future<bool> btEnabled() async => (await _safe<bool>('btEnabled')) ?? false;

  static Future<void> enableBt() async => _safe('enableBt');

  /// Receiver: advertise over BLE and serve [payload] (connection info) through GATT.
  static Future<void> startBeacon(String payload, String name) async {
    await _call('startBeacon', {'payload': payload, 'name': name});
  }

  static Future<void> stopBeacon() async => _safe('stopBeacon');

  /// Sender: stream of nearby receivers found over BLE {id, name, rssi}.
  static Stream<Map<String, dynamic>> bleScan() =>
      _scan.receiveBroadcastStream().map((e) => Map<String, dynamic>.from(e as Map));

  /// Sender: connect over BLE and read the receiver's connection info.
  static Future<String> blePair(String id) async {
    final r = await _call<String>('blePair', {'id': id});
    if (r == null) throw 'تعذّر قراءة بيانات الاتصال';
    return r;
  }
}
