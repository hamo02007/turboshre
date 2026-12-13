import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/native.dart';
import '../core/utils.dart';
import 'file_browser.dart';
import 'peer_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class SendScreen extends StatelessWidget {
  const SendScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final android = Platform.isAndroid;
    final scaffold = Scaffold(
      appBar: AppBar(
        title: const Text('اختار اللي هتبعته'),
        bottom: android
            ? const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: K.gold,
                labelColor: K.gold,
                unselectedLabelColor: K.sub,
                dividerColor: Colors.transparent,
                tabs: [
                  Tab(icon: Icon(Icons.apps_rounded), text: 'التطبيقات'),
                  Tab(icon: Icon(Icons.photo_library_outlined), text: 'الصور'),
                  Tab(icon: Icon(Icons.video_library_outlined), text: 'الفيديو'),
                  Tab(icon: Icon(Icons.library_music_outlined), text: 'الصوت'),
                  Tab(icon: Icon(Icons.folder_outlined), text: 'الملفات'),
                ],
              )
            : null,
      ),
      body: android
          ? const TabBarView(
              children: [
                AppsTab(),
                MediaTab(type: 'image'),
                MediaTab(type: 'video'),
                MediaTab(type: 'audio'),
                FileBrowser(),
              ],
            )
          : const FileBrowser(),
      bottomNavigationBar: const SelectionBar(),
    );
    return android ? DefaultTabController(length: 5, child: scaffold) : scaffold;
  }
}

class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final st = AppState.I;
        final n = st.selected.length;
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: n == 0
              ? const SizedBox(width: double.infinity)
              : SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    child: Panel(
                      color: K.card2,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => const PeerScreen())),
                            icon: const Icon(Icons.send_rounded, size: 18),
                            label: const Text('إرسال'),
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

// ---------------------------------------------------------------- Apps
class AppsTab extends StatefulWidget {
  const AppsTab({super.key});
  @override
  State<AppsTab> createState() => _AppsTabState();
}

class _AppsTabState extends State<AppsTab> with AutomaticKeepAliveClientMixin {
  late final Future<List<Map<String, dynamic>>> _f = Native.listApps();

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _f,
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final apps = snap.data!;
        if (apps.isEmpty) return const Center(child: Hint('مفيش تطبيقات ظاهرة'));
        return ListenableBuilder(
          listenable: AppState.I,
          builder: (context, _) => ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: apps.length,
            itemBuilder: (context, i) {
              final a = apps[i];
              final path = a['path'] as String;
              final name = (a['name'] ?? 'app').toString();
              final size = (a['size'] as num?)?.toInt() ?? 0;
              final icon = a['icon'] as Uint8List?;
              final sel = AppState.I.isSelected(path);
              return ListTile(
                leading: icon != null
                    ? Image.memory(icon, width: 40, height: 40, gaplessPlayback: true)
                    : const Icon(Icons.android, color: K.gold, size: 36),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  (a['splits'] as num? ?? 0) > 0 ? '${fmtSize(size)} • تطبيق مقسّم' : fmtSize(size),
                  style: const TextStyle(color: K.sub, fontSize: 12),
                ),
                trailing: SelCheck(sel),
                onTap: () => AppState.I.toggle(
                  ShareItem(path: path, name: '${safeName(name)}.apk', size: size, kind: 'app'),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Media
class MediaTab extends StatefulWidget {
  final String type; // image | video | audio
  const MediaTab({super.key, required this.type});
  @override
  State<MediaTab> createState() => _MediaTabState();
}

class _MediaTabState extends State<MediaTab> with AutomaticKeepAliveClientMixin {
  late Future<List<Map<String, dynamic>>> _f = _load();
  final Map<String, Future<Uint8List?>> _thumbs = {};

  @override
  bool get wantKeepAlive => true;

  Future<List<Map<String, dynamic>>> _load() async {
    await Native.requestPerms('media');
    return Native.queryMedia(widget.type);
  }

  void _toggle(Map<String, dynamic> m) {
    final path = m['path'] as String;
    AppState.I.toggle(ShareItem(
      path: path,
      name: (m['name'] ?? baseName(path)).toString(),
      size: (m['size'] as num?)?.toInt() ?? 0,
      kind: widget.type,
    ));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _f,
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final items = snap.data!;
        if (items.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Hint('مفيش حاجة ظاهرة هنا — ممكن محتاج تسمح بالوصول.'),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => setState(() => _f = _load()),
                  child: const Text('السماح وإعادة التحميل'),
                ),
              ],
            ),
          );
        }
        return ListenableBuilder(
          listenable: AppState.I,
          builder: (context, _) {
            if (widget.type == 'audio') {
              return ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final m = items[i];
                  final path = m['path'] as String;
                  return ListTile(
                    leading: const Icon(Icons.music_note_outlined, color: K.gold),
                    title: Text((m['name'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(fmtSize((m['size'] as num?) ?? 0),
                        style: const TextStyle(color: K.sub, fontSize: 12)),
                    trailing: SelCheck(AppState.I.isSelected(path)),
                    onTap: () => _toggle(m),
                  );
                },
              );
            }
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
                final path = m['path'] as String;
                final sel = AppState.I.isSelected(path);
                return GestureDetector(
                  onTap: () => _toggle(m),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.type == 'image' ? _imageThumb(path) : _videoThumb(path),
                        if (widget.type == 'video')
                          const Center(child: Icon(Icons.play_circle_outline, color: Colors.white70, size: 30)),
                        if (sel) Container(color: const Color(0x66000000)),
                        Positioned(top: 6, left: 6, child: SelCheck(sel)),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _imageThumb(String path) => Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 260,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => Container(
          color: K.card2,
          child: const Icon(Icons.image_outlined, color: K.sub),
        ),
      );

  Widget _videoThumb(String path) {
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
}
