import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'native.dart';
import 'utils.dart';

const int kTransferPort = 48620;
const int kDiscoveryPort = 48621;
const String kMagic = 'TURBOSHARE1';

/*  Wire protocol (one TCP connection per transfer):
 *  sender  -> [u32 headerLen][header JSON {m, from, os, files:[{n,s}]}]
 *  receiver-> [1 byte] 1 = accept, 0 = reject
 *  sender  -> raw bytes of every file back-to-back (sizes known from header)
 *  receiver-> [1 byte] 2 = all saved
 */

class TFile {
  final String name; // relative path using '/'
  final int size;
  String? savedPath;
  TFile(this.name, this.size);
}

enum TState { connecting, waiting, running, done, rejected, failed, cancelled }

class TransferTask extends ChangeNotifier {
  final bool incoming;
  final String peer;
  final List<TFile> files;
  final int total;

  int done = 0;
  int index = 0;
  double speed = 0;
  TState state = TState.connecting;
  String? error;
  String? saveDir;
  DateTime? _runStart;
  DateTime? finished;

  Socket? _socket;
  Timer? _tick;
  int _lastBytes = 0;
  DateTime _lastT = DateTime.now();

  TransferTask({required this.incoming, required this.peer, required this.files})
      : total = files.fold<int>(0, (a, f) => a + f.size);

  bool get active => state.index < TState.done.index;

  double get progress {
    if (state == TState.done) return 1;
    if (total == 0) return 0;
    final v = done / total;
    return v < 0 ? 0.0 : (v > 1 ? 1.0 : v);
  }

  Duration? get eta => speed > 1 ? Duration(seconds: ((total - done) / speed).round()) : null;

  double get avgSpeed {
    final s = _runStart;
    if (s == null) return 0;
    final end = finished ?? DateTime.now();
    final secs = end.difference(s).inMilliseconds / 1000;
    return secs > 0 ? done / secs : 0;
  }

  void _set(TState s, {String? err}) {
    state = s;
    if (err != null) error = err;
    if (s == TState.running) _runStart ??= DateTime.now();
    if (!active) {
      finished = DateTime.now();
      _tick?.cancel();
      _tick = null;
    }
    notifyListeners();
  }

  void _startTick() {
    _lastT = DateTime.now();
    _lastBytes = done;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = DateTime.now();
      final dt = now.difference(_lastT).inMicroseconds / 1e6;
      if (dt > 0) {
        final inst = (done - _lastBytes) / dt;
        speed = speed == 0 ? inst : speed * 0.65 + inst * 0.35;
      }
      _lastT = now;
      _lastBytes = done;
      notifyListeners();
    });
  }

  void cancel() {
    if (!active) return;
    _set(TState.cancelled);
    try {
      _socket?.destroy();
    } catch (_) {}
  }
}

/// Buffered reader on top of a socket with back-pressure.
class _SocketReader {
  final StreamIterator<Uint8List> _it;
  Uint8List _buf = Uint8List(0);
  int _off = 0;

  _SocketReader(Stream<Uint8List> s) : _it = StreamIterator<Uint8List>(s);

  Future<bool> _fill() async {
    while (_off >= _buf.length) {
      if (!await _it.moveNext()) return false;
      _buf = _it.current;
      _off = 0;
    }
    return true;
  }

  Future<Uint8List> readExact(int n) async {
    final out = Uint8List(n);
    var got = 0;
    while (got < n) {
      if (!await _fill()) throw 'انقطع الاتصال بالجهاز التاني';
      final take = min(n - got, _buf.length - _off);
      out.setRange(got, got + take, _buf, _off);
      _off += take;
      got += take;
    }
    return out;
  }

  /// Up to [max] bytes, or null when the connection closed.
  Future<Uint8List?> readChunk(int max) async {
    if (!await _fill()) return null;
    final take = min(max, _buf.length - _off);
    final c = Uint8List.sublistView(_buf, _off, _off + take);
    _off += take;
    return c;
  }
}

Uint8List _u32(int v) {
  final b = Uint8List(4);
  ByteData.sublistView(b).setUint32(0, v);
  return b;
}

class OutgoingFile {
  final String path;
  final String rel;
  final int size;
  OutgoingFile(this.path, this.rel, this.size);
}

/// Turns the selection (files, folders, apps) into a flat list of files.
Future<List<OutgoingFile>> expandItems(List<ShareItem> items) async {
  final out = <OutgoingFile>[];
  for (final it in items) {
    try {
      if (it.isDir) {
        final root = it.path;
        final stream = Directory(root).list(recursive: true, followLinks: false).handleError((_) {});
        await for (final e in stream) {
          if (e is! File) continue;
          try {
            final len = await e.length();
            var rel = e.path.substring(root.length).replaceAll('\\', '/');
            while (rel.startsWith('/')) {
              rel = rel.substring(1);
            }
            out.add(OutgoingFile(e.path, '${it.name}/$rel', len));
          } catch (_) {}
        }
      } else {
        out.add(OutgoingFile(it.path, it.name, await File(it.path).length()));
      }
    } catch (_) {}
  }
  return out;
}

class Sender {
  static Future<void> send({
    required TransferTask task,
    required List<String> ips,
    required int port,
    required List<OutgoingFile> files,
    required String myName,
  }) async {
    Socket? socket;
    try {
      for (final ip in ips) {
        try {
          socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));
          break;
        } catch (_) {}
      }
      if (socket == null) {
        throw 'مش قادر أوصل للجهاز التاني. اتأكد إنه فاتح "استقبال" وإنكم على نفس الشبكة.';
      }
      final s = socket;
      task._socket = s;
      if (!task.active) {
        s.destroy();
        return;
      }
      final reader = _SocketReader(s);
      final header = utf8.encode(jsonEncode({
        'm': kMagic,
        'from': myName,
        'os': Platform.operatingSystem,
        'files': [
          for (final f in files) {'n': f.rel, 's': f.size}
        ],
      }));
      s.add(_u32(header.length));
      s.add(header);
      await s.flush();
      task._set(TState.waiting);

      final resp = await reader.readExact(1).timeout(const Duration(seconds: 90));
      if (resp[0] != 1) {
        task._set(TState.rejected, err: 'الجهاز التاني رفض الاستلام');
        s.destroy();
        return;
      }

      task._set(TState.running);
      task._startTick();
      await Native.keepAwake(true);

      for (var i = 0; i < files.length; i++) {
        if (!task.active) throw 'cancel';
        task.index = i;
        final f = files[i];
        var sent = 0;
        if (f.size > 0) {
          await s.addStream(File(f.path).openRead(0, f.size).map((c) {
            if (!task.active) throw 'cancel';
            sent += c.length;
            task.done += c.length;
            return c;
          }));
        }
        // File shrank while sending: pad so the receiver stays in sync.
        var missing = f.size - sent;
        while (missing > 0) {
          final n = min(missing, 1 << 20);
          s.add(Uint8List(n));
          task.done += n;
          missing -= n;
        }
      }
      await s.flush();
      final ack = await reader.readExact(1).timeout(const Duration(seconds: 120));
      if (ack[0] == 2) {
        task._set(TState.done);
      } else {
        task._set(TState.failed, err: 'الجهاز التاني ما أكّدش الاستلام');
      }
      s.destroy();
    } catch (e) {
      try {
        socket?.destroy();
      } catch (_) {}
      if (task.state != TState.cancelled) task._set(TState.failed, err: errMsg(e));
    } finally {
      await Native.keepAwake(false);
    }
  }
}

class IncomingOffer {
  final String from;
  final String os;
  final List<TFile> files;
  IncomingOffer(this.from, this.os, this.files);
  int get total => files.fold<int>(0, (a, f) => a + f.size);
}

class ReceiverServer {
  ServerSocket? _server;
  Future<bool> Function(IncomingOffer offer)? onOffer;
  void Function(TransferTask task)? onTask;
  Future<String> Function() resolveDir = () async => resolveReceiveDir();

  bool get running => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    final srv = await ServerSocket.bind(InternetAddress.anyIPv4, kTransferPort);
    _server = srv;
    srv.listen((s) {
      _handle(s);
    }, onError: (_) {});
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    try {
      await s?.close();
    } catch (_) {}
  }

  Future<void> _handle(Socket s) async {
    final reader = _SocketReader(s);
    TransferTask? task;
    String? currentPath;
    try {
      final lenB = await reader.readExact(4).timeout(const Duration(seconds: 10));
      final len = ByteData.sublistView(lenB).getUint32(0);
      if (len == 0 || len > 64 * 1024 * 1024) throw 'بيانات غير صالحة';
      final j = jsonDecode(utf8.decode(await reader.readExact(len))) as Map<String, dynamic>;
      if (j['m'] != kMagic) throw 'بروتوكول غير معروف';
      final files = (j['files'] as List).map((e) {
        final f = e as Map;
        return TFile(f['n'].toString(), (f['s'] as num).toInt());
      }).toList();
      final offer = IncomingOffer(
        (j['from'] ?? 'جهاز').toString(),
        (j['os'] ?? '').toString(),
        files,
      );

      final cb = onOffer;
      final ok = cb == null ? true : await cb(offer);
      if (!ok) {
        s.add([0]);
        await s.flush();
        await Future.delayed(const Duration(milliseconds: 200));
        s.destroy();
        return;
      }

      final dir = await resolveDir();
      final t = TransferTask(incoming: true, peer: offer.from, files: files);
      t.saveDir = dir;
      t._socket = s;
      task = t;
      onTask?.call(t);

      s.add([1]);
      await s.flush();
      t._set(TState.running);
      t._startTick();
      await Native.keepAwake(true);

      final sep = Platform.pathSeparator;
      for (var i = 0; i < files.length; i++) {
        t.index = i;
        final tf = files[i];
        final path = uniquePath('$dir$sep${safeRel(tf.name)}');
        currentPath = path;
        await File(path).parent.create(recursive: true);
        final raf = await File(path).open(mode: FileMode.write);
        try {
          var remaining = tf.size;
          final bb = BytesBuilder(copy: false);
          while (remaining > 0) {
            final c = await reader.readChunk(remaining);
            if (c == null) throw 'انقطع الاتصال بالجهاز التاني';
            bb.add(c);
            remaining -= c.length;
            t.done += c.length;
            if (bb.length >= (1 << 20)) await raf.writeFrom(bb.takeBytes());
          }
          if (bb.length > 0) await raf.writeFrom(bb.takeBytes());
        } finally {
          await raf.close();
        }
        tf.savedPath = path;
        currentPath = null;
        if (Platform.isAndroid) Native.scanFile(path);
      }

      s.add([2]);
      await s.flush();
      t._set(TState.done);
      await Future.delayed(const Duration(milliseconds: 300));
      s.destroy();
    } catch (e) {
      try {
        s.destroy();
      } catch (_) {}
      final cp = currentPath;
      if (cp != null) {
        try {
          await File(cp).delete();
        } catch (_) {}
      }
      final t = task;
      if (t != null && t.state != TState.cancelled) t._set(TState.failed, err: errMsg(e));
    } finally {
      if (task != null) await Native.keepAwake(false);
    }
  }
}
