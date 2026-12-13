import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/constants.dart';
import '../core/firewall.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/prefs.dart';
import '../core/utils.dart';
import 'theme.dart';
import 'widgets.dart';

/// Receiver mode: visible on the network + Bluetooth, QR with the connection
/// info, TURBO mode (Wi-Fi Direct 5 GHz) and a normal hotspot fallback.
class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  List<String> _ips = [];
  bool _turboBusy = false;
  bool _apBusy = false;
  String _bt = ''; // '' | on | off | <error>
  bool _fwBusy = false;
  Map<String, dynamic> _link = {};
  Timer? _linkTimer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _linkTimer?.cancel();
    Native.stopBeacon();
    AppState.I.leaveReceive();
    super.dispose();
  }

  Future<void> _start() async {
    await Native.requestPerms('nearby');
    await AppState.I.enterReceive();
    await _refreshIps();
    await _beacon();
    if (Platform.isAndroid) {
      _readLink();
      _linkTimer = Timer.periodic(const Duration(seconds: 5), (_) => _readLink());
    }
  }

  Future<void> _readLink() async {
    final l = await Native.linkInfo();
    if (mounted) setState(() => _link = l);
  }

  ConnectInfo _info() {
    final app = AppState.I;
    final t = app.turbo;
    final h = app.hotspot;
    final link = t != null ? 'p2p' : (h != null ? 'ap' : '');
    final src = t ?? h;
    return ConnectInfo(
      id: Cfg.id,
      name: Cfg.name,
      ips: _ips,
      port: kPort,
      tlsPort: kTlsPort,
      token: app.server.pairToken,
      ssid: (src?['ssid'] ?? '').toString(),
      pass: (src?['pass'] ?? '').toString(),
      sec: (h?['sec'] as num?)?.toInt() ?? 1,
      link: link,
      freq: (t?['freq'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> _refreshIps() async {
    final ips = await localIPv4s();
    final t = AppState.I.turbo;
    if (t != null && !ips.contains('192.168.49.1')) ips.insert(0, '192.168.49.1');
    if (mounted) setState(() => _ips = ips);
  }

  Future<void> _beacon() async {
    if (!Platform.isAndroid) return;
    final on = await Native.btEnabled();
    if (!on) {
      if (mounted) setState(() => _bt = 'off');
      return;
    }
    try {
      await Native.startBeacon(_info().encode(), Cfg.name);
      if (mounted) setState(() => _bt = 'on');
    } catch (e) {
      if (mounted) setState(() => _bt = e is PlatformException ? (e.message ?? 'خطأ في البلوتوث') : '$e');
    }
  }

  Future<bool> _preflight() async {
    if (!await Native.wifiOn()) {
      if (mounted) snack(context, 'شغّل الواي فاي الأول (مش لازم تتصل بأي شبكة)');
      return false;
    }
    final sdk = await Native.sdkInt();
    if (sdk < 33 && !await Native.locationOn()) {
      if (mounted) snack(context, 'شغّل الموقع (Location) — أندرويد 12 وأقدم محتاجه للاتصال المباشر');
      await Native.openLocationSettings();
      return false;
    }
    await Native.requestPerms('nearby');
    return true;
  }

  Future<void> _toggleTurbo(bool v) async {
    setState(() => _turboBusy = true);
    final app = AppState.I;
    try {
      if (v) {
        if (await _preflight()) {
          await app.startTurbo();
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        }
      } else {
        await app.stopTurbo();
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      await _refreshIps();
      await _beacon();
    } catch (e) {
      if (mounted) snack(context, e is PlatformException ? (e.message ?? 'فشل تشغيل وضع التيربو') : '$e');
    }
    if (mounted) setState(() => _turboBusy = false);
  }

  Future<void> _toggleAp(bool v) async {
    setState(() => _apBusy = true);
    final app = AppState.I;
    try {
      if (v) {
        if (await _preflight()) {
          await app.startHotspot();
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
      } else {
        await app.stopHotspot();
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
      await _refreshIps();
      await _beacon();
    } catch (e) {
      if (mounted) snack(context, e is PlatformException ? (e.message ?? 'فشل تشغيل نقطة الاتصال') : '$e');
    }
    if (mounted) setState(() => _apBusy = false);
  }

  String _wifiQr(String ssid, String pass, int sec) {
    String esc(String v) => v.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
    final t = pass.isEmpty ? 'nopass' : (sec == 3 ? 'SAE' : 'WPA');
    return 'WIFI:T:$t;S:${esc(ssid)};P:${esc(pass)};;';
  }

  Widget _qr(String data, double size) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: QrImageView(data: data, size: size, backgroundColor: Colors.white),
      );

  String _band(int f) => f >= 5900 ? '6 GHz' : (f >= 4900 ? '5 GHz' : (f > 0 ? '2.4 GHz' : ''));

  Widget _linkCard(Map<String, dynamic> net, String title, bool showWifiQr) {
    final ssid = '${net['ssid'] ?? ''}';
    final pass = '${net['pass'] ?? ''}';
    final band = _band((net['freq'] as num?)?.toInt() ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (band.isNotEmpty)
          Text('$title • $band', style: const TextStyle(color: K.cyan, fontWeight: FontWeight.w700)),
        _kv('اسم الشبكة', ssid),
        _kv('الباسورد', pass),
        if (showWifiQr) ...[
          const SizedBox(height: 10),
          Center(child: _qr(_wifiQr(ssid, pass, (net['sec'] as num?)?.toInt() ?? 1), 140)),
          const Hint('الكود ده للكاميرا العادية أو للآيفون: يتصل بالشبكة ويفتح "وضع المتصفح".', align: TextAlign.center),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    return Scaffold(
      appBar: AppBar(title: const Text('استقبال')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListenableBuilder(
            listenable: st,
            builder: (context, _) {
              final info = _info();
              final turbo = st.turbo;
              final ap = st.hotspot;
              final wifiBand = linkLabel(_link);
              final slowBand = ((_link['freq'] as num?)?.toInt() ?? 0) > 0 && ((_link['freq'] as num?)?.toInt() ?? 0) < 4900;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(child: Radar(size: 180, child: Avatar(name: Cfg.name, size: 58, palette: Cfg.avatar))),
                  const Center(
                    child: Text('جاهز للاستقبال', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 4),
                  Center(child: Text('ظاهر باسم: ${Cfg.name}', style: const TextStyle(color: K.sub))),
                  if (st.engineError != null) ...[
                    const SizedBox(height: 14),
                    Panel(
                      border: const Color(0x55EF4444),
                      child: Text(st.engineError!, style: const TextStyle(color: K.danger)),
                    ),
                  ],
                  if (Firewall.supported && st.firewallOk == false) ...[
                    const SizedBox(height: 14),
                    _firewallCard(),
                  ],
                  if (Platform.isAndroid) ...[
                    const SectionTitle('⚡ وضع التيربو — أقصى سرعة'),
                    Panel(
                      border: turbo != null ? K.cyan : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.bolt_rounded, color: K.cyan),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'اتصال مباشر بين الموبايلين (Wi-Fi Direct 5GHz) من غير راوتر — '
                                  'أسرع بكتير من الراوتر والهوت سبوت العادي.',
                                  style: TextStyle(height: 1.5),
                                ),
                              ),
                              _turboBusy
                                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                  : Switch(value: turbo != null, onChanged: _toggleTurbo),
                            ],
                          ),
                          if (turbo != null) _linkCard(turbo, 'تيربو', false),
                          if (turbo != null)
                            const Hint(
                              'على الموبايل التاني: "إرسال" ← "مسح QR" أو اختار الجهاز من البلوتوث — هيتصل لوحده. '
                              'الكمبيوتر يقدر يتصل بالشبكة دي من إعدادات الواي فاي.',
                            ),
                        ],
                      ),
                    ),
                    if (wifiBand.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Hint(
                        'الواي فاي الحالي: $wifiBand'
                        '${slowBand ? '\n⚠ إنت على 2.4GHz — السرعة محدودة. لأقصى سرعة: افصل الواي فاي من الراوتر (خليه شغال) وشغّل التيربو.' : ''}',
                      ),
                    ],
                  ],
                  const SectionTitle('امسح الكود من الجهاز التاني'),
                  Panel(
                    child: Column(
                      children: [
                        if (_ips.isEmpty && turbo == null)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('مش متوصل بأي شبكة — شغّل التيربو أو الواي فاي',
                                textAlign: TextAlign.center, style: TextStyle(color: K.danger)),
                          )
                        else
                          _qr(info.encode(), 200),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final ip in _ips)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(color: K.accentSoft, borderRadius: BorderRadius.circular(20)),
                                child: Text(ip,
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(color: K.cyan, fontWeight: FontWeight.w700)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            TextButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: info.encode()));
                                if (context.mounted) {
                                  snack(context, 'اتنسخ كود الاتصال — الصقه في "IP / كود" على الجهاز التاني');
                                }
                              },
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: const Text('نسخ كود الاتصال'),
                            ),
                            TextButton.icon(
                              onPressed: _refreshIps,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('تحديث'),
                            ),
                          ],
                        ),
                        const Hint(
                          'أي جهاز على نفس الواي فاي هيلاقيك تلقائي في الرادار. اللي يمسح الكود بيتقبل على طول.',
                          align: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  if (Platform.isAndroid) ...[
                    const SectionTitle('نقطة اتصال عادية (توافق مع أي جهاز)'),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.wifi_tethering_rounded, color: K.blue),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text('لو جهاز مش بيقبل التيربو (آيفون/لابتوب قديم)', style: TextStyle(height: 1.5)),
                              ),
                              _apBusy
                                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                  : Switch(value: ap != null, onChanged: _toggleAp),
                            ],
                          ),
                          if (ap != null) _linkCard(ap, 'نقطة اتصال', true),
                        ],
                      ),
                    ),
                    const SectionTitle('البلوتوث'),
                    Panel(
                      child: Row(
                        children: [
                          Icon(_bt == 'on' ? Icons.bluetooth_searching_rounded : Icons.bluetooth_disabled_rounded,
                              color: _bt == 'on' ? K.cyan : K.sub),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _bt == 'on'
                                  ? 'شغال: الموبايلات القريبة تلاقيك وتاخد بيانات الاتصال (والتيربو) تلقائي'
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
                                await Future<void>.delayed(const Duration(seconds: 2));
                                await _beacon();
                              },
                              child: const Text('تشغيل'),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SectionTitle('الأمان'),
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        const Expanded(child: Text('قبول أي جهاز تلقائي من غير ما يسألني')),
                        Switch(value: Cfg.autoAcceptAll, onChanged: st.setAutoAccept),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Hint('الملفات بتتحفظ في:\n${st.receiveDir}'),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _firewallCard() {
    return Panel(
      border: const Color(0x55F59E0B),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, color: K.warn),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('الجدار الناري في ويندوز ممكن يمنع الأجهزة التانية توصلك.', style: TextStyle(height: 1.5)),
          ),
          _fwBusy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : FilledButton(
                  onPressed: () async {
                    setState(() => _fwBusy = true);
                    final ok = await AppState.I.allowFirewall();
                    if (!mounted) return;
                    setState(() => _fwBusy = false);
                    snack(context, ok ? 'تمام — الجدار الناري سامح للتطبيق' : 'ماتمش — شغّل TurboShare-Firewall.bat');
                  },
                  child: const Text('السماح'),
                ),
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
                  textDirection: TextDirection.ltr, style: const TextStyle(color: K.cyan, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}
