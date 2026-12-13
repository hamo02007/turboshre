import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'transfer.dart';
import 'utils.dart';

/// Auto-discovery over UDP broadcast (works on Wi-Fi routers and hotspots).
/// Receivers announce themselves every 1.5s, senders listen.
class Discovery {
  RawDatagramSocket? _ann;
  Timer? _annTimer;
  RawDatagramSocket? _lis;
  Timer? _pruneTimer;
  final Map<String, Peer> _peers = {};
  final StreamController<List<Peer>> _ctrl = StreamController<List<Peer>>.broadcast();

  Stream<List<Peer>> get stream => _ctrl.stream;
  List<Peer> get peers => _peers.values.toList();

  Future<void> startAnnounce({required String id, required String name}) async {
    stopAnnounce();
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s.broadcastEnabled = true;
    _ann = s;
    Future<void> tick() async {
      final msg = utf8.encode(jsonEncode({
        'm': kMagic,
        'id': id,
        'n': name,
        'p': kTransferPort,
        'os': Platform.operatingSystem,
      }));
      final targets = <String>{'255.255.255.255'};
      for (final ip in await localIPv4s()) {
        final p = ip.split('.');
        if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
      }
      for (final t in targets) {
        try {
          _ann?.send(msg, InternetAddress(t), kDiscoveryPort);
        } catch (_) {}
      }
    }

    await tick();
    _annTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => tick());
  }

  void stopAnnounce() {
    _annTimer?.cancel();
    _annTimer = null;
    _ann?.close();
    _ann = null;
  }

  Future<void> startListen({required String selfId}) async {
    stopListen();
    final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kDiscoveryPort, reuseAddress: true);
    s.broadcastEnabled = true;
    _lis = s;
    s.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      final d = s.receive();
      if (d != null) _onData(d, selfId);
    });
    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final now = DateTime.now();
      final before = _peers.length;
      _peers.removeWhere((k, p) => now.difference(p.seen).inSeconds > 6);
      if (_peers.length != before) _emit();
    });
  }

  void _onData(Datagram d, String selfId) {
    try {
      final j = jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>;
      if (j['m'] != kMagic) return;
      final id = (j['id'] ?? '').toString();
      if (id.isEmpty || id == selfId) return;
      final ip = d.address.address;
      final name = (j['n'] ?? 'جهاز').toString();
      final port = (j['p'] as num?)?.toInt() ?? kTransferPort;
      final os = (j['os'] ?? '').toString();
      final old = _peers[id];
      if (old != null) {
        final isNewIp = old.ips.add(ip);
        old.seen = DateTime.now();
        final changed = isNewIp || old.name != name;
        old.name = name;
        old.port = port;
        if (changed) _emit();
        return;
      }
      _peers[id] = Peer(id: id, name: name, ips: {ip}, port: port, os: os, seen: DateTime.now());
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
