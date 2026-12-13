import 'dart:async';
import 'dart:io';

import 'constants.dart';
import 'prefs.dart';
import 'protocol.dart';
import 'session.dart';
import 'tls.dart';
import 'utils.dart';

class AskResult {
  final bool ok;
  final bool trust;
  const AskResult(this.ok, this.trust);
}

/// Always-on listener (plain TCP + TLS). Accepts control and data sockets
/// and turns accepted hellos into [Session]s.
class ReceiverServer {
  ServerSocket? _plain;
  SecureServerSocket? _secure;
  String? error;

  /// Token shown inside the QR code / BLE payload. A hello carrying it is
  /// accepted without asking (the user physically scanned the code).
  String pairToken = randomHex(6);

  Future<AskResult> Function(Map<String, dynamic> hello)? onAsk;
  void Function(Session s)? onSession;
  Session? Function(String sid)? findSession;
  void Function(String id, String name)? onTrust;

  bool get running => _plain != null;

  Future<void> start() async {
    error = null;
    if (_plain == null) {
      try {
        final s = await ServerSocket.bind(InternetAddress.anyIPv4, kPort);
        _plain = s;
        s.listen(_handle, onError: (_) {});
      } catch (e) {
        error = 'مش قادر أفتح منفذ الاستقبال $kPort — ممكن تكون في نسخة تانية من التطبيق شغالة.';
      }
    }
    if (_secure == null) {
      try {
        final s = await SecureServerSocket.bind(InternetAddress.anyIPv4, kTlsPort, TurboTls.serverContext());
        _secure = s;
        s.listen(_handle, onError: (_) {});
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    try {
      await _plain?.close();
    } catch (_) {}
    try {
      await _secure?.close();
    } catch (_) {}
    _plain = null;
    _secure = null;
  }

  Future<void> _reject(Socket so, String reason) async {
    try {
      writeFrame(so, {'t': 'welcome', 'ok': false, 'reason': reason});
      await so.flush();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } catch (_) {}
    try {
      so.destroy();
    } catch (_) {}
  }

  Future<void> _handle(Socket so) async {
    final r = SocketReader(so);
    try {
      final m = await r.readFrame().timeout(const Duration(seconds: 15));
      final t = m['t'];
      if (t == 'data') {
        final s = findSession?.call((m['sid'] ?? '').toString());
        if (s == null || !s.canAcceptData) {
          so.destroy();
          return;
        }
        noDelay(so);
        s.addData(so, r);
        return;
      }
      if (t != 'hello' || m['m'] != kMagic) {
        so.destroy();
        return;
      }
      noDelay(so);
      final peerId = (m['id'] ?? '').toString();
      final resume = (m['resume'] ?? '').toString();
      if (resume.isNotEmpty) {
        final s = findSession?.call(resume);
        if (s != null && s.peerId == peerId && s.canResume) {
          s.reattach(so, r);
        } else {
          await _reject(so, 'الجلسة انتهت');
        }
        return;
      }
      var ok = false;
      var trust = false;
      final token = (m['k'] ?? '').toString();
      if (Cfg.autoAcceptAll || (token.isNotEmpty && token == pairToken) || Cfg.trusted.containsKey(peerId)) {
        ok = true;
      } else {
        final ask = onAsk;
        if (ask != null) {
          final res = await ask(m).timeout(const Duration(seconds: 90), onTimeout: () => const AskResult(false, false));
          ok = res.ok;
          trust = res.trust;
        }
      }
      if (!ok) {
        await _reject(so, 'الجهاز التاني رفض الاتصال');
        return;
      }
      final req = (m['streams'] as num?)?.toInt() ?? 4;
      final streams = req < 1 ? 1 : (req > 8 ? 8 : req);
      final s = Session.fromServer(ctrl: so, reader: r, hello: m, streams: streams, tls: so is SecureSocket);
      if (trust) onTrust?.call(peerId, (m['n'] ?? 'جهاز').toString());
      onSession?.call(s);
    } catch (_) {
      try {
        so.destroy();
      } catch (_) {}
    }
  }
}
