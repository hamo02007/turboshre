import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'discovery.dart';
import 'models.dart';
import 'native.dart';
import 'transfer.dart';
import 'utils.dart';

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  final String id = List.generate(12, (_) => Random().nextInt(16).toRadixString(16)).join();
  String deviceName = 'جهازي';
  String receiveDir = '';
  bool autoAccept = false;

  final Map<String, ShareItem> selected = {};
  final List<TransferTask> history = [];
  final ReceiverServer receiver = ReceiverServer();
  final Discovery discovery = Discovery();

  Future<void> init() async {
    try {
      deviceName = Platform.isAndroid ? await Native.deviceName() : Platform.localHostname;
    } catch (_) {}
    try {
      receiveDir = await resolveReceiveDir();
    } catch (_) {}
  }

  void rename(String n) {
    final v = n.trim();
    if (v.isEmpty) return;
    deviceName = v;
    notifyListeners();
  }

  void setAutoAccept(bool v) {
    autoAccept = v;
    notifyListeners();
  }

  bool isSelected(String path) => selected.containsKey(path);

  int get selectedSize => selected.values.fold<int>(0, (a, b) => a + b.size);

  void toggle(ShareItem it) {
    if (selected.remove(it.path) == null) {
      selected[it.path] = it;
      if (it.isDir) _computeDir(it);
    }
    notifyListeners();
  }

  Future<void> _computeDir(ShareItem it) async {
    var total = 0;
    try {
      final stream = Directory(it.path).list(recursive: true, followLinks: false).handleError((_) {});
      await for (final e in stream) {
        if (e is File) {
          try {
            total += await e.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    it.size = total;
    notifyListeners();
  }

  void clearSelection() {
    selected.clear();
    notifyListeners();
  }

  void addTask(TransferTask t) {
    history.insert(0, t);
    notifyListeners();
  }
}
