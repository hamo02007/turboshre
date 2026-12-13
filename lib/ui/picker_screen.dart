import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/media_repo.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/session.dart';
import '../core/utils.dart';
import 'file_browser.dart';
import 'picker_filter.dart';
import 'radar_screen.dart';
import 'theme.dart';
import 'widgets.dart';

enum PickMode { send, addTo, collect }

/// Tabbed picker: Apps • Photos • Videos • Audio • Files, with search & sort.
class PickerScreen extends StatefulWidget {
  final PickMode mode;
  final Session? session;
  const PickerScreen({super.key, this.mode = PickMode.send, this.session});

  @override
  State<PickerScreen> createState() => _PickerScreenState();
}

class _PickerScreenState extends State<PickerScreen> {
  final PickerFilter _filter = PickerFilter();
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    _search.dispose();
    super.dispose();
  }

  String get _sortLabel {
    switch (_filter.sort) {
      case SortBy.newest:
        return 'الأحدث';
      case SortBy.name:
        return 'الاسم';
      case SortBy.size:
        return 'الحجم';
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mode == PickMode.addTo
        ? 'إضافة ملفات للجلسة'
        : (widget.mode == PickMode.collect ? 'اختار ملفات للمشاركة' : 'اختار اللي هتبعته');
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(112),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: TextField(
                            controller: _search,
                            onChanged: _filter.setQuery,
                            decoration: InputDecoration(
                              hintText: 'بحث…',
                              prefixIcon: const Icon(Icons.search_rounded, size: 20),
                              filled: true,
                              fillColor: K.card,
                              contentPadding: EdgeInsets.zero,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: K.line),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: K.line),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ListenableBuilder(
                        listenable: _filter,
                        builder: (context, _) => PopupMenuButton<SortBy>(
                          tooltip: 'ترتيب',
                          color: K.card2,
                          initialValue: _filter.sort,
                          onSelected: _filter.setSort,
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: SortBy.newest, child: Text('الأحدث')),
                            PopupMenuItem(value: SortBy.name, child: Text('الاسم')),
                            PopupMenuItem(value: SortBy.size, child: Text('الحجم')),
                          ],
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: K.card,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: K.line),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.sort_rounded, size: 18, color: K.cyan),
                                const SizedBox(width: 6),
                                Text(_sortLabel, style: const TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  indicatorColor: K.cyan,
                  labelColor: K.cyan,
                  unselectedLabelColor: K.sub,
                  dividerColor: Colors.transparent,
                  tabs: [
                    Tab(height: 52, icon: Icon(Icons.apps_rounded, size: 20), text: 'التطبيقات'),
                    Tab(height: 52, icon: Icon(Icons.photo_library_outlined, size: 20), text: 'الصور'),
                    Tab(height: 52, icon: Icon(Icons.video_library_outlined, size: 20), text: 'الفيديو'),
                    Tab(height: 52, icon: Icon(Icons.library_music_outlined, size: 20), text: 'الصوت'),
                    Tab(height: 52, icon: Icon(Icons.folder_outlined, size: 20), text: 'الملفات'),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            AppsTab(filter: _filter),
            PhotosTab(filter: _filter),
            VideosTab(filter: _filter),
            AudioTab(filter: _filter),
            FileBrowser(filter: _filter),
          ],
        ),
        bottomNavigationBar: SelectionBar(mode: widget.mode, session: widget.session),
      ),
    );
  }
}

/// Floating bar: count • total size • clear • action.
class SelectionBar extends StatelessWidget {
  final PickMode mode;
  final Session? session;
  const SelectionBar({super.key, required this.mode, this.session});

  Future<void> _act(BuildContext context) async {
    final st = AppState.I;
    if (mode == PickMode.send) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RadarScreen()));
      return;
    }
    if (mode == PickMode.addTo) {
      final s = session;
      if (s != null) {
        final items = st.selected.values.toList();
        st.clearSelection();
        s.offer(items);
      }
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final st = AppState.I;
        final n = st.selected.length;
        final label = mode == PickMode.addTo ? 'إضافة' : (mode == PickMode.collect ? 'تم' : 'إرسال');
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: n == 0
              ? const SizedBox(width: double.infinity)
              : SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: K.card2,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: K.line),
                        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 24, offset: Offset(0, 8))],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('$n عنصر مختار', style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(fmtSize(st.selectedSize), style: const TextStyle(color: K.sub, fontSize: 12)),
                              ],
                            ),
                          ),
                          TextButton(onPressed: st.clearSelection, child: const Text('مسح')),
                          const SizedBox(width: 6),
                          GradientButton(
                            label: label,
                            icon: mode == PickMode.send ? Icons.send_rounded : Icons.check_rounded,
                            onPressed: () => _act(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

ShareItem _itemOf(MediaEntry m, String kind) =>
    ShareItem(path: m.path, name: m.name.isEmpty ? baseName(m.path) : m.name, size: m.size, kind: kind);

/// "Select all" toggle for the visible list.
class _SelectAll extends StatelessWidget {
  final List<MediaEntry> items;
  final String kind;
  const _SelectAll(this.items, this.kind);

  @override
  Widget build(BuildContext context) {
    final st = AppState.I;
    final all = items.isNotEmpty && items.every((e) => st.isSelected(e.path));
    return TextButton.icon(
      onPressed: items.isEmpty ? null : () => st.selectMany(items.map((e) => _itemOf(e, kind)).toList(), !all),
      icon: Icon(all ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
      label: Text(all ? 'إلغاء الكل' : 'تحديد الكل (${items.length})'),
    );
  }
}

/// Common loader for media tabs.
abstract class _MediaTabState<T extends StatefulWidget> extends State<T> with AutomaticKeepAliveClientMixin<T> {
  String get type;
  PickerFilter get filter;
  late Future<List<MediaEntry>> future = _load(false);

  @override
  bool get wantKeepAlive => true;

  Future<List<MediaEntry>> _load(bool refresh) async {
    if (Platform.isAndroid && type != 'apps') await Native.requestPerms('media');
    return MediaRepo.load(type, refresh: refresh);
  }

  void reload() => setState(() => future = _load(true));

  @override
  void initState() {
    super.initState();
    filter.addListener(_onFilter);
  }

  @override
  void dispose() {
    filter.removeListener(_onFilter);
    super.dispose();
  }

  void _onFilter() {
    if (mounted) setState(() {});
  }

  Widget body(List<MediaEntry> items);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<MediaEntry>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snap.data ?? const <MediaEntry>[];
        if (items.isEmpty) {
          return EmptyState(
            icon: Icons.inbox_outlined,
            text: 'مفيش حاجة ظاهرة هنا — ممكن محتاج تسمح بالوصول.',
            action: OutlinedButton(onPressed: reload, child: const Text('السماح وإعادة التحميل')),
          );
        }
        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListenableBuilder(listenable: AppState.I, builder: (context, _) => body(items)),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Apps
class AppsTab extends StatefulWidget {
  final PickerFilter filter;
  const AppsTab({super.key, required this.filter});
  @override
  State<AppsTab> createState() => _AppsTabState();
}

class _AppsTabState extends _MediaTabState<AppsTab> {
  final Map<String, Uint8List?> _icons = {};

  @override
  String get type => 'apps';
  @override
  PickerFilter get filter => widget.filter;

  @override
  Future<List<MediaEntry>> _load(bool refresh) async {
    if (Platform.isAndroid) {
      final raw = await Native.listApps();
      _icons.clear();
      for (final m in raw) {
        final ic = m['icon'];
        _icons[(m['path'] ?? '').toString()] = ic is Uint8List ? ic : null;
      }
      return raw.map(MediaEntry.fromMap).toList();
    }
    return MediaRepo.load(type, refresh: refresh);
  }

  @override
  Widget body(List<MediaEntry> all) {
    final items = filter.apply(all, alsoBucket: false);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Hint(Platform.isAndroid ? 'التطبيقات المثبتة (تتبعت APK)' : 'ملفات التثبيت (EXE / MSI / APK…)'),
                ),
                _SelectAll(items, 'app'),
              ],
            ),
          );
        }
        final a = items[i - 1];
        final icon = _icons[a.path];
        final name = Platform.isAndroid ? '${safeName(a.name)}.apk' : a.name;
        final sel = AppState.I.isSelected(a.path);
        return ListTile(
          leading: icon != null
              ? Image.memory(icon, width: 42, height: 42, gaplessPlayback: true)
              : FileIcon(Platform.isAndroid ? 'x.apk' : a.name, size: 42),
          title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            a.split ? '${fmtSize(a.size)} • تطبيق مقسّم (هيتبعت الجزء الأساسي)' : fmtSize(a.size),
            style: const TextStyle(color: K.sub, fontSize: 12),
          ),
          trailing: SelCheck(sel),
          onTap: () => AppState.I.toggle(ShareItem(path: a.path, name: name, size: a.size, kind: 'app')),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Photos
class PhotosTab extends StatefulWidget {
  final PickerFilter filter;
  const PhotosTab({super.key, required this.filter});
  @override
  State<PhotosTab> createState() => _PhotosTabState();
}

class _PhotosTabState extends _MediaTabState<PhotosTab> {
  bool _albums = false;
  String? _album;

  @override
  String get type => 'image';
  @override
  PickerFilter get filter => widget.filter;

  Widget _thumb(String path) => Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 260,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => Container(color: K.card2, child: const Icon(Icons.image_outlined, color: K.sub)),
      );

  Widget _grid(List<MediaEntry> items) {
    return GridView.builder(
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 130,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final m = items[i];
        final sel = AppState.I.isSelected(m.path);
        return GestureDetector(
          onTap: () => AppState.I.toggle(_itemOf(m, 'image')),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _thumb(m.path),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  color: sel ? const Color(0x6600E5FF) : Colors.transparent,
                ),
                Positioned(top: 6, left: 6, child: SelCheck(sel)),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget body(List<MediaEntry> all) {
    final items = filter.apply(all);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Row(
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('كل الصور')),
              ButtonSegment(value: true, label: Text('الألبومات')),
            ],
            selected: {_albums},
            onSelectionChanged: (s) => setState(() {
              _albums = s.first;
              _album = null;
            }),
          ),
          const Spacer(),
          if (!_albums || _album != null)
            _SelectAll(_album == null ? items : items.where((e) => e.bucket == _album).toList(), 'image'),
        ],
      ),
    );
    if (!_albums) {
      return Column(children: [header, Expanded(child: _grid(items))]);
    }
    if (_album != null) {
      final inAlbum = items.where((e) => e.bucket == _album).toList();
      return Column(
        children: [
          header,
          ListTile(
            dense: true,
            leading: const Icon(Icons.arrow_forward_rounded, color: K.cyan),
            title: Text(_album!, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${inAlbum.length} صورة', style: const TextStyle(color: K.sub)),
            onTap: () => setState(() => _album = null),
          ),
          Expanded(child: _grid(inAlbum)),
        ],
      );
    }
    final groups = <String, List<MediaEntry>>{};
    for (final m in items) {
      groups.putIfAbsent(m.bucket.isEmpty ? 'أخرى' : m.bucket, () => <MediaEntry>[]).add(m);
    }
    final keys = groups.keys.toList()..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
    return Column(
      children: [
        header,
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: .82,
            ),
            itemCount: keys.length,
            itemBuilder: (context, i) {
              final k = keys[i];
              final list = groups[k]!;
              return GestureDetector(
                onTap: () => setState(() => _album = k),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox.expand(child: _thumb(list.first.path)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${list.length}', style: const TextStyle(color: K.sub, fontSize: 12)),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Videos
class VideosTab extends StatefulWidget {
  final PickerFilter filter;
  const VideosTab({super.key, required this.filter});
  @override
  State<VideosTab> createState() => _VideosTabState();
}

class _VideosTabState extends _MediaTabState<VideosTab> {
  final Map<String, Future<Uint8List?>> _thumbs = {};

  @override
  String get type => 'video';
  @override
  PickerFilter get filter => widget.filter;

  Widget _thumb(String path) {
    if (!Platform.isAndroid) {
      return Container(color: K.card2, child: const Icon(Icons.movie_outlined, color: K.sub));
    }
    final f = _thumbs.putIfAbsent(path, () => Native.videoThumb(path));
    return FutureBuilder<Uint8List?>(
      future: f,
      builder: (context, snap) {
        final b = snap.data;
        if (b == null) return Container(color: K.card2);
        return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
      },
    );
  }

  @override
  Widget body(List<MediaEntry> all) {
    final items = filter.apply(all);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [const Spacer(), _SelectAll(items, 'video')]),
          );
        }
        final m = items[i - 1];
        final sel = AppState.I.isSelected(m.path);
        final info = <String>[
          if (m.duration > 0) fmtMs(m.duration),
          if (m.width > 0 && m.height > 0) '${m.width}×${m.height}',
          fmtSize(m.size),
        ].join('  •  ');
        return InkWell(
          onTap: () => AppState.I.toggle(_itemOf(m, 'video')),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 96,
                    height: 60,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _thumb(m.path),
                        const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 24)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text(info, style: const TextStyle(color: K.sub, fontSize: 12)),
                    ],
                  ),
                ),
                SelCheck(sel),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Audio
class AudioTab extends StatefulWidget {
  final PickerFilter filter;
  const AudioTab({super.key, required this.filter});
  @override
  State<AudioTab> createState() => _AudioTabState();
}

class _AudioTabState extends _MediaTabState<AudioTab> {
  int _mode = 0; // 0 tracks, 1 artists, 2 folders
  String? _group;

  @override
  String get type => 'audio';
  @override
  PickerFilter get filter => widget.filter;

  String _keyOf(MediaEntry m) {
    if (_mode == 1) return m.artist.isEmpty || m.artist == '<unknown>' ? 'فنان غير معروف' : m.artist;
    return m.bucket.isEmpty ? 'أخرى' : m.bucket;
  }

  Widget _track(MediaEntry m) {
    final sel = AppState.I.isSelected(m.path);
    final sub = <String>[
      if (m.artist.isNotEmpty && m.artist != '<unknown>') m.artist,
      if (m.duration > 0) fmtMs(m.duration),
      fmtSize(m.size),
    ].join('  •  ');
    return ListTile(
      leading: FileIcon(m.name.isEmpty ? 'a.mp3' : m.name),
      title: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(sub, style: const TextStyle(color: K.sub, fontSize: 12)),
      trailing: SelCheck(sel),
      onTap: () => AppState.I.toggle(_itemOf(m, 'audio')),
    );
  }

  @override
  Widget body(List<MediaEntry> all) {
    final items = filter.apply(all);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Row(
        children: [
          Flexible(
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('المقاطع')),
                ButtonSegment(value: 1, label: Text('الفنانين')),
                ButtonSegment(value: 2, label: Text('المجلدات')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() {
                _mode = s.first;
                _group = null;
              }),
            ),
          ),
        ],
      ),
    );
    if (_mode == 0) {
      return Column(
        children: [
          header,
          Align(alignment: AlignmentDirectional.centerEnd, child: _SelectAll(items, 'audio')),
          Expanded(child: ListView.builder(itemCount: items.length, itemBuilder: (c, i) => _track(items[i]))),
        ],
      );
    }
    final groups = <String, List<MediaEntry>>{};
    for (final m in items) {
      groups.putIfAbsent(_keyOf(m), () => <MediaEntry>[]).add(m);
    }
    final g = _group;
    if (g != null && groups.containsKey(g)) {
      final list = groups[g]!;
      return Column(
        children: [
          header,
          ListTile(
            dense: true,
            leading: const Icon(Icons.arrow_forward_rounded, color: K.cyan),
            title: Text(g, style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: _SelectAll(list, 'audio'),
            onTap: () => setState(() => _group = null),
          ),
          Expanded(child: ListView.builder(itemCount: list.length, itemBuilder: (c, i) => _track(list[i]))),
        ],
      );
    }
    final keys = groups.keys.toList()..sort();
    return Column(
      children: [
        header,
        Expanded(
          child: ListView.builder(
            itemCount: keys.length,
            itemBuilder: (c, i) {
              final k = keys[i];
              return ListTile(
                leading: Avatar(name: k, size: 40, icon: _mode == 1 ? Icons.person_rounded : Icons.folder_rounded),
                title: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${groups[k]!.length} مقطع', style: const TextStyle(color: K.sub, fontSize: 12)),
                trailing: const Icon(Icons.chevron_left_rounded, color: K.sub),
                onTap: () => setState(() => _group = k),
              );
            },
          ),
        ),
      ],
    );
  }
}
