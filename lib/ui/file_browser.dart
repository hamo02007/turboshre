import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/utils.dart';
import 'picker_filter.dart';
import 'theme.dart';
import 'widgets.dart';

class _Root {
  final String label;
  final String path;
  final IconData icon;
  const _Root(this.label, this.path, this.icon);
}

/// File manager: browse every folder, filter (docs / archives...), pick files
/// or whole folders. In [folderPick] mode it returns a folder path instead.
class FileBrowser extends StatefulWidget {
  final PickerFilter filter;
  final bool folderPick;
  final void Function(String path)? onPickFolder;
  const FileBrowser({super.key, required this.filter, this.folderPick = false, this.onPickFolder});

  @override
  State<FileBrowser> createState() => _FileBrowserState();
}

class _FileBrowserState extends State<FileBrowser> with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  String? _dir;
  List<FileSystemEntity> _entries = [];
  final Map<String, FileStat> _stats = {};
  bool _loading = false;
  bool _allowed = true;
  String? _err;
  List<_Root> _roots = [];
  String _kind = 'all';

  static const _kinds = <String, String>{
    'all': 'الكل',
    'doc': 'المستندات',
    'archive': 'المضغوطة',
    'image': 'الصور',
    'video': 'الفيديو',
    'audio': 'الصوت',
    'app': 'التطبيقات',
  };

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.filter.addListener(_onFilter);
    _init();
  }

  @override
  void dispose() {
    widget.filter.removeListener(_onFilter);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onFilter() {
    if (mounted) setState(() {});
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
    final was = _allowed;
    setState(() => _allowed = a);
    if (a && !was) {
      final r = await _buildRoots();
      if (mounted) setState(() => _roots = r);
    }
  }

  Future<List<_Root>> _buildRoots() async {
    final r = <_Root>[];
    void add(String label, String p, IconData icon) {
      try {
        if (p.isNotEmpty && Directory(p).existsSync() && !r.any((e) => e.path == p)) {
          r.add(_Root(label, p, icon));
        }
      } catch (_) {}
    }

    if (Platform.isAndroid) {
      final root = await Native.externalRoot() ?? '/storage/emulated/0';
      add('الذاكرة الداخلية', root, Icons.smartphone_outlined);
      final dl = await Native.downloadsDir();
      if (dl != null) add('التنزيلات', dl, Icons.download_outlined);
      add('المستندات', '$root/Documents', Icons.description_outlined);
      add('الكاميرا', '$root/DCIM', Icons.photo_camera_outlined);
      add('ملفات Turbo Share', AppState.I.receiveDir, Icons.bolt_rounded);
      try {
        for (final e in Directory('/storage').listSync()) {
          final n = baseName(e.path);
          if (RegExp(r'^[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}$').hasMatch(n)) {
            add('كارت الذاكرة ($n)', e.path, Icons.sd_card_outlined);
          }
        }
      } catch (_) {}
    } else {
      final home = homeDir();
      final sep = Platform.pathSeparator;
      add('الرئيسية', home, Icons.home_outlined);
      add('سطح المكتب', '$home${sep}Desktop', Icons.desktop_windows_outlined);
      add('المستندات', '$home${sep}Documents', Icons.description_outlined);
      add('التنزيلات', '$home${sep}Downloads', Icons.download_outlined);
      add('الصور', '$home${sep}Pictures', Icons.image_outlined);
      add('الفيديوهات', '$home${sep}Videos', Icons.movie_outlined);
      add('الموسيقى', '$home${sep}Music', Icons.music_note_outlined);
      add('ملفات Turbo Share', AppState.I.receiveDir, Icons.bolt_rounded);
      if (Platform.isWindows) {
        for (var c = 67; c <= 90; c++) {
          final l = String.fromCharCode(c);
          add('القرص $l:', '$l:\\', Icons.storage_rounded);
        }
      } else {
        add('جذر النظام /', '/', Icons.storage_rounded);
        add('الوسائط الخارجية', '/media', Icons.usb_rounded);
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
      _stats.clear();
    });
    if (path == null) return;
    try {
      final list = await Directory(path).list(followLinks: false).toList();
      list.removeWhere((e) => baseName(e.path).startsWith('.') || e.path.endsWith('.tspart'));
      final stats = <String, FileStat>{};
      await Future.wait(list.map((e) async {
        try {
          stats[e.path] = await e.stat();
        } catch (_) {}
      }));
      if (!mounted || _dir != path) return;
      setState(() {
        _entries = list;
        _stats.addAll(stats);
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

  List<FileSystemEntity> _visible() {
    final q = widget.filter.query.toLowerCase();
    final dirs = <FileSystemEntity>[];
    final files = <FileSystemEntity>[];
    for (final e in _entries) {
      final name = baseName(e.path);
      if (q.isNotEmpty && !name.toLowerCase().contains(q)) continue;
      if (e is Directory) {
        dirs.add(e);
      } else if (!widget.folderPick) {
        if (_kind != 'all' && kindOf(name) != _kind) continue;
        files.add(e);
      }
    }
    int cmp(FileSystemEntity a, FileSystemEntity b) {
      final sa = _stats[a.path];
      final sb = _stats[b.path];
      switch (widget.filter.sort) {
        case SortBy.newest:
          return (sb?.modified ?? DateTime(0)).compareTo(sa?.modified ?? DateTime(0));
        case SortBy.size:
          return (sb?.size ?? 0).compareTo(sa?.size ?? 0);
        case SortBy.name:
          return baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase());
      }
      // ignore: dead_code
      return 0;
    }

    dirs.sort((a, b) => baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase()));
    files.sort(cmp);
    return [...dirs, ...files];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_allowed && Platform.isAndroid) {
      return EmptyState(
        icon: Icons.folder_open_outlined,
        text: 'عشان تتصفح كل الملفات (PDF، Word، مضغوط، أي صيغة) لازم تسمح للتطبيق بالوصول لكل الملفات.',
        action: GradientButton(label: 'السماح', icon: Icons.lock_open_rounded, onPressed: Native.openAllFilesSettings),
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
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: K.accentSoft, borderRadius: BorderRadius.circular(12)),
                      child: Icon(r.icon, color: K.cyan),
                    ),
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
        final items = _visible();
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.line))),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'رجوع',
                    onPressed: _up,
                    icon: const Icon(Icons.arrow_upward_rounded, color: K.cyan),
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
                  if (widget.folderPick)
                    FilledButton(
                      onPressed: () => widget.onPickFolder?.call(dir),
                      child: const Text('اختيار المجلد ده'),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => st.toggle(ShareItem(path: dir, name: baseName(dir), size: 0, isDir: true)),
                      icon: Icon(dirSelected ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
                      label: const Text('المجلد كله'),
                    ),
                ],
              ),
            ),
            if (!widget.folderPick)
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  children: [
                    for (final e in _kinds.entries)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: _kind == e.key,
                          onSelected: (_) => setState(() => _kind = e.key),
                          selectedColor: K.accentSoft,
                          side: const BorderSide(color: K.line),
                          labelStyle: TextStyle(color: _kind == e.key ? K.cyan : K.text, fontSize: 12),
                          showCheckmark: false,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _err != null
                      ? EmptyState(icon: Icons.block_rounded, text: _err!)
                      : items.isEmpty
                          ? const EmptyState(icon: Icons.folder_off_outlined, text: 'مفيش حاجة هنا')
                          : ListView.builder(
                              itemCount: items.length,
                              itemBuilder: (context, i) {
                                final e = items[i];
                                final name = baseName(e.path);
                                final sel = st.isSelected(e.path);
                                final stt = _stats[e.path];
                                if (e is Directory) {
                                  return ListTile(
                                    leading: const Icon(Icons.folder_rounded, color: K.blue, size: 34),
                                    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    trailing: widget.folderPick
                                        ? const Icon(Icons.chevron_left_rounded, color: K.sub)
                                        : IconButton(
                                            icon: SelCheck(sel),
                                            onPressed: () =>
                                                st.toggle(ShareItem(path: e.path, name: name, size: 0, isDir: true)),
                                          ),
                                    onTap: () => _open(e.path),
                                  );
                                }
                                final size = stt?.size ?? 0;
                                return ListTile(
                                  leading: FileIcon(name),
                                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    '${fmtSize(size)}  •  ${fmtDate(stt?.modified.millisecondsSinceEpoch ?? 0)}',
                                    style: const TextStyle(color: K.sub, fontSize: 12),
                                  ),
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
