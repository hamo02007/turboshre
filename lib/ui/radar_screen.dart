import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/native.dart';
import 'qr_scan_screen.dart';
import 'theme.dart';
import 'transfer_room.dart';
import 'webshare_screen.dart';
import 'widgets.dart';

/// Sender mode: radar of nearby receivers (Wi-Fi / hotspot / Bluetooth),
/// QR scan, paste code, manual IP. Joins the receiver's TURBO link
/// (Wi-Fi Direct 5 GHz) automatically when it offers one.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key});
  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  List<Peer> _peers = [];
  final Map<String, BlePeer> _ble = {};
  StreamSubscription<List<Peer>>? _udpSub;
  StreamSubscription<Map<String, dynamic>>? _bleSub;
  bool _btOn = false;
  String? _bleErr;
  String? _busy;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _udpSub?.cancel();
    _bleSub?.cancel();
    AppState.I.discovery.stopListen();
    Native.setMulticast(false);
    super.dispose();
  }

  Future<void> _start() async {
    await Native.requestPerms('nearby');
    await Native.setMulticast(true);
    final d = AppState.I.discovery;
    _udpSub = d.stream.listen((p) {
      if (mounted) setState(() => _peers = p);
    });
    try {
      await d.startListen();
    } catch (e) {
      if (mounted) snack(context, 'مش قادر أبدأ البحث على الشبكة: $e');
    }
    if (Platform.isAndroid) await _startBle();
  }

  Future<void> _startBle() async {
    _btOn = await Native.btEnabled();
    if (!mounted) return;
    setState(() => _bleErr = null);
    if (!_btOn) return;
    await _bleSub?.cancel();
    _bleSub = Native.bleScan().listen((m) {
      final id = (m['id'] ?? '').toString();
      if (id.isEmpty) return;
      final name = (m['name'] ?? '').toString();
      final old = _ble[id];
      final p = BlePeer(id, name.isNotEmpty ? name : (old?.name ?? 'جهاز قريب'), (m['rssi'] as num?)?.toInt() ?? 0);
      if (mounted) setState(() => _ble[id] = p);
    }, onError: (Object e) {
      if (mounted) setState(() => _bleErr = e is PlatformException ? (e.message ?? 'خطأ في البلوتوث') : '$e');
    });
  }

  /// IPs that accept a TCP connection, in the given order.
  Future<List<String>> _reach(List<String> ips, int port, {int ms = 1500}) async {
    final ok = <String>{};
    await Future.wait(ips.map((ip) async {
      try {
        final s = await Socket.connect(ip, port, timeout: Duration(milliseconds: ms));
        s.destroy();
        ok.add(ip);
      } catch (_) {}
    }));
    return [for (final ip in ips) if (ok.contains(ip)) ip];
  }

  Future<List<String>> _waitReach(List<String> ips, int port, int seconds) async {
    final until = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(until)) {
      final r = await _reach(ips, port, ms: 1000);
      if (r.isNotEmpty) return r;
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    return const [];
  }

  void _go(ConnectInfo ci) {
    if (_leaving) return;
    _leaving = true;
    final s = AppState.I.connectTo(ci);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => TransferRoom(session: s)),
      (r) => r.isFirst,
    );
  }

  void _setBusy(String? v) {
    if (mounted) setState(() => _busy = v);
  }

  /// Connection info from QR / BLE / paste. Order of preference:
  ///  1) TURBO (Wi-Fi Direct, phone ↔ phone directly, 5 GHz)
  ///  2) same network (router)
  ///  3) the receiver's normal hotspot
  Future<void> _useInfo(ConnectInfo ci) async {
    final app = AppState.I;
    try {
      var ips = <String>[];
      final android = Platform.isAndroid;
      if (ci.link == 'p2p' && ci.ssid.isNotEmpty && android) {
        _setBusy('⚡ بيعمل اتصال تيربو مباشر (Wi-Fi Direct)…');
        final ok = await Native.p2pJoin(ci.ssid, ci.pass);
        if (ok) {
          app.joinedP2p = true;
          final p2pIps = ci.ips.where((ip) => ip.startsWith('192.168.49.')).toList();
          ips = await _waitReach(p2pIps.isEmpty ? ci.ips : p2pIps, ci.port, 15);
        }
      }
      if (ips.isEmpty) {
        _setBusy('بيدوّر على أسرع طريق للجهاز…');
        ips = await _reach(ci.ips, ci.port);
      }
      if (ips.isEmpty && ci.ssid.isNotEmpty) {
        if (!android) {
          throw 'من إعدادات الواي فاي في الكمبيوتر اتصل بالشبكة "${ci.ssid}" (الباسورد: ${ci.pass}) وبعدين جرّب تاني.';
        }
        _setBusy('بيتصل بالشبكة "${ci.ssid}"…\nوافق على رسالة النظام لو ظهرت.');
        final ok = await Native.connectWifi(ci.ssid, ci.pass, ci.sec);
        if (!ok) {
          throw 'افتح إعدادات الواي فاي واتصل بالشبكة "${ci.ssid}" بالباسورد "${ci.pass}" وبعدين ارجع.';
        }
        app.joinedAp = true;
        ips = await _waitReach(ci.ips, ci.port, 10);
      }
      if (ips.isEmpty) {
        throw 'مش قادر أوصل للجهاز. اتأكد إن "استقبال" مفتوح عنده وإنكم على نفس الشبكة.';
      }
      _setBusy(null);
      _go(ConnectInfo(
        id: ci.id,
        name: ci.name,
        ips: ips,
        port: ci.port,
        tlsPort: ci.tlsPort,
        token: ci.token,
      ));
    } catch (e) {
      _setBusy(null);
      if (mounted) snack(context, e is PlatformException ? (e.message ?? 'فشل') : e.toString());
    }
  }

  Future<void> _viaBle(BlePeer p) async {
    _setBusy('بيتصل بـ ${p.name} عن طريق البلوتوث…');
    try {
      final raw = await Native.blePair(p.id);
      final ci = ConnectInfo.parse(raw);
      if (ci == null) throw 'بيانات اتصال غير صالحة';
      await _useInfo(ci);
    } catch (e) {
      _setBusy(null);
      if (mounted) snack(context, e is PlatformException ? (e.message ?? 'فشل') : e.toString());
      if (Platform.isAndroid) _startBle();
    }
  }

  Future<void> _scanQr() async {
    final v = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const QrScanScreen()));
    if (v == null || !mounted) return;
    final ci = ConnectInfo.parse(v);
    if (ci == null) {
      snack(context, 'الكود ده مش كود Turbo Share');
      return;
    }
    await _useInfo(ci);
  }

  Future<void> _manual() async {
    final v = await promptText(
      context,
      title: 'إدخال IP أو كود الاتصال',
      hint: '192.168.1.5  أو  turboshare:{…}',
      ltr: true,
    );
    if (v == null || v.isEmpty || !mounted) return;
    final ci = ConnectInfo.parse(v);
    if (ci == null) {
      snack(context, 'العنوان مش صحيح');
      return;
    }
    await _useInfo(ci);
  }

  IconData _osIcon(String os) => (os == 'android' || os == 'ios') ? Icons.phone_android_rounded : Icons.computer_rounded;

  ConnectInfo _peerInfo(Peer p) =>
      ConnectInfo(id: p.id, name: p.name, ips: p.ips.toList(), port: p.port, tlsPort: p.tlsPort);

  @override
  Widget build(BuildContext context) {
    final radarPeers = <RadarPeer>[
      for (final p in _peers) RadarPeer(id: p.id, label: p.name, icon: _osIcon(p.os), onTap: () => _go(_peerInfo(p))),
      for (final b in _ble.values)
        RadarPeer(id: b.id, label: b.name, icon: Icons.bluetooth_rounded, onTap: () => _viaBle(b)),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('ابعت لمين؟'),
        actions: [
          if (Platform.isAndroid)
            IconButton(tooltip: 'تحديث البلوتوث', onPressed: _startBle, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(
                    child: Radar(
                      size: 290,
                      peers: radarPeers,
                      child: Avatar(name: AppState.I.deviceName, size: 54, palette: 0, icon: Icons.bolt_rounded),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Hint(
                    radarPeers.isEmpty
                        ? 'بيدوّر… خلي الجهاز التاني يفتح "استقبال". اضغط على أي جهاز يظهر في الرادار.'
                        : 'اضغط على الجهاز اللي عايز تبعتله',
                    align: TextAlign.center,
                  ),
                  if (Platform.isAndroid)
                    const Hint(
                      '⚡ لأقصى سرعة بين موبايلين: شغّل "وضع التيربو" عند المستقبل وامسح الكود أو اختاره بالبلوتوث.',
                      align: TextAlign.center,
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (Platform.isAndroid) ...[
                        Expanded(child: _Action(icon: Icons.qr_code_scanner_rounded, label: 'مسح QR', onTap: _scanQr)),
                        const SizedBox(width: 10),
                      ],
                      Expanded(child: _Action(icon: Icons.keyboard_rounded, label: 'IP / كود', onTap: _manual)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Action(
                          icon: Icons.language_rounded,
                          label: 'المتصفح',
                          onTap: () =>
                              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WebShareScreen())),
                        ),
                      ),
                    ],
                  ),
                  const SectionTitle('على نفس الشبكة / نقطة الاتصال'),
                  if (_peers.isEmpty)
                    const Hint('لسه مفيش. لازم الجهازين على نفس الواي فاي، أو واحد متوصل بنقطة اتصال التاني.'),
                  for (final p in _peers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PeerTile(
                        name: p.name,
                        icon: _osIcon(p.os),
                        subtitle: p.ips.join(' • '),
                        trusted: AppState.I.isTrusted(p.id),
                        onTap: () => _go(_peerInfo(p)),
                      ),
                    ),
                  if (Platform.isAndroid) ...[
                    const SectionTitle('قريب بالبلوتوث'),
                    if (!_btOn)
                      Panel(
                        child: Row(
                          children: [
                            const Icon(Icons.bluetooth_disabled_rounded, color: K.sub),
                            const SizedBox(width: 12),
                            const Expanded(child: Text('البلوتوث مقفول')),
                            TextButton(
                              onPressed: () async {
                                await Native.enableBt();
                                await Future<void>.delayed(const Duration(seconds: 2));
                                await _startBle();
                              },
                              child: const Text('تشغيل'),
                            ),
                          ],
                        ),
                      )
                    else if (_ble.isEmpty)
                      const Hint('مفيش أجهزة بلوتوث لسه — لازم الجهاز التاني فاتح "استقبال" والبلوتوث شغال عنده.'),
                    for (final b in _ble.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _PeerTile(
                          name: b.name,
                          icon: Icons.bluetooth_searching_rounded,
                          subtitle: 'قوة الإشارة ${b.rssi} dBm',
                          trusted: false,
                          onTap: () => _viaBle(b),
                        ),
                      ),
                    if (_bleErr != null) Hint(_bleErr!),
                  ],
                ],
              ),
            ),
          ),
          if (_busy != null)
            Positioned.fill(
              child: Container(
                color: K.veil,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(30),
                child: Panel(
                  color: K.card2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(_busy!, textAlign: TextAlign.center, style: const TextStyle(height: 1.6)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Action({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        children: [
          Icon(icon, color: K.cyan),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontSize: 12.5), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  final String name;
  final IconData icon;
  final String subtitle;
  final bool trusted;
  final VoidCallback onTap;
  const _PeerTile({
    required this.name,
    required this.icon,
    required this.subtitle,
    required this.trusted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Panel(
      onTap: onTap,
      child: Row(
        children: [
          Avatar(name: name, size: 44, icon: icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    if (trusted) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.verified_user_rounded, size: 16, color: K.ok),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(subtitle, textDirection: TextDirection.ltr, style: const TextStyle(color: K.sub, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.send_rounded, color: K.cyan, size: 20),
        ],
      ),
    );
  }
}
