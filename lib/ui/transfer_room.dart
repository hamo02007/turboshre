import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/session.dart';
import '../core/utils.dart';
import 'picker_screen.dart';
import 'theme.dart';
import 'widgets.dart';

String sessionLabel(Session s) {
  switch (s.state) {
    case SState.connecting:
      return 'بيتصل…';
    case SState.waiting:
      return 'مستني موافقة الجهاز التاني…';
    case SState.active:
      return s.busy ? 'بينقل الملفات' : 'متصل';
    case SState.reconnecting:
      return 'بيرجّع الاتصال…';
    case SState.closed:
      return 'الجلسة اتقفلت';
    case SState.rejected:
      return 'اترفض';
    case SState.failed:
      return 'فشل';
  }
}

Color sessionColor(Session s) {
  switch (s.state) {
    case SState.active:
      return K.ok;
    case SState.closed:
      return K.sub;
    case SState.rejected:
    case SState.failed:
      return K.danger;
    default:
      return K.warn;
  }
}

/// Live transfer room: telemetry, chat-style feed, per-file controls.
class TransferRoom extends StatefulWidget {
  final Session session;
  const TransferRoom({super.key, required this.session});

  @override
  State<TransferRoom> createState() => _TransferRoomState();
}

class _TransferRoomState extends State<TransferRoom> {
  final ScrollController _scroll = ScrollController();
  int _lastFeed = 0;

  Session get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.addListener(_onChange);
  }

  @override
  void dispose() {
    s.removeListener(_onChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() {
    if (s.feed.length != _lastFeed) {
      _lastFeed = s.feed.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: K.card2,
        title: const Text('قطع الاتصال؟'),
        content: const Text('أي ملف لسه بيتنقل هيتلغي (وتقدر تكمّله بعدين لو بعته تاني).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: K.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('قطع'),
          ),
        ],
      ),
    );
    if (ok == true) await s.disconnect();
  }

  Future<void> _sendMore() async {
    AppState.I.clearSelection();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PickerScreen(mode: PickMode.addTo, session: s)),
    );
  }

  Future<void> _sendClip() async {
    final ok = await s.sendClipboard();
    if (!mounted) return;
    snack(context, ok ? 'اتبعت النص المنسوخ' : 'الحافظة فاضية أو الجلسة مش متصلة');
  }

  Future<void> _open(TItem it) async {
    final p = it.path;
    if (p == null) return;
    final err = await openFileExternal(p);
    if (err != null && mounted) snack(context, err);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final app = AppState.I;
        final trusted = app.isTrusted(s.peerId);
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                Avatar(name: s.peerName, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.peerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: sessionColor(s)),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${sessionLabel(s)}${s.tls ? ' • مشفّر 🔒' : ''}',
                            style: const TextStyle(fontSize: 12, color: K.sub),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              if (s.peerId.isNotEmpty && s.state == SState.active)
                IconButton(
                  tooltip: trusted ? 'إزالة من الأجهزة الموثوقة' : 'ثق في الجهاز ده (قبول تلقائي)',
                  icon: Icon(trusted ? Icons.verified_user_rounded : Icons.shield_outlined,
                      color: trusted ? K.ok : K.sub),
                  onPressed: () {
                    if (trusted) {
                      app.untrust(s.peerId);
                    } else {
                      app.trust(s.peerId, s.peerName);
                    }
                    setState(() {});
                  },
                ),
              if (s.isOpen)
                IconButton(
                  tooltip: 'قطع الاتصال',
                  icon: const Icon(Icons.power_settings_new_rounded, color: K.danger),
                  onPressed: _disconnect,
                ),
            ],
          ),
          body: Column(
            children: [
              _Telemetry(session: s),
              if (s.state == SState.reconnecting)
                Container(
                  width: double.infinity,
                  color: const Color(0x33F59E0B),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: const Row(
                    children: [
                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 10),
                      Expanded(child: Text('الاتصال اتقطع — بيحاول يرجع ويكمّل من نفس النقطة…')),
                    ],
                  ),
                ),
              Expanded(
                child: s.state == SState.waiting || s.state == SState.connecting
                    ? _Waiting(session: s)
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                        itemCount: s.feed.length,
                        itemBuilder: (context, i) => _FeedTile(
                          entry: s.feed[i],
                          session: s,
                          onOpen: _open,
                        ),
                      ),
              ),
              if (s.state == SState.active)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: const BoxDecoration(
                      color: K.card,
                      border: Border(top: BorderSide(color: K.line)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GradientButton(label: 'إرسال المزيد', icon: Icons.add_rounded, onPressed: _sendMore),
                        ),
                        const SizedBox(width: 10),
                        IconButton.filledTonal(
                          tooltip: 'إرسال الحافظة',
                          onPressed: _sendClip,
                          icon: const Icon(Icons.content_paste_go_rounded),
                        ),
                      ],
                    ),
                  ),
                )
              else if (!s.isOpen)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: const Padding(padding: EdgeInsets.all(12), child: Text('رجوع')),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Waiting extends StatelessWidget {
  final Session session;
  const _Waiting({required this.session});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Radar(size: 200, child: Avatar(name: session.peerName, size: 56)),
          const SizedBox(height: 18),
          Text(sessionLabel(session), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Hint('لو الجهاز التاني سألك، دوس "قبول" عنده.', align: TextAlign.center),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: session.disconnect, child: const Text('إلغاء')),
        ],
      ),
    );
  }
}

class _Telemetry extends StatelessWidget {
  final Session session;
  const _Telemetry({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final total = s.totalBytes;
    final done = s.doneBytes;
    final p = total > 0 ? done / total : 0.0;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: K.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: K.line),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('السرعة الحالية', style: TextStyle(color: K.sub, fontSize: 12)),
                    const SizedBox(height: 2),
                    ShaderMask(
                      shaderCallback: (r) => K.grad.createShader(r),
                      child: Text(
                        fmtSpeed(s.speed),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('↑ ${fmtSpeed(s.upSpeed)}', textDirection: TextDirection.ltr, style: const TextStyle(color: K.sub, fontSize: 12)),
                  Text('↓ ${fmtSpeed(s.downSpeed)}',
                      textDirection: TextDirection.ltr, style: const TextStyle(color: K.sub, fontSize: 12)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Sparkline(s.samples, height: 42),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: total > 0 ? p : 0,
              minHeight: 8,
              backgroundColor: K.line,
              color: K.cyan,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('${fmtSize(done)} / ${fmtSize(total)}', style: const TextStyle(fontSize: 12.5)),
              const Spacer(),
              Text(
                s.busy ? 'المتبقي: ${fmtDuration(s.eta)}' : '${(p * 100).toStringAsFixed(0)}%',
                style: const TextStyle(color: K.sub, fontSize: 12.5),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeedTile extends StatelessWidget {
  final FeedEntry entry;
  final Session session;
  final Future<void> Function(TItem it) onOpen;
  const _FeedTile({required this.entry, required this.session, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    if (e.kind == 'info') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: K.card2, borderRadius: BorderRadius.circular(20)),
            child: Text(e.text ?? '', style: const TextStyle(color: K.sub, fontSize: 12)),
          ),
        ),
      );
    }
    // Outgoing on the start side, incoming on the end side (chat style).
    final mine = !e.incoming;
    final bubble = e.kind == 'clip' ? _clip(context, e) : _file(context, e.item!);
    return Align(
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: bubble),
      ),
    );
  }

  Widget _clip(BuildContext context, FeedEntry e) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: e.incoming ? K.card2 : K.blueSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: K.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.content_paste_rounded, size: 18, color: K.cyan),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(e.text ?? '', style: const TextStyle(height: 1.5))),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'نسخ',
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: e.text ?? ''));
              if (context.mounted) snack(context, 'اتنسخ');
            },
          ),
        ],
      ),
    );
  }

  Widget _file(BuildContext context, TItem it) {
    String status = '';
    Color sc = K.sub;
    switch (it.state) {
      case FState.waiting:
        status = 'في الانتظار';
        break;
      case FState.queued:
        status = 'في الطابور';
        break;
      case FState.running:
        status = '${(it.progress * 100).toStringAsFixed(0)}%  •  ${fmtSpeed(it.speed)}';
        sc = K.cyan;
        break;
      case FState.done:
        status = it.incoming ? 'وصل ✓' : 'اتبعت ✓';
        sc = K.ok;
        break;
      case FState.failed:
        status = it.error ?? 'فشل';
        sc = K.danger;
        break;
      case FState.cancelled:
        status = it.error ?? 'اتلغى';
        sc = K.danger;
        break;
    }
    if (it.state == FState.done && it.verify == VState.mismatch) {
      status = it.error ?? 'تالف';
      sc = K.danger;
    }
    final ext = extOf(it.name);
    final canOpen = it.state == FState.done && it.path != null && (it.incoming || !Platform.isAndroid);
    final installable = ext == 'apk' || ext == 'exe' || ext == 'msi';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: it.incoming ? K.card2 : K.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: it.incoming ? K.line : const Color(0x333B82F6)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              FileIcon(it.name, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(it.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(fmtSize(it.size), style: const TextStyle(color: K.sub, fontSize: 11.5)),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(status,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: sc, fontSize: 11.5)),
                        ),
                        if (it.verify != VState.none) ...[
                          const SizedBox(width: 6),
                          _VerifyBadge(it.verify),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (it.active)
                IconButton(
                  tooltip: 'إلغاء الملف ده',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, color: K.sub),
                  onPressed: () => session.cancelItem(it),
                )
              else if (canOpen)
                TextButton(
                  onPressed: () => onOpen(it),
                  child: Text(installable && it.incoming ? 'تثبيت' : 'فتح'),
                ),
            ],
          ),
          if (it.active) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: it.state == FState.running || it.done > 0 ? it.progress : null,
                minHeight: 5,
                backgroundColor: K.line,
                color: it.incoming ? K.cyan : K.blue,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VerifyBadge extends StatelessWidget {
  final VState v;
  const _VerifyBadge(this.v);

  @override
  Widget build(BuildContext context) {
    switch (v) {
      case VState.ok:
        return const Tooltip(
          message: 'SHA-256 متطابق — الملف سليم 100%',
          child: Icon(Icons.verified_rounded, size: 15, color: K.ok),
        );
      case VState.mismatch:
        return const Tooltip(message: 'البصمة مش متطابقة', child: Icon(Icons.gpp_bad_rounded, size: 15, color: K.danger));
      case VState.pending:
        return const Tooltip(
          message: 'بيتحقق من سلامة الملف…',
          child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6)),
        );
      case VState.none:
        return const SizedBox.shrink();
    }
  }
}
