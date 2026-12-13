import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/utils.dart';
import 'theme.dart';
import 'widgets.dart';

class _Root {
  final String label;
  final String path;
  final IconData icon;
  const _Root(this.label, this.path, this.icon);
}

/// Simple file manager: browse any folder, pick files or whole folders.
class FileBrowser extends StatefulWidget {
  const FileBrowser({super.key});
  @override
  State<FileBrowser> createState() => _FileBrowserState();
}

class _FileBrowserState extends State<FileBrowser>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  String? _dir;
  List<FileSystemEntity> _entries = [];
  Map<String, int> _sizes = {};
  bool _loading = false;
  bool _allowed = true;
  String? _err;
  List<_Root> _roots = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAllowed();
  }

  Future<void> _init() async {
    await _checkAllowed();
    final r = await _buildRoots();
    if (mounted) setState(() => _roots = r);
  }

  Future<void> _checkAllowed() async {
    final a = await Native.hasAllFiles();
    if (!mounted) return;
    setState(() => _allowed = a);
    if (a && _dir != null) _open(_dir);
  }

  Future<List<_Root>> _buildRoots() async {
    final r = <_Root>[];
    void add(String label, String p, IconData icon) {
      try {
        if (p.isNotEmpty && Directory(p).existsSync()) r.add(_Root(label, p, icon));
      } catch (_) {}
    }

    if (Platform.isAndroid) {
      add('الذاكرة الداخلية', await Native.externalRoot() ?? '/storage/emulated/0', Icons.smartphone_outlined);
      final dl = await Native.downloadsDir();
      if (dl != null) add('التنزيلات', dl, Icons.download_outlined);
      try {
        for (final e in Directory('/storage').listSync()) {
          final n = baseName(e.path);
          if (RegExp(r'^[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}$').hasMatch(n)) {
            add('كارت الذاكرة ($n)', e.path, Icons.sd_card_outlined);
          }
        }
      } catch (_) {}
    } else {
      final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ?? '';
      final sep = Platform.pathSeparator;
      add('الرئيسية', home, Icons.home_outlined);
      add('سطح المكتب', '$home${sep}Desktop', Icons.desktop_windows_outlined);
      add('المستندات', '$home${sep}Documents', Icons.description_outlined);
      add('التنزيلات', '$home${sep}Downloads', Icons.download_outlined);
      add('الصور', '$home${sep}Pictures', Icons.image_outlined);
      add('الفيديوهات', '$home${sep}Videos', Icons.movie_outlined);
      add('الموسيقى', '$home${sep}Music', Icons.music_note_outlined);
      if (Platform.isWindows) {
        for (var c = 67; c <= 90; c++) {
          final l = String.fromCharCode(c);
          add('القرص $l:', '$l:\\', Icons.storage_rounded);
        }
      } else {
        add('جذر النظام /', '/', Icons.storage_rounded);
      }
    }
    return r;
  }

  bool _isRoot(String p) => _roots.any((r) => r.path == p);

  Future<void> _open(String? path) async {
    setState(() {
      _dir = path;
      _loading = path != null;
      _err = null;
      _entries = [];
    });
    if (path == null) return;
    try {
      final list = await Directory(path).list(followLinks: false).toList();
      list.removeWhere((e) => baseName(e.path).startsWith('.'));
      list.sort((a, b) {
        final ad = a is Directory;
        final bd = b is Directory;
        if (ad != bd) return ad ? -1 : 1;
        return baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase());
      });
      final sizes = <String, int>{};
      await Future.wait(list.whereType<File>().map((f) async {
        try {
          sizes[f.path] = await f.length();
        } catch (_) {
          sizes[f.path] = 0;
        }
      }));
      if (!mounted || _dir != path) return;
      setState(() {
        _entries = list;
        _sizes = sizes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _err = 'مش قادر أفتح المجلد ده (ممكن محتاج صلاحية).';
      });
    }
  }

  void _up() {
    final d = _dir;
    if (d == null) return;
    if (_isRoot(d)) {
      _open(null);
      return;
    }
    final parent = Directory(d).parent.path;
    _open(parent == d ? null : parent);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_allowed && Platform.isAndroid) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Panel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.folder_open_outlined, color: K.gold, size: 44),
                const SizedBox(height: 12),
                const Text(
                  'عشان تتصفح كل الملفات (PDF، Word، مضغوط، أي صيغة) لازم تسمح للتطبيق بالوصول لكل الملفات.',
                  textAlign: TextAlign.center,
                  style: TextStyle(height: 1.6),
                ),
                const SizedBox(height: 14),
                FilledButton(onPressed: Native.openAllFilesSettings, child: const Text('السماح')),
              ],
            ),
          ),
        ),
      );
    }

    final dir = _dir;
    if (dir == null) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          for (final r in _roots)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                onTap: () => _open(r.path),
                child: Row(
                  children: [
                    Icon(r.icon, color: K.gold),
                    const SizedBox(width: 14),
                    Expanded(child: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                    const Icon(Icons.chevron_left_rounded, color: K.sub),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final st = AppState.I;
        final dirSelected = st.isSelected(dir);
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.line))),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'رجوع',
                    onPressed: _up,
                    icon: const Icon(Icons.arrow_upward_rounded, color: K.gold),
                  ),
                  Expanded(
                    child: Text(
                      dir,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(color: K.sub, fontSize: 12),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => st.toggle(ShareItem(path: dir, name: baseName(dir), size: 0, isDir: true)),
                    icon: Icon(dirSelected ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
                    label: const Text('المجلد كله'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _err != null
                      ? Center(child: Hint(_err!))
                      : _entries.isEmpty
                          ? const Center(child: Hint('المجلد فاضي'))
                          : ListView.builder(
                              itemCount: _entries.length,
                              itemBuilder: (context, i) {
                                final e = _entries[i];
                                final name = baseName(e.path);
                                final sel = st.isSelected(e.path);
                                if (e is Directory) {
                                  return ListTile(
                                    leading: const Icon(Icons.folder_rounded, color: K.gold),
                                    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    trailing: IconButton(
                                      icon: SelCheck(sel),
                                      onPressed: () => st.toggle(
                                          ShareItem(path: e.path, name: name, size: 0, isDir: true)),
                                    ),
                                    onTap: () => _open(e.path),
                                  );
                                }
                                final size = _sizes[e.path] ?? 0;
                                return ListTile(
                                  leading: Icon(iconForName(name), color: K.text),
                                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(fmtSize(size), style: const TextStyle(color: K.sub, fontSize: 12)),
                                  trailing: SelCheck(sel),
                                  onTap: () => st.toggle(ShareItem(path: e.path, name: name, size: size)),
                                );
                              },
                            ),
            ),
          ],
        );
      },
    );
  }
}
