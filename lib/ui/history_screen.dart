import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/utils.dart';
import 'picker_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// History: Received / Sent, open • install • send again • delete.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('السجل'),
          bottom: const TabBar(
            indicatorColor: K.cyan,
            labelColor: K.cyan,
            unselectedLabelColor: K.sub,
            dividerColor: K.line,
            tabs: [
              Tab(icon: Icon(Icons.south_west_rounded), text: 'المستلمة'),
              Tab(icon: Icon(Icons.north_east_rounded), text: 'المرسلة'),
            ],
          ),
        ),
        body: const TabBarView(children: [_HistoryList(incoming: true), _HistoryList(incoming: false)]),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  final bool incoming;
  const _HistoryList({required this.incoming});

  Future<void> _actions(BuildContext context, HistoryEntry e) async {
    final exists = e.path.isNotEmpty && File(e.path).existsSync();
    final ext = extOf(e.name);
    final installable = ext == 'apk' || ext == 'exe' || ext == 'msi';
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: K.card2,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: FileIcon(e.name),
              title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(e.path, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            ),
            const Divider(),
            if (exists)
              ListTile(
                leading: Icon(installable ? Icons.install_mobile_rounded : Icons.open_in_new_rounded, color: K.cyan),
                title: Text(installable ? 'تثبيت / تشغيل' : 'فتح'),
                onTap: () => Navigator.pop(ctx, 'open'),
              ),
            if (exists && !Platform.isAndroid)
              ListTile(
                leading: const Icon(Icons.folder_open_rounded, color: K.cyan),
                title: const Text('إظهار في المجلد'),
                onTap: () => Navigator.pop(ctx, 'reveal'),
              ),
            if (exists)
              ListTile(
                leading: const Icon(Icons.send_rounded, color: K.cyan),
                title: const Text('مشاركة تاني'),
                onTap: () => Navigator.pop(ctx, 'resend'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: K.sub),
              title: const Text('حذف من السجل'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
            if (exists && e.incoming)
              ListTile(
                leading: const Icon(Icons.delete_forever_rounded, color: K.danger),
                title: const Text('حذف من السجل ومن الجهاز', style: TextStyle(color: K.danger)),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || r == null) return;
    final st = AppState.I;
    switch (r) {
      case 'open':
        final err = await openFileExternal(e.path);
        if (err != null && context.mounted) snack(context, err);
        break;
      case 'reveal':
        await revealInFolder(e.path);
        break;
      case 'resend':
        st.clearSelection();
        st.toggle(ShareItem(path: e.path, name: e.name, size: e.size));
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PickerScreen()));
        break;
      case 'remove':
        st.removeHistory(e);
        break;
      case 'delete':
        st.removeHistory(e, deleteFile: true);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final list = AppState.I.history.where((e) => e.incoming == incoming).toList();
        if (list.isEmpty) {
          return EmptyState(
            icon: incoming ? Icons.move_to_inbox_outlined : Icons.outbox_outlined,
            text: incoming ? 'لسه ما استلمتش حاجة' : 'لسه ما بعتّش حاجة',
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
              itemCount: list.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () => AppState.I.clearHistory(incoming),
                      icon: const Icon(Icons.clear_all_rounded, size: 18),
                      label: const Text('مسح الكل'),
                    ),
                  );
                }
                final e = list[i - 1];
                Color c = K.sub;
                String st = '';
                switch (e.status) {
                  case 'ok':
                    c = K.ok;
                    st = '✓';
                    break;
                  case 'mismatch':
                    c = K.danger;
                    st = 'تالف';
                    break;
                  case 'failed':
                    c = K.danger;
                    st = 'فشل';
                    break;
                  case 'cancelled':
                    c = K.danger;
                    st = 'اتلغى';
                    break;
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    onTap: () => _actions(context, e),
                    child: Row(
                      children: [
                        FileIcon(e.name),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                '${fmtSize(e.size)} • ${incoming ? 'من' : 'إلى'} ${e.peer} • ${fmtDate(e.time)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: K.sub, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        Text(st, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
