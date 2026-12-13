import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'core/permissions.dart';
import 'core/server.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';
import 'ui/transfer_room.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Storage (name, history, trusted devices, settings) + network services.
  await AppState.I.init();
  runApp(const TurboShareApp());
}

class TurboShareApp extends StatefulWidget {
  const TurboShareApp({super.key});
  @override
  State<TurboShareApp> createState() => _TurboShareAppState();
}

class _TurboShareAppState extends State<TurboShareApp> {
  final GlobalKey<ScaffoldMessengerState> _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    final st = AppState.I;
    st.openRoom = (s) {
      st.navKey.currentState?.push(MaterialPageRoute(builder: (_) => TransferRoom(session: s)));
    };
    st.toast = (msg) => _messenger.currentState?.showSnackBar(SnackBar(content: Text(msg)));
    st.askConnection = _ask;
    WidgetsBinding.instance.addPostFrameCallback((_) => PermissionService.requestStartup());
  }

  Future<AskResult> _ask(Map<String, dynamic> hello) async {
    final ctx = AppState.I.navKey.currentContext;
    if (ctx == null) return const AskResult(false, false);
    var trust = false;
    final name = (hello['n'] ?? 'جهاز').toString();
    final os = (hello['os'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          backgroundColor: K.card2,
          title: Row(
            children: [
              Avatar(name: name, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text(name)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('عايز يتصل بيك ويبعتلك ملفات${os.isNotEmpty ? ' ($os)' : ''}.'),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: trust,
                onChanged: (v) => setSt(() => trust = v ?? false),
                title: const Text('ثق في الجهاز ده دايمًا (قبول تلقائي)'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رفض')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('قبول')),
          ],
        ),
      ),
    );
    return AskResult(ok == true, ok == true && trust);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Turbo Share',
      debugShowCheckedModeBanner: false,
      navigatorKey: AppState.I.navKey,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(),
      darkTheme: buildTheme(),
      themeMode: ThemeMode.dark,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomeShell(),
    );
  }
}
