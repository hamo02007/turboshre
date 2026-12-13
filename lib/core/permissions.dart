import 'dart:io';

import 'native.dart';

/// Runtime permissions, adapted to the Android version (handled natively in
/// MainActivity.requestPerms):
///  - Android 13+ : NEARBY_WIFI_DEVICES + BLUETOOTH_* (no location needed),
///                  READ_MEDIA_*, POST_NOTIFICATIONS
///  - Android 12  : BLUETOOTH_* + location (for the hotspot)
///  - Android 8-11: location (hotspot + BLE scan) + storage
/// Special permissions open the system settings screen:
///  - MANAGE_EXTERNAL_STORAGE (browse every file)
///  - REQUEST_INSTALL_PACKAGES (install received APKs)
class PermissionService {
  static bool _startupDone = false;

  /// Basic permissions asked once when the app starts.
  static Future<void> requestStartup() async {
    if (!Platform.isAndroid || _startupDone) return;
    _startupDone = true;
    await Native.requestPerms('notify');
    await Native.requestPerms('nearby');
    await Native.requestPerms('media');
  }

  static Future<bool> nearby() => Native.requestPerms('nearby');
  static Future<bool> media() => Native.requestPerms('media');
  static Future<bool> notifications() => Native.requestPerms('notify');

  static Future<bool> hasNearby() => Native.hasPerms('nearby');
  static Future<bool> hasMedia() => Native.hasPerms('media');
  static Future<bool> hasNotifications() => Native.hasPerms('notify');

  static Future<bool> hasAllFiles() => Native.hasAllFiles();
  static Future<void> openAllFiles() => Native.openAllFilesSettings();

  static Future<bool> canInstall() => Native.canInstall();
  static Future<void> openInstall() => Native.openInstallSettings();

  static Future<bool> locationOn() => Native.locationOn();
  static Future<void> openLocation() => Native.openLocationSettings();
}
