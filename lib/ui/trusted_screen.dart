import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/prefs.dart';
import 'theme.dart';
import 'widgets.dart';

/// Trusted devices: connect instantly and receive without confirmation.
class TrustedScreen extends StatelessWidget {
  const TrustedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة الموثوقة')),
      body: ListenableBuilder(
        listenable: AppState.I,
        builder: (context, _) {
          final st = AppState.I;
          final list = Cfg.trusted.entries.toList();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Hint(
                    'الأجهزة دي (زي لابتوبك وموبايلك) بتتصل بيك وتبعتلك على طول من غير ما تسألك. '
                    'تقدر تضيف جهاز من زرار الدرع 🛡 جوه غرفة النقل، أو من رسالة طلب الاتصال.',
                  ),
                  const SizedBox(height: 8),
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        const Expanded(child: Text('قبول أي جهاز تلقائي (مش منصوح بيه في الأماكن العامة)')),
                        Switch(value: Cfg.autoAcceptAll, onChanged: st.setAutoAccept),
                      ],
                    ),
                  ),
                  const SectionTitle('الأجهزة'),
                  if (list.isEmpty)
                    const EmptyState(icon: Icons.verified_user_outlined, text: 'مفيش أجهزة موثوقة لسه'),
                  for (final e in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        child: Row(
                          children: [
                            Avatar(name: e.value, size: 42),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(e.value, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(e.key, textDirection: TextDirection.ltr,
                                      style: const TextStyle(color: K.sub, fontSize: 11)),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'إزالة',
                              icon: const Icon(Icons.delete_outline_rounded, color: K.danger),
                              onPressed: () => st.untrust(e.key),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
