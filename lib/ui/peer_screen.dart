import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/transfer.dart';
import 'theme.dart';
import 'transfer_screen.dart';
import 'widgets.dart';

/// Pick who to send to: Wi-Fi/hotspot peers (auto) or Bluetooth peers.
class PeerScreen extends StatefulWidget {
  const PeerScreen({super.key});
  @override
  State<PeerScreen> createState() => _PeerScreenState();
}

class _PeerScreenState extends State<PeerScreen> {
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

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _start() async {
    await Native.requestPerms('nearby');
    await Native.setMulticast(true);
    final d = AppState.I.discovery;
    _udpSub = d.stream.listen((p) {
      if (mounted) setState(() => _peers = p);
    });
    try {
      await d.startListen(selfId: AppState.I.id);
    } catch (e) {
      _snack('مش قادر أبدأ البحث على الشبكة: $e');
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

  /// Returns the first IP that accepts a TCP connection.
  Future<String?> _reach(List<String> ips, int port) async {
    for (final ip in ips) {
      try {
        final s = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 1500));
        s.destroy();
        return ip;
      } catch (_) {}
    }
    return null;
  }

  Future<void> _viaBle(BlePeer p) async {
    setState(() => _busy = 'بيتصل بـ ${p.name} عن طريق البلوتوث…');
    try {
      final js = jsonDecode(await Native.blePair(p.id)) as Map<String, dynamic>;
      final ips = ((js['ips'] as List?) ?? const []).map((e) => e.toString()).toList();
      final port = (js['port'] as num?)?.toInt() ?? kTransferPort;
      final ssid = (js['ssid'] ?? '').toString();
      final pass = (js['pass'] ?? '').toString();
      final sec = (js['sec'] as num?)?.toInt() ?? 1;
      final name = (js['n'] ?? p.name).toString();

      if (mounted) setState(() => _busy = 'بيدوّر على أسرع طريق…');
      var ip = await _reach(ips, port);
      var joined = false;
      if (ip == null && ssid.isNotEmpty) {
        if (mounted) setState(() => _busy = 'بيتصل بنقطة الاتصال "$ssid"…\nوافق على رسالة النظام لو ظهرت.');
        final ok = await Native.connectWifi(ssid, pass, sec);
        if (!ok) {
          throw 'افتح إعدادات الواي فاي واتصل بالشبكة "$ssid" بالباسورد "$pass" وبعدين ارجع.';
        }
        joined = true;
        for (var i = 0; i < 6 && ip == null; i++) {
          await Future.delayed(const Duration(milliseconds: 700));
          ip = await _reach(ips, port);
        }
      }
      if (ip == null) {
        if (joined) await Native.releaseWifi();
        throw 'وصلنا للجهاز بالبلوتوث بس مش قادرين نفتح اتصال الواي فاي. خلي الجهاز التاني يشغّل "نقطة اتصال سريعة".';
      }
      await _go(name, [ip], port, releaseWifiAfter: joined);
    } catch (e) {
      if (mounted) setState(() => _busy = null);
      _snack(e is PlatformException ? (e.message ?? 'فشل') : e.toString());
      if (mounted && Platform.isAndroid) _startBle();
    }
  }

  Future<void> _go(String name, List<String> ips, int port, {bool releaseWifiAfter = false}) async {
    if (_leaving) return;
    final st = AppState.I;
    if (st.selected.isEmpty) {
      _snack('اختار ملفات الأول');
      return;
    }
    setState(() => _busy = 'بيجهّز الملفات…');
    final files = await expandItems(st.selected.values.toList());
    if (!mounted) return;
    if (files.isEmpty) {
      setState(() => _busy = null);
      _snack('مفيش ملفات تتبعت');
      return;
    }
    _leaving = true;
    final task = TransferTask(
      incoming: false,
      peer: name,
      files: [for (final f in files) TFile(f.rel, f.size)],
    );
    st.addTask(task);
    st.clearSelection();
    Sender.send(task: task, ips: ips, port: port, files: files, myName: st.deviceName).whenComplete(() {
      if (releaseWifiAfter) Native.releaseWifi();
    });
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => TransferScreen(task: task)),
      (r) => r.isFirst,
    );
  }

  Future<void> _manual() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: K.card2,
        title: const Text('إدخال عنوان الجهاز'),
        content: TextField(
          controller: c,
          autofocus: true,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: '192.168.1.5'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('اتصال')),
        ],
      ),
    );
    if (v == null || v.isEmpty) return;
    final parts = v.split(':');
    final port = parts.length > 1 ? int.tryParse(parts[1]) ?? kTransferPort : kTransferPort;
    await _go(parts[0], [parts[0]], port);
  }

  IconData _osIcon(String os) {
    if (os == 'android' || os == 'ios') return Icons.phone_android;
    return Icons.computer;
  }

  @override
  Widget build(BuildContext context) {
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
          ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Center(
                child: Radar(size: 190, child: Icon(Icons.wifi_tethering, color: K.gold, size: 34)),
              ),
              const Center(child: Hint('بيدوّر على الأجهزة اللي فاتحة "استقبال"…')),
              const SectionTitle('على نفس الشبكة / نقطة الاتصال'),
              if (_peers.isEmpty)
                const Hint('مفيش أجهزة لسه. خلي الجهاز التاني يفتح "استقبال"، ويكونوا على نفس الواي فاي أو واحد متوصل بنقطة اتصال التاني.'),
              for (final p in _peers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PeerTile(
                    icon: _osIcon(p.os),
                    title: p.name,
                    subtitle: p.ips.join(' • '),
                    onTap: () => _go(p.name, p.ips.toList(), p.port),
                  ),
                ),
              if (Platform.isAndroid) ...[
                const SectionTitle('قريب بالبلوتوث'),
                if (!_btOn)
                  Panel(
                    child: Row(
                      children: [
                        const Icon(Icons.bluetooth_disabled, color: K.sub),
                        const SizedBox(width: 12),
                        const Expanded(child: Text('البلوتوث مقفول')),
                        TextButton(
                          onPressed: () async {
                            await Native.enableBt();
                            await Future.delayed(const Duration(seconds: 2));
                            await _startBle();
                          },
                          child: const Text('تشغيل'),
                        ),
                      ],
                    ),
                  )
                else if (_ble.isEmpty)
                  const Hint('مفيش أجهزة بلوتوث لسه — لازم الجهاز التاني يكون فاتح "استقبال" والبلوتوث شغال عنده.'),
                for (final b in _ble.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _PeerTile(
                      icon: Icons.bluetooth_searching,
                      title: b.name,
                      subtitle: 'قوة الإشارة ${b.rssi}',
                      onTap: () => _viaBle(b),
                    ),
                  ),
                if (_bleErr != null) Hint(_bleErr!),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _manual,
                icon: const Icon(Icons.keyboard_outlined),
                label: const Text('إدخال IP يدوي'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ],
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

class _PeerTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _PeerTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Panel(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: K.goldSoft),
            child: Icon(icon, color: K.gold),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(subtitle,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: K.sub, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.send_rounded, color: K.gold, size: 20),
        ],
      ),
    );
  }
}
