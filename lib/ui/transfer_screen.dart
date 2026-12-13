import 'dart:io';

import 'package:flutter/material.dart';

import '../core/transfer.dart';
import '../core/utils.dart';
import 'theme.dart';
import 'widgets.dart';

String stateLabel(TransferTask t) {
  switch (t.state) {
    case TState.connecting:
      return 'بيتصل…';
    case TState.waiting:
      return 'مستني موافقة الجهاز التاني…';
    case TState.running:
      return t.incoming ? 'بيستقبل' : 'بيبعت';
    case TState.done:
      return 'تم بنجاح';
    case TState.rejected:
      return 'اترفض';
    case TState.failed:
      return 'فشل';
    case TState.cancelled:
      return 'اتلغى';
  }
}

Color stateColor(TransferTask t) {
  switch (t.state) {
    case TState.done:
      return K.ok;
    case TState.failed:
    case TState.rejected:
    case TState.cancelled:
      return K.danger;
    default:
      return K.gold;
  }
}

class TransferScreen extends StatelessWidget {
  final TransferTask task;
  const TransferScreen({super.key, required this.task});

  void _openFolder(String dir) {
    try {
      if (Platform.isWindows) {
        Process.run('explorer', [dir]);
      } else if (Platform.isLinux) {
        Process.run('xdg-open', [dir]);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(task.incoming ? 'استقبال من ${task.peer}' : 'إرسال إلى ${task.peer}')),
      body: ListenableBuilder(
        listenable: task,
        builder: (context, _) {
          final indeterminate = task.state == TState.connecting || task.state == TState.waiting;
          final pct = (task.progress * 100).toStringAsFixed(0);
          final shown = task.files.length > 200 ? task.files.sublist(0, 200) : task.files;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 8),
              Center(
                child: SizedBox(
                  width: 210,
                  height: 210,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: indeterminate ? null : task.progress,
                          strokeWidth: 9,
                          strokeCap: StrokeCap.round,
                          backgroundColor: K.card2,
                          color: stateColor(task),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$pct%',
                              style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, color: K.text)),
                          const SizedBox(height: 4),
                          Text(stateLabel(task), style: TextStyle(color: stateColor(task), fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(child: _Stat('السرعة', fmtSpeed(task.active ? task.speed : task.avgSpeed))),
                  const SizedBox(width: 10),
                  Expanded(child: _Stat('المتبقي', task.active ? fmtDuration(task.eta) : '--')),
                  const SizedBox(width: 10),
                  Expanded(child: _Stat('تم', '${fmtSize(task.done)}\nمن ${fmtSize(task.total)}')),
                ],
              ),
              if (task.error != null && task.state != TState.done) ...[
                const SizedBox(height: 14),
                Panel(
                  border: const Color(0x55FF5E5B),
                  child: Text(task.error!, style: const TextStyle(color: K.danger, height: 1.5)),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  if (task.active)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: task.cancel,
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('إلغاء'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: K.danger,
                          side: const BorderSide(color: K.danger),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    )
                  else ...[
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                        child: const Text('تمام'),
                      ),
                    ),
                    if (task.incoming && task.saveDir != null && !Platform.isAndroid) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _openFolder(task.saveDir!),
                          icon: const Icon(Icons.folder_open_outlined),
                          label: const Text('فتح المجلد'),
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
              if (task.incoming && task.saveDir != null) ...[
                const SizedBox(height: 10),
                Hint('بتتحفظ في: ${task.saveDir}'),
              ],
              const SectionTitle('الملفات'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      ListTile(
                        dense: true,
                        leading: Icon(iconForName(shown[i].name), color: K.gold),
                        title: Text(baseName(shown[i].name), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(fmtSize(shown[i].size), style: const TextStyle(color: K.sub)),
                        trailing: _fileMark(i),
                      ),
                    if (task.files.length > shown.length)
                      Hint('و ${task.files.length - shown.length} ملف كمان…'),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget? _fileMark(int i) {
    final finishedAll = task.state == TState.done;
    if (finishedAll || i < task.index) return const Icon(Icons.check_circle, color: K.ok, size: 20);
    if (i == task.index && task.state == TState.running) {
      return const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    }
    return null;
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        children: [
          Text(label, style: const TextStyle(color: K.sub, fontSize: 12)),
          const SizedBox(height: 6),
          Text(value,
              textAlign: TextAlign.center,
              style: const TextStyle(color: K.text, fontWeight: FontWeight.w700, fontSize: 14)),
        ],
      ),
    );
  }
}
