import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'constants.dart';
import 'models.dart';
import 'prefs.dart';
import 'utils.dart';

/// Zero-config discovery: receivers announce themselves every 1.5 s through
/// UDP broadcast (every subnet) + UDP multicast; senders listen and build
/// the radar list. Works on routers, hotspots and Wi-Fi Direct groups.
class Discovery {
  RawDatagramSocket? _ann;
  Timer? _annTimer;
  RawDatagramSocket? _lis;
  Timer? _pruneTimer;
  final Map<String, Peer> _peers = {};
  final StreamController<List<Peer>> _ctrl = StreamController<List<Peer>>.broadcast();

  Stream<List<Peer>> get stream => _ctrl.stream;
  List<Peer> get peers => _peers.values.toList();
  bool get announcing => _ann != null;

  Future<void> startAnnounce() async {
    if (_ann != null) return;
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      try {
        s.multicastHops = 4;
      } catch (_) {}
      _ann = s;
      await _announceOnce();
      _annTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _announceOnce());
    } catch (_) {
      stopAnnounce();
    }
  }

  Future<void> _announceOnce() async {
    final s = _ann;
    if (s == null) return;
    final msg = utf8.encode(jsonEncode({
      'm': kMagic,
      'id': Cfg.id,
      'n': Cfg.name,
      'p': kPort,
      'tp': kTlsPort,
      'os': Platform.operatingSystem,
    }));
    final targets = <String>{'255.255.255.255', kMulticastGroup};
    for (final ip in await localIPv4s()) {
      final p = ip.split('.');
      if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
    }
    for (final t in targets) {
      try {
        s.send(msg, InternetAddress(t), kDiscoveryPort);
      } catch (_) {}
    }
  }

  void stopAnnounce() {
    _annTimer?.cancel();
    _annTimer = null;
    _ann?.close();
    _ann = null;
  }

  Future<void> startListen() async {
    if (_lis != null) return;
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kDiscoveryPort, reuseAddress: true);
    s.broadcastEnabled = true;
    _lis = s;
    try {
      final group = InternetAddress(kMulticastGroup);
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      var joined = false;
      for (final i in ifs) {
        try {
          s.joinMulticast(group, i);
          joined = true;
        } catch (_) {}
      }
      if (!joined) s.joinMulticast(group);
    } catch (_) {}
    s.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      final d = s.receive();
      if (d != null) _onData(d);
    });
    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final now = DateTime.now();
      final before = _peers.length;
      _peers.removeWhere((k, p) => now.difference(p.seen).inSeconds > 7);
      if (_peers.length != before) _emit();
    });
  }

  void _onData(Datagram d) {
    try {
      final j = jsonDecode(utf8.decode(d.data));
      if (j is! Map || j['m'] != kMagic) return;
      final id = (j['id'] ?? '').toString();
      if (id.isEmpty || id == Cfg.id) return;
      final ip = d.address.address;
      final name = (j['n'] ?? 'جهاز').toString();
      final port = (j['p'] as num?)?.toInt() ?? kPort;
      final tp = (j['tp'] as num?)?.toInt() ?? kTlsPort;
      final os = (j['os'] ?? '').toString();
      final old = _peers[id];
      if (old != null) {
        final isNewIp = old.ips.add(ip);
        old.seen = DateTime.now();
        final changed = isNewIp || old.name != name;
        old.name = name;
        old.port = port;
        old.tlsPort = tp;
        if (changed) _emit();
        return;
      }
      _peers[id] = Peer(id: id, name: name, ips: {ip}, port: port, tlsPort: tp, os: os, seen: DateTime.now());
      _emit();
    } catch (_) {}
  }

  void _emit() {
    if (!_ctrl.isClosed) _ctrl.add(peers);
  }

  void stopListen() {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _lis?.close();
    _lis = null;
    _peers.clear();
    _emit();
  }
}
