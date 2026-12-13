import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/firewall.dart';
import '../core/prefs.dart';
import '../core/session.dart';
import 'history_screen.dart';
import 'picker_screen.dart';
import 'receive_screen.dart';
import 'settings_screen.dart';
import 'sync_screen.dart';
import 'theme.dart';
import 'transfer_room.dart';
import 'trusted_screen.dart';
import 'webshare_screen.dart';
import 'widgets.dart';

/// Adaptive shell: bottom navigation on phones, side rail on wide screens.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [const HomePage(), const HistoryScreen()];
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 840;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  backgroundColor: K.card,
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  indicatorColor: K.accentSoft,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset('assets/logo.png', width: 44, height: 44),
                    ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded, color: K.cyan),
                      label: Text('الرئيسية'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.history_rounded),
                      selectedIcon: Icon(Icons.history_rounded, color: K.cyan),
                      label: Text('السجل'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, color: K.line),
                Expanded(child: IndexedStack(index: _index, children: pages)),
              ],
            ),
          );
        }
        return Scaffold(
          body: IndexedStack(index: _index, children: pages),
          bottomNavigationBar: NavigationBar(
            backgroundColor: K.card,
            indicatorColor: K.accentSoft,
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded, color: K.cyan),
                label: 'الرئيسية',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                selectedIcon: Icon(Icons.history_rounded, color: K.cyan),
                label: 'السجل',
              ),
            ],
          ),
        );
      },
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  void _push(BuildContext context, Widget w) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  Future<void> _rename(BuildContext context) async {
    final v = await promptText(context, title: 'اسم الجهاز', initial: Cfg.name, maxLength: 30);
    if (v != null && v.isNotEmpty) AppState.I.rename(v);
  }

  Future<void> _clipboard(BuildContext context) async {
    final open = AppState.I.openSessions.where((s) => s.state == SState.active).toList();
    if (open.isEmpty) {
      snack(context, 'اتصل بجهاز الأول (إرسال أو استقبال) وبعدين ابعت الحافظة');
      return;
    }
    Session target = open.first;
    if (open.length > 1) {
      final pick = await showModalBottomSheet<Session>(
        context: context,
        backgroundColor: K.card2,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(padding: EdgeInsets.all(16), child: Text('ابعت الحافظة لمين؟')),
              for (final s in open)
                ListTile(
                  leading: Avatar(name: s.peerName, size: 36),
                  title: Text(s.peerName),
                  onTap: () => Navigator.pop(ctx, s),
                ),
            ],
          ),
        ),
      );
      if (pick == null) return;
      target = pick;
    }
    final ok = await target.sendClipboard();
    if (context.mounted) snack(context, ok ? 'اتبعت النص المنسوخ لـ ${target.peerName}' : 'الحافظة فاضية');
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: AppState.I,
        builder: (context, _) {
          final st = AppState.I;
          final open = st.openSessions;
          return LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 700;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                    children: [
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset('assets/logo.png', width: 34, height: 34),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text('Turbo Share', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                          ),
                          IconButton(
                            tooltip: 'الإعدادات',
                            onPressed: () => _push(context, const SettingsScreen()),
                            icon: const Icon(Icons.tune_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Panel(
                        onTap: () => _rename(context),
                        child: Row(
                          children: [
                            Avatar(name: Cfg.name, size: 48, palette: Cfg.avatar),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(Cfg.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 2),
                                  const Text('اسمك اللي بيظهر للأجهزة التانية — اضغط للتعديل',
                                      style: TextStyle(color: K.sub, fontSize: 12)),
                                ],
                              ),
                            ),
                            const Icon(Icons.edit_outlined, color: K.sub, size: 18),
                          ],
                        ),
                      ),
                      if (Firewall.supported && st.firewallOk == false) ...[
                        const SizedBox(height: 12),
                        Panel(
                          border: const Color(0x55F59E0B),
                          child: Row(
                            children: [
                              const Icon(Icons.shield_outlined, color: K.warn),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text('الجدار الناري في ويندوز ممكن يمنع الاستقبال. اسمح للتطبيق مرة واحدة.',
                                    style: TextStyle(height: 1.5)),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  final ok = await st.allowFirewall();
                                  if (context.mounted) {
                                    snack(context, ok ? 'تمام ✓' : 'ماتمش — شغّل TurboShare-Firewall.bat كمسؤول');
                                  }
                                },
                                child: const Text('السماح'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (st.server.error != null) ...[
                        const SizedBox(height: 12),
                        Panel(
                          border: const Color(0x55EF4444),
                          child: Text(st.server.error!, style: const TextStyle(color: K.danger)),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _Hero(
                              icon: Icons.north_east_rounded,
                              label: 'إرسال',
                              sub: 'صور، فيديو، تطبيقات، أي ملف',
                              filled: true,
                              onTap: () => _push(context, const PickerScreen()),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _Hero(
                              icon: Icons.south_west_rounded,
                              label: 'استقبال',
                              sub: 'خلي جهازك ظاهر',
                              filled: false,
                              onTap: () => _push(context, const ReceiveScreen()),
                            ),
                          ),
                        ],
                      ),
                      if (open.isNotEmpty) ...[
                        const SectionTitle('جلسات شغالة'),
                        for (final s in open)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ListenableBuilder(
                              listenable: s,
                              builder: (context, _) => Panel(
                                onTap: () => _push(context, TransferRoom(session: s)),
                                child: Row(
                                  children: [
                                    Avatar(name: s.peerName, size: 40),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(s.peerName, style: const TextStyle(fontWeight: FontWeight.w700)),
                                          Text(sessionLabel(s), style: TextStyle(color: sessionColor(s), fontSize: 12)),
                                        ],
                                      ),
                                    ),
                                    if (s.busy)
                                      SizedBox(
                                        width: 34,
                                        height: 34,
                                        child: CircularProgressIndicator(
                                          value: s.totalBytes > 0 ? s.doneBytes / s.totalBytes : null,
                                          strokeWidth: 3,
                                          backgroundColor: K.line,
                                        ),
                                      )
                                    else
                                      const Icon(Icons.chevron_left_rounded, color: K.sub),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                      const SectionTitle('وصول سريع'),
                      GridView.count(
                        crossAxisCount: wide ? 4 : 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: wide ? 1.25 : 1.35,
                        children: [
                          _Quick(
                            icon: Icons.language_rounded,
                            label: 'وضع المتصفح',
                            sub: 'WebShare بدون تطبيق',
                            onTap: () => _push(context, const WebShareScreen()),
                          ),
                          _Quick(
                            icon: Icons.content_paste_go_rounded,
                            label: 'مشاركة الحافظة',
                            sub: 'ابعت النص المنسوخ',
                            onTap: () => _clipboard(context),
                          ),
                          _Quick(
                            icon: Icons.verified_user_outlined,
                            label: 'الأجهزة الموثوقة',
                            sub: '${Cfg.trusted.length} جهاز',
                            onTap: () => _push(context, const TrustedScreen()),
                          ),
                          _Quick(
                            icon: Icons.sync_rounded,
                            label: 'مزامنة مجلد',
                            sub: 'ابعت الجديد بس',
                            onTap: () => _push(context, const SyncScreen()),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final bool filled;
  final VoidCallback onTap;
  const _Hero({required this.icon, required this.label, required this.sub, required this.filled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = filled ? K.onAccent : K.text;
    return AspectRatio(
      aspectRatio: 1.05,
      child: Container(
        decoration: BoxDecoration(
          gradient: filled ? K.grad : null,
          color: filled ? null : K.card,
          borderRadius: BorderRadius.circular(28),
          border: filled ? null : Border.all(color: K.line),
          boxShadow: filled
              ? const [BoxShadow(color: Color(0x4400E5FF), blurRadius: 30, offset: Offset(0, 10))]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: filled ? const Color(0x33FFFFFF) : K.accentSoft,
                    ),
                    child: Icon(icon, color: filled ? K.onAccent : K.cyan, size: 26),
                  ),
                  const Spacer(),
                  Text(label, style: TextStyle(color: fg, fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Text(sub,
                      maxLines: 2,
                      style: TextStyle(color: filled ? const Color(0xCC001018) : K.sub, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final VoidCallback onTap;
  const _Quick({required this.icon, required this.label, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: K.cyan),
          const Spacer(),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: K.sub, fontSize: 11.5)),
        ],
      ),
    );
  }
}
