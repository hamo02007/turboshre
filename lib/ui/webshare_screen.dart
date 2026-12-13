import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/webshare.dart';
import 'picker_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// WebShare: share with any device through its browser (no app needed).
class WebShareScreen extends StatefulWidget {
  const WebShareScreen({super.key});
  @override
  State<WebShareScreen> createState() => _WebShareScreenState();
}

class _WebShareScreenState extends State<WebShareScreen> {
  WebShareServer get web => AppState.I.web;
  List<String> _urls = [];
  String? _err;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await web.start();
      final u = await web.urls();
      if (mounted) setState(() => _urls = u);
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    }
  }

  Future<void> _stop() async {
    await web.stop();
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _pick() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PickerScreen(mode: PickMode.collect)));
    await web.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('وضع المتصفح (WebShare)'),
        actions: [
          if (web.running)
            TextButton.icon(
              onPressed: _stop,
              icon: const Icon(Icons.stop_circle_outlined, color: K.danger),
              label: const Text('إيقاف', style: TextStyle(color: K.danger)),
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: web,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Hint(
                  'أي جهاز عليه متصفح (آيفون، كمبيوتر، تابلت…) على نفس الشبكة أو متوصل بنقطة اتصالك '
                  'يقدر يحمّل الملفات اللي اخترتها ويبعتلك ملفات — من غير ما يسطّب أي تطبيق.',
                ),
                if (_err != null) ...[
                  const SizedBox(height: 10),
                  Panel(border: const Color(0x55EF4444), child: Text(_err!, style: const TextStyle(color: K.danger))),
                ],
                if (web.running && _urls.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                      child: QrImageView(data: _urls.first, size: 210, backgroundColor: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final u in _urls)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: SelectableText(u,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(color: K.cyan, fontWeight: FontWeight.w700)),
                            ),
                            IconButton(
                              tooltip: 'نسخ',
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: u));
                                if (context.mounted) snack(context, 'اتنسخ الرابط');
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ] else if (_urls.isEmpty && _err == null) ...[
                  const SizedBox(height: 30),
                  const Center(child: CircularProgressIndicator()),
                ],
                const SectionTitle('الملفات المتاحة للتحميل'),
                Panel(
                  child: Row(
                    children: [
                      const Icon(Icons.folder_shared_outlined, color: K.cyan),
                      const SizedBox(width: 12),
                      Expanded(child: Text('${web.fileCount} ملف متشارك')),
                      GradientButton(label: 'اختيار ملفات', icon: Icons.add_rounded, onPressed: _pick),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      const Expanded(child: Text('السماح للمتصفح إنه يبعتلي ملفات')),
                      Switch(
                        value: web.allowUpload,
                        onChanged: (v) => setState(() => web.allowUpload = v),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('النشاط'),
                if (web.log.isEmpty) const Hint('لسه مفيش نشاط'),
                for (final l in web.log) Hint(l),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
