import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/native.dart';
import '../core/transfer.dart';
import '../core/utils.dart';
import 'theme.dart';
import 'transfer_screen.dart';
import 'widgets.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  List<String> _ips = [];
  String? _err;
  bool _hotspotOn = false;
  bool _hotspotBusy = false;
  Map<String, dynamic>? _hs;
  String _bt = ''; // '' | on | off | <error>

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    final st = AppState.I;
    st.receiver.stop();
    st.receiver.onOffer = null;
    st.receiver.onTask = null;
    st.discovery.stopAnnounce();
    Native.stopBeacon();
    if (_hotspotOn) Native.stopHotspot();
    Native.setMulticast(false);
    super.dispose();
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _start() async {
    final st = AppState.I;
    st.receiver.onOffer = _onOffer;
    st.receiver.onTask = _onTask;
    st.receiver.resolveDir = () async {
      if (st.receiveDir.isEmpty) st.receiveDir = await resolveReceiveDir();
      return st.receiveDir;
    };
    await Native.requestPerms('nearby');
    await Native.setMulticast(true);
    try {
      await st.receiver.start();
    } catch (e) {
      if (mounted) {
        setState(() => _err = 'مش قادر أفتح منفذ الاستقبال ($kTransferPort). ممكن تكون في نسخة تانية من التطبيق شغالة.');
      }
    }
    try {
      await st.discovery.startAnnounce(id: st.id, name: st.deviceName);
    } catch (_) {}
    await _refreshIps();
    await _beacon();
  }

  Future<void> _refreshIps() async {
    final ips = await localIPv4s();
    if (mounted) setState(() => _ips = ips);
  }

  Future<void> _beacon() async {
    if (!Platform.isAndroid) return;
    final on = await Native.btEnabled();
    if (!on) {
      if (mounted) setState(() => _bt = 'off');
      return;
    }
    final hs = _hs;
    final payload = jsonEncode({
      'n': AppState.I.deviceName,
      'ips': _ips,
      'port': kTransferPort,
      'ssid': hs?['ssid'] ?? '',
      'pass': hs?['pass'] ?? '',
      'sec': hs?['sec'] ?? 1,
    });
    try {
      await Native.startBeacon(payload, AppState.I.deviceName);
      if (mounted) setState(() => _bt = 'on');
    } catch (e) {
      if (mounted) setState(() => _bt = e is PlatformException ? (e.message ?? 'خطأ في البلوتوث') : '$e');
    }
  }

  Future<void> _toggleHotspot(bool v) async {
    setState(() => _hotspotBusy = true);
    if (v) {
      try {
        final info = await Native.startHotspot();
        _hs = info;
        _hotspotOn = true;
        await Future.delayed(const Duration(milliseconds: 1500));
        await _refreshIps();
        await _beacon();
      } catch (e) {
        _snack(e is PlatformException ? (e.message ?? 'فشل تشغيل نقطة الاتصال') : '$e');
      }
    } else {
      await Native.stopHotspot();
      _hs = null;
      _hotspotOn = false;
      await Future.delayed(const Duration(milliseconds: 800));
      await _refreshIps();
      await _beacon();
    }
    if (mounted) setState(() => _hotspotBusy = false);
  }

  Future<bool> _onOffer(IncomingOffer o) async {
    if (AppState.I.autoAccept) return true;
    if (!mounted) return false;
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: K.card2,
        title: Text('${o.from} عايز يبعتلك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${o.files.length} ملف • ${fmtSize(o.total)}',
                style: const TextStyle(color: K.gold, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final f in o.files.take(4))
              Text('• ${baseName(f.name)}', maxLines: 1, overflow: TextOverflow.ellipsis),
            if (o.files.length > 4) Text('و ${o.files.length - 4} كمان…', style: const TextStyle(color: K.sub)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رفض')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('قبول')),
        ],
      ),
    );
    return r ?? false;
  }

  void _onTask(TransferTask t) {
    AppState.I.addTask(t);
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TransferScreen(task: t)));
  }

  String _wifiQr(String ssid, String pass, int sec) {
    String esc(String v) => v.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
    final t = pass.isEmpty ? 'nopass' : (sec == 3 ? 'SAE' : 'WPA');
    return 'WIFI:T:$t;S:${esc(ssid)};P:${esc(pass)};;';
  }

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    final hs = _hs;
    return Scaffold(
      appBar: AppBar(title: const Text('استقبال')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(
            child: Radar(size: 210, child: Icon(Icons.south_west_rounded, color: K.gold, size: 36)),
          ),
          const Center(
            child: Text('جاهز للاستقبال', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 4),
          Center(child: Text('ظاهر باسم: ${st.deviceName}', style: const TextStyle(color: K.sub))),
          if (_err != null) ...[
            const SizedBox(height: 14),
            Panel(border: const Color(0x55FF5E5B), child: Text(_err!, style: const TextStyle(color: K.danger))),
          ],
          const SectionTitle('الشبكة'),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('عنوان الجهاز ده:', style: TextStyle(color: K.sub, fontSize: 12)),
                const SizedBox(height: 8),
                if (_ips.isEmpty)
                  const Text('مش متوصل بأي شبكة — شغّل الواي فاي أو نقطة الاتصال', style: TextStyle(color: K.danger))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ip in _ips)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: K.goldSoft,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(ip,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(color: K.gold, fontWeight: FontWeight.w700)),
                        ),
                    ],
                  ),
                const SizedBox(height: 10),
                const Text(
                  'أي جهاز على نفس الواي فاي أو متوصل بنقطة الاتصال هيلاقيك تلقائي.',
                  style: TextStyle(color: K.sub, fontSize: 12, height: 1.5),
                ),
              ],
            ),
          ),
          if (Platform.isAndroid) ...[
            const SectionTitle('نقطة اتصال سريعة'),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.wifi_tethering, color: K.gold),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text('اعمل شبكة واي فاي من الموبايل ده — مش محتاج راوتر ولا إنترنت',
                            style: TextStyle(height: 1.5)),
                      ),
                      _hotspotBusy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                          : Switch(value: _hotspotOn, onChanged: _toggleHotspot),
                    ],
                  ),
                  if (hs != null) ...[
                    const SizedBox(height: 14),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                        child: QrImageView(
                          data: _wifiQr('${hs['ssid'] ?? ''}', '${hs['pass'] ?? ''}',
                              (hs['sec'] as num?)?.toInt() ?? 1),
                          size: 180,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _kv('اسم الشبكة', '${hs['ssid'] ?? ''}'),
                    _kv('الباسورد', '${hs['pass'] ?? ''}'),
                    const SizedBox(height: 6),
                    const Text(
                      'امسح الكود بكاميرا الموبايل التاني، أو اتصل بالشبكة دي من الكمبيوتر، وبعدين افتح "إرسال".',
                      style: TextStyle(color: K.sub, fontSize: 12, height: 1.5),
                    ),
                  ],
                ],
              ),
            ),
            const SectionTitle('البلوتوث'),
            Panel(
              child: Row(
                children: [
                  Icon(_bt == 'on' ? Icons.bluetooth_searching : Icons.bluetooth_disabled,
                      color: _bt == 'on' ? K.gold : K.sub),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _bt == 'on'
                          ? 'شغال: الموبايلات القريبة تقدر تلاقيك وتتصل بيك تلقائي'
                          : _bt == 'off'
                              ? 'البلوتوث مقفول'
                              : (_bt.isEmpty ? 'بيجهّز…' : _bt),
                      style: const TextStyle(height: 1.5),
                    ),
                  ),
                  if (_bt != 'on')
                    TextButton(
                      onPressed: () async {
                        await Native.enableBt();
                        await Future.delayed(const Duration(seconds: 2));
                        await _beacon();
                      },
                      child: const Text('تشغيل'),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('إعدادات'),
          ListenableBuilder(
            listenable: st,
            builder: (context, _) => Panel(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Expanded(child: Text('قبول تلقائي من غير ما يسألني')),
                  Switch(value: st.autoAccept, onChanged: st.setAutoAccept),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Hint('الملفات بتتحفظ في:\n${st.receiveDir}'),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Text('$k: ', style: const TextStyle(color: K.sub)),
            Expanded(
              child: SelectableText(v,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: K.gold, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}
