import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/transfer.dart';
import '../core/utils.dart';
import 'receive_screen.dart';
import 'send_screen.dart';
import 'theme.dart';
import 'transfer_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _rename(BuildContext context) async {
    final c = TextEditingController(text: AppState.I.deviceName);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: K.card2,
        title: const Text('اسم الجهاز'),
        content: TextField(controller: c, autofocus: true, maxLength: 30),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('حفظ')),
        ],
      ),
    );
    if (v != null) AppState.I.rename(v);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: AppState.I,
          builder: (context, _) {
            final st = AppState.I;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Turbo Share',
                            style: TextStyle(
                              color: K.gold,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .5,
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => _rename(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 160),
                                  child: Text(st.deviceName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: K.sub)),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.edit_outlined, size: 16, color: K.sub),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('مشاركة ملفات بدون إنترنت — بأقصى سرعة',
                        style: TextStyle(color: K.sub, fontSize: 13)),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        Expanded(
                          child: _BigAction(
                            icon: Icons.north_east_rounded,
                            label: 'إرسال',
                            filled: true,
                            onTap: () => Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => const SendScreen())),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _BigAction(
                            icon: Icons.south_west_rounded,
                            label: 'استقبال',
                            filled: false,
                            onTap: () => Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => const ReceiveScreen())),
                          ),
                        ),
                      ],
                    ),
                    const SectionTitle('السجل'),
                    if (st.history.isEmpty)
                      const Hint('لسه مفيش عمليات نقل.')
                    else
                      for (final t in st.history)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _HistoryTile(task: t),
                        ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _BigAction({required this.icon, required this.label, required this.filled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.black : K.gold;
    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: filled ? K.gold : K.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: filled ? K.gold : K.line, width: 1.2),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 46, color: fg),
              const SizedBox(height: 12),
              Text(label, style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final TransferTask task;
  const _HistoryTile({required this.task});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) => Panel(
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => TransferScreen(task: task))),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(task.incoming ? Icons.south_west_rounded : Icons.north_east_rounded, color: stateColor(task)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(task.peer, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    '${task.files.length} ملف • ${fmtSize(task.total)} • ${stateLabel(task)}',
                    style: const TextStyle(color: K.sub, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (task.active)
              Text('${(task.progress * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(color: K.gold, fontWeight: FontWeight.w700))
            else if (task.state == TState.done)
              Text(fmtSpeed(task.avgSpeed), style: const TextStyle(color: K.sub, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
