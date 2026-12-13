import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/constants.dart';
import '../core/data_engine.dart';
import '../core/firewall.dart';
import '../core/permissions.dart';
import '../core/prefs.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'trusted_screen.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  bool _allFiles = true;
  bool _install = true;
  bool _notify = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (!Platform.isAndroid) return;
    final a = await PermissionService.hasAllFiles();
    final i = await PermissionService.canInstall();
    final n = await PermissionService.hasNotifications();
    if (mounted) {
      setState(() {
        _allFiles = a;
        _install = i;
        _notify = n;
      });
    }
  }

  Widget _switch(String title, String sub, bool v, ValueChanged<bool> on) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(sub, style: const TextStyle(color: K.sub, fontSize: 12, height: 1.4)),
                ],
              ),
            ),
            Switch(value: v, onChanged: on),
          ],
        ),
      );

  Widget _perm(String title, bool ok, VoidCallback fix) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          child: Row(
            children: [
              Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: ok ? K.ok : K.warn),
              const SizedBox(width: 12),
              Expanded(child: Text(title)),
              if (!ok) TextButton(onPressed: fix, child: const Text('السماح')),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: AppState.I,
        builder: (context, _) {
          final st = AppState.I;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const SectionTitle('الجهاز'),
                  Panel(
                    onTap: () async {
                      final v = await promptText(context, title: 'اسم الجهاز', initial: Cfg.name, maxLength: 30);
                      if (v != null && v.isNotEmpty) st.rename(v);
                    },
                    child: Row(
                      children: [
                        Avatar(name: Cfg.name, size: 44, palette: Cfg.avatar),
                        const SizedBox(width: 12),
                        Expanded(child: Text(Cfg.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                        const Icon(Icons.edit_outlined, color: K.sub, size: 18),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < K.avatars.length; i++)
                        GestureDetector(
                          onTap: () => st.setAvatar(i),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Cfg.avatar == i ? K.cyan : Colors.transparent, width: 2),
                            ),
                            child: Avatar(name: Cfg.name, size: 30, palette: i),
                          ),
                        ),
                    ],
                  ),
                  const SectionTitle('السرعة والنقل'),
                  Panel(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('عدد المسارات المتوازية: ${Cfg.streams}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          'كل مسار اتصال منفصل بيشتغل على نواة معالج لوحده (${DataEngine.I.workers} أنوية نقل). '
                          '4 مناسب لمعظم الأجهزة، جرّب 6-8 على واي فاي 5GHz/6GHz أو كابل.',
                          style: const TextStyle(color: K.sub, fontSize: 12, height: 1.5),
                        ),
                        Slider(
                          value: Cfg.streams.toDouble(),
                          min: 1,
                          max: 8,
                          divisions: 7,
                          label: '${Cfg.streams}',
                          onChanged: (v) => st.setStreams(v.round()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _switch('تشفير النقل (TLS)',
                      'بيحمي الملفات على الشبكات العامة. على الموبايلات القديمة ممكن يقلل السرعة شوية.', Cfg.encrypt, st.setEncrypt),
                  const SizedBox(height: 8),
                  _switch('التحقق من سلامة الملفات (SHA-256)',
                      'بيتأكد إن كل بايت وصل صح. بيشتغل بعد النقل علشان مايبطّأش السرعة.', Cfg.verify, st.setVerify),
                  const SectionTitle('الاستقبال'),
                  _switch('ظاهر دايمًا', 'الأجهزة التانية تلاقيك حتى لو شاشة "استقبال" مقفولة.', Cfg.alwaysVisible,
                      (v) => st.setAlwaysVisible(v)),
                  const SizedBox(height: 8),
                  Panel(
                    onTap: () async {
                      final p = await Navigator.of(context)
                          .push<String>(MaterialPageRoute(builder: (_) => const FolderPickScreen()));
                      if (p != null) await st.setReceiveDir(p);
                    },
                    child: Row(
                      children: [
                        const Icon(Icons.folder_special_rounded, color: K.cyan),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('مكان حفظ الملفات', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text(st.receiveDir,
                                  textDirection: TextDirection.ltr, style: const TextStyle(color: K.sub, fontSize: 12)),
                            ],
                          ),
                        ),
                        if (Cfg.customDir.isNotEmpty)
                          TextButton(onPressed: () => st.setReceiveDir(null), child: const Text('الافتراضي')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Panel(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TrustedScreen())),
                    child: Row(
                      children: [
                        const Icon(Icons.verified_user_outlined, color: K.cyan),
                        const SizedBox(width: 12),
                        Expanded(child: Text('الأجهزة الموثوقة (${Cfg.trusted.length})')),
                        const Icon(Icons.chevron_left_rounded, color: K.sub),
                      ],
                    ),
                  ),
                  if (Platform.isAndroid) ...[
                    const SectionTitle('الصلاحيات'),
                    _perm('الوصول لكل الملفات (PDF، Word، أي صيغة)', _allFiles, PermissionService.openAllFiles),
                    _perm('تثبيت التطبيقات المستلمة (APK)', _install, PermissionService.openInstall),
                    _perm('الإشعارات (متابعة النقل والشاشة مقفولة)', _notify, () async {
                      await PermissionService.notifications();
                      await _check();
                    }),
                  ],
                  if (Firewall.supported) ...[
                    const SectionTitle('الجدار الناري (Windows)'),
                    Panel(
                      child: Row(
                        children: [
                          Icon(st.firewallOk == true ? Icons.shield_rounded : Icons.shield_outlined,
                              color: st.firewallOk == true ? K.ok : K.warn),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(st.firewallOk == true
                                ? 'مسموح — الأجهزة التانية تقدر توصلك'
                                : 'مش مسموح (أو القواعد قديمة). اضغط "السماح" ووافق على رسالة ويندوز.'),
                          ),
                          FilledButton(
                            onPressed: () async {
                              final ok = await st.allowFirewall();
                              if (context.mounted) snack(context, ok ? 'تمام ✓' : 'ماتمش — شغّل TurboShare-Firewall.bat');
                            },
                            child: const Text('السماح'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SectionTitle('عن التطبيق'),
                  Hint('$kAppName v3 • منافذ: تحكم $kPort/$kTlsPort • بيانات $kDataPort/$kDataTlsPort • '
                      'بحث UDP $kDiscoveryPort • متصفح $kWebPort\nمعرّف الجهاز: ${Cfg.id}'),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
