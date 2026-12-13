import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'data_engine.dart';
import 'discovery.dart';
import 'firewall.dart';
import 'models.dart';
import 'native.dart';
import 'partials.dart';
import 'prefs.dart';
import 'server.dart';
import 'session.dart';
import 'utils.dart';
import 'webshare.dart';

/// Global app state: settings, selection, sessions, history, trusted devices,
/// and the direct links (Wi-Fi Direct turbo group / hotspot).
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

  final Map<String, ShareItem> selected = {};
  final List<Session> sessions = [];
  List<HistoryEntry> history = [];
  final ReceiverServer server = ReceiverServer();
  final Discovery discovery = Discovery();
  final WebShareServer web = WebShareServer();

  bool? firewallOk;
  int _receiveScreens = 0;
  Timer? _fgTimer;
  bool _fgOn = false;
  Timer? _histSave;

  // direct links
  Map<String, dynamic>? turbo; // hosted Wi-Fi Direct group {ssid, pass, freq}
  Map<String, dynamic>? hotspot; // hosted local-only hotspot {ssid, pass, sec}
  bool joinedP2p = false;
  bool joinedAp = false;

  void Function(Session s)? openRoom;
  Future<AskResult> Function(Map<String, dynamic> hello)? askConnection;
  void Function(String msg)? toast;

  String get deviceName => Cfg.name;
  String get receiveDir => Cfg.receiveDir;
  String? get engineError => DataEngine.I.error ?? server.error;

  Future<void> init() async {
    await Store.init();
    await Cfg.load();
    if (Cfg.name.isEmpty) {
      try {
        Cfg.name = Platform.isAndroid ? await Native.deviceName() : Platform.localHostname;
      } catch (_) {
        Cfg.name = 'جهازي';
      }
      if (Cfg.name.trim().isEmpty) Cfg.name = 'جهازي';
      Store.setStr('name', Cfg.name);
    }
    try {
      Cfg.receiveDir = await resolveReceiveDir(Cfg.customDir);
    } catch (_) {}
    await Partials.load(Cfg.receiveDir);
    history = Store.loadHistory();

    // high-speed transfer workers (one per CPU core)
    await DataEngine.I.start();

    server.findSession = (sid) {
      for (final s in sessions) {
        if (s.sid == sid) return s;
      }
      return null;
    };
    server.onAsk = (hello) async {
      final f = askConnection;
      if (f == null) return const AskResult(false, false);
      return f(hello);
    };
    server.onTrust = (id, name) => trust(id, name);
    server.onSession = (s) {
      _addSession(s);
      openRoom?.call(s);
    };
    await server.start();

    web.selection = () => selected.values.toList();
    web.onUploaded = (path) {
      _addHistory(HistoryEntry(
        id: 'web:${DateTime.now().microsecondsSinceEpoch}',
        name: baseName(path),
        path: path,
        size: _len(path),
        incoming: true,
        peer: 'المتصفح (WebShare)',
        time: DateTime.now().millisecondsSinceEpoch,
        status: 'ok',
      ));
    };

    await _updateVisibility();
    if (Firewall.supported) {
      Firewall.isAllowed().then((v) {
        firewallOk = v;
        notifyListeners();
      });
    }
  }

  int _len(String p) {
    try {
      return File(p).lengthSync();
    } catch (_) {
      return 0;
    }
  }

  // ---------------------------------------------------------------- visibility
  Future<void> enterReceive() async {
    _receiveScreens++;
    await _updateVisibility();
  }

  Future<void> leaveReceive() async {
    if (_receiveScreens > 0) _receiveScreens--;
    await _updateVisibility();
    _releaseLinksIfIdle();
  }

  Future<void> _updateVisibility() async {
    final visible = _receiveScreens > 0 || Cfg.alwaysVisible;
    if (visible) {
      if (!server.running) await server.start();
      await discovery.startAnnounce();
    } else {
      discovery.stopAnnounce();
    }
  }

  // ---------------------------------------------------------------- direct links
  Future<Map<String, dynamic>> startTurbo() async {
    if (hotspot != null) await stopHotspot();
    final r = await Native.p2pCreate();
    turbo = r;
    notifyListeners();
    return r;
  }

  Future<void> stopTurbo() async {
    turbo = null;
    await Native.p2pRemove();
    notifyListeners();
  }

  Future<Map<String, dynamic>> startHotspot() async {
    if (turbo != null) await stopTurbo();
    final r = await Native.startHotspot();
    hotspot = r;
    notifyListeners();
    return r;
  }

  Future<void> stopHotspot() async {
    hotspot = null;
    await Native.stopHotspot();
    notifyListeners();
  }

  void _releaseLinksIfIdle() {
    if (openSessions.isNotEmpty) return;
    if (_receiveScreens == 0) {
      if (turbo != null) stopTurbo();
      if (hotspot != null) stopHotspot();
    }
    if (joinedP2p) {
      joinedP2p = false;
      Native.p2pRemove();
    }
    if (joinedAp) {
      joinedAp = false;
      Native.releaseWifi();
    }
  }

  // ---------------------------------------------------------------- settings
  void rename(String n) {
    final v = n.trim();
    if (v.isEmpty) return;
    Cfg.name = v;
    Store.setStr('name', v);
    notifyListeners();
  }

  void setAvatar(int i) {
    Cfg.avatar = i;
    Store.setInt('avatar', i);
    notifyListeners();
  }

  void setAutoAccept(bool v) {
    Cfg.autoAcceptAll = v;
    Store.setBool('autoAcceptAll', v);
    notifyListeners();
  }

  void setEncrypt(bool v) {
    Cfg.encrypt = v;
    Store.setBool('encrypt', v);
    notifyListeners();
  }

  void setVerify(bool v) {
    Cfg.verify = v;
    Store.setBool('verify', v);
    notifyListeners();
  }

  void setStreams(int v) {
    Cfg.streams = v < 1 ? 1 : (v > 8 ? 8 : v);
    Store.setInt('streams', Cfg.streams);
    notifyListeners();
  }

  Future<void> setAlwaysVisible(bool v) async {
    Cfg.alwaysVisible = v;
    Store.setBool('alwaysVisible', v);
    await _updateVisibility();
    notifyListeners();
  }

  Future<void> setReceiveDir(String? custom) async {
    Cfg.customDir = custom ?? '';
    Store.setStr('customDir', Cfg.customDir);
    Cfg.receiveDir = await resolveReceiveDir(Cfg.customDir);
    await Partials.load(Cfg.receiveDir);
    notifyListeners();
  }

  Future<bool> allowFirewall() async {
    final v = await Firewall.allow();
    firewallOk = v;
    notifyListeners();
    return v;
  }

  // ---------------------------------------------------------------- trusted
  bool isTrusted(String id) => Cfg.trusted.containsKey(id);

  void trust(String id, String name) {
    if (id.isEmpty) return;
    Cfg.trusted[id] = name;
    Store.saveTrusted(Cfg.trusted);
    notifyListeners();
  }

  void untrust(String id) {
    Cfg.trusted.remove(id);
    Store.saveTrusted(Cfg.trusted);
    notifyListeners();
  }

  // ---------------------------------------------------------------- selection
  bool isSelected(String path) => selected.containsKey(path);

  int get selectedSize => selected.values.fold<int>(0, (a, b) => a + b.size);

  void toggle(ShareItem it) {
    if (selected.remove(it.path) == null) {
      selected[it.path] = it;
      if (it.isDir) _computeDir(it);
    }
    notifyListeners();
  }

  void selectMany(List<ShareItem> items, bool select) {
    for (final it in items) {
      if (select) {
        selected[it.path] = it;
      } else {
        selected.remove(it.path);
      }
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

  // ---------------------------------------------------------------- sessions
  List<Session> get openSessions => sessions.where((s) => s.isOpen).toList();

  void _addSession(Session s) {
    s.onItemUpdate = _onItemUpdate;
    s.onClip = (ss, text) => toast?.call('📋 وصل نص من ${ss.peerName} واتنسخ للحافظة');
    s.addListener(_onSessionChange);
    sessions.insert(0, s);
    _fgTimer ??= Timer.periodic(const Duration(seconds: 1), (_) => _fgTick());
    notifyListeners();
  }

  int _openCount = -1;
  void _onSessionChange() {
    final n = openSessions.length;
    if (n != _openCount) {
      _openCount = n;
      if (n == 0) _releaseLinksIfIdle();
      notifyListeners();
    }
  }

  Session connectTo(ConnectInfo ci, {bool sendSelection = true}) {
    final s = Session.connect(
      name: ci.name,
      ips: ci.ips,
      port: ci.port,
      tlsPort: ci.tlsPort,
      peerId: ci.id,
      token: ci.token,
    );
    _addSession(s);
    if (sendSelection && selected.isNotEmpty) {
      final items = selected.values.toList();
      selected.clear();
      s.offer(items);
    }
    notifyListeners();
    return s;
  }

  Future<void> _fgTick() async {
    var busy = false;
    var done = 0;
    var total = 0;
    var speed = 0.0;
    for (final s in sessions) {
      if (s.busy && s.isOpen) {
        busy = true;
        done += s.doneBytes;
        total += s.totalBytes;
        speed += s.speed;
      }
    }
    if (!Platform.isAndroid) return;
    if (busy) {
      final pct = total > 0 ? (done * 100 ~/ total) : 0;
      final text = '$pct% • ${fmtSpeed(speed)}';
      if (!_fgOn) {
        _fgOn = true;
        await Native.fgStart('Turbo Share — جاري النقل', text);
        await Native.keepAwake(true);
      } else {
        await Native.fgUpdate('Turbo Share — جاري النقل', text, pct);
      }
    } else if (_fgOn) {
      _fgOn = false;
      await Native.fgStop();
      await Native.keepAwake(false);
    }
  }

  // ---------------------------------------------------------------- history
  void _onItemUpdate(Session s, TItem it) {
    String status;
    switch (it.state) {
      case FState.done:
        status = it.verify == VState.mismatch ? 'mismatch' : 'ok';
        break;
      case FState.failed:
        status = 'failed';
        break;
      case FState.cancelled:
        status = 'cancelled';
        break;
      default:
        return;
    }
    final id = '${s.sid}:${it.id}';
    for (final h in history) {
      if (h.id == id) {
        h.status = status;
        if (it.path != null) h.path = it.path!;
        _saveHistorySoon();
        notifyListeners();
        return;
      }
    }
    _addHistory(HistoryEntry(
      id: id,
      name: it.displayName,
      path: it.path ?? '',
      size: it.size,
      incoming: it.incoming,
      peer: s.peerName,
      time: DateTime.now().millisecondsSinceEpoch,
      status: status,
    ));
  }

  void _addHistory(HistoryEntry e) {
    history.insert(0, e);
    _saveHistorySoon();
    notifyListeners();
  }

  void _saveHistorySoon() {
    _histSave?.cancel();
    _histSave = Timer(const Duration(seconds: 1), () => Store.saveHistory(history));
  }

  void removeHistory(HistoryEntry e, {bool deleteFile = false}) {
    history.remove(e);
    if (deleteFile && e.path.isNotEmpty) {
      try {
        File(e.path).deleteSync();
      } catch (_) {}
    }
    _saveHistorySoon();
    notifyListeners();
  }

  void clearHistory(bool incoming) {
    history.removeWhere((e) => e.incoming == incoming);
    _saveHistorySoon();
    notifyListeners();
  }
}
