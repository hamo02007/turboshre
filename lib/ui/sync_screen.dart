import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/session.dart';
import '../core/utils.dart';
import 'file_browser.dart';
import 'picker_filter.dart';
import 'theme.dart';
import 'transfer_room.dart';
import 'widgets.dart';

/// Quick Folder Sync: compares a local folder with the copy on the other
/// device and sends only new / modified files.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});
  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  String? _folder;
  Session? _target;
  bool _busy = false;

  Future<void> _pickFolder() async {
    final p = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const FolderPickScreen()));
    if (p != null && mounted) setState(() => _folder = p);
  }

  Future<void> _run() async {
    final s = _target;
    final f = _folder;
    if (s == null || f == null) return;
    setState(() => _busy = true);
    try {
      final n = await s.syncFolder(f);
      if (!mounted) return;
      snack(context, n == 0 ? 'المجلد متزامن بالفعل ✓' : 'هيتبعت $n ملف جديد/متعدّل');
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TransferRoom(session: s)));
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مزامنة مجلد')),
      body: ListenableBuilder(
        listenable: AppState.I,
        builder: (context, _) {
          final active = AppState.I.openSessions.where((s) => s.state == SState.active).toList();
          if (_target != null && !active.contains(_target)) _target = null;
          if (_target == null && active.length == 1) _target = active.first;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Hint(
                    'بتقارن مجلد عندك (مثلاً مجلد المذاكرة أو المشروع) بنسخته على الجهاز التاني، '
                    'وتبعت الملفات الجديدة أو اللي اتعدّلت بس. النسخة بتتحفظ هناك في: TurboShare/Sync/<اسم المجلد>.',
                  ),
                  const SectionTitle('1) الجهاز'),
                  if (active.isEmpty)
                    const Panel(
                      child: Text('مفيش جهاز متصل. افتح "إرسال" أو "استقبال" واتصل بالجهاز التاني الأول.',
                          style: TextStyle(height: 1.6)),
                    ),
                  for (final s in active)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Panel(
                        onTap: () => setState(() => _target = s),
                        border: identical(_target, s) ? K.cyan : null,
                        child: Row(
                          children: [
                            Avatar(name: s.peerName, size: 38),
                            const SizedBox(width: 12),
                            Expanded(child: Text(s.peerName, style: const TextStyle(fontWeight: FontWeight.w700))),
                            if (identical(_target, s)) const Icon(Icons.check_circle_rounded, color: K.cyan),
                          ],
                        ),
                      ),
                    ),
                  const SectionTitle('2) المجلد'),
                  Panel(
                    onTap: _pickFolder,
                    child: Row(
                      children: [
                        const Icon(Icons.folder_rounded, color: K.blue),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _folder ?? 'اختار مجلد…',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _folder == null ? K.sub : K.text),
                          ),
                        ),
                        const Icon(Icons.chevron_left_rounded, color: K.sub),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _busy
                      ? const Center(child: CircularProgressIndicator())
                      : GradientButton(
                          label: 'قارن وابعت الجديد',
                          icon: Icons.sync_rounded,
                          onPressed: (_target != null && _folder != null) ? _run : null,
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

/// Full-screen folder chooser (reuses the file browser).
class FolderPickScreen extends StatefulWidget {
  const FolderPickScreen({super.key});
  @override
  State<FolderPickScreen> createState() => _FolderPickScreenState();
}

class _FolderPickScreenState extends State<FolderPickScreen> {
  final PickerFilter _filter = PickerFilter();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اختار مجلد')),
      body: FileBrowser(
        filter: _filter,
        folderPick: true,
        onPickFolder: (p) => Navigator.of(context).pop(p),
      ),
    );
  }
}
