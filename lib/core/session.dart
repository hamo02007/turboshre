import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'constants.dart';
import 'hashing.dart';
import 'models.dart';
import 'native.dart';
import 'partials.dart';
import 'prefs.dart';
import 'protocol.dart';
import 'tls.dart';
import 'utils.dart';

/*
 * A Session is a live, two-way "transfer room" between two devices.
 *
 *  - 1 control socket (JSON frames): hello / welcome / offer / accept / ok /
 *    hash / verify / cancel / clip / sync_req / sync_need / ping / bye
 *  - N data sockets (default 4) working in parallel. Every file is split
 *    into 4 MB chunks; each socket takes the next chunk from the queue, so
 *    big files travel over all sockets at once (parallel chunking) and many
 *    small files go side by side.
 *  - Either side can send files at any time ("send more").
 *  - Resume: the receiver keeps track of finished chunks (also on disk), so
 *    after a short disconnect the client reconnects automatically and only
 *    the missing chunks are sent again.
 *  - SHA-256 verification after each file (optional).
 */

enum SState { connecting, waiting, active, reconnecting, closed, rejected, failed }

enum FState { waiting, queued, running, done, failed, cancelled }

enum VState { none, pending, ok, mismatch }

class _Lock {
  Future<void> _last = Future<void>.value();

  Future<T> run<T>(Future<T> Function() f) {
    final prev = _last;
    final c = Completer<void>();
    _last = c.future;
    return prev.then((_) => f()).whenComplete(() => c.complete());
  }
}

class TItem {
  final String id;
  final bool incoming;
  final String name; // relative path, '/' separated
  final int size;
  final int mtime;
  final String? syncFolder;

  String? path; // outgoing: source file. incoming: saved file
  int done = 0;
  FState state = FState.waiting;
  VState verify = VState.none;
  String? error;
  double speed = 0;
  int _lastDone = 0;

  bool offered = false;
  bool hashSent = false;
  bool finishing = false;
  bool expectHash = false;
  String? ownHash;
  String? remoteHash;

  // incoming only
  RandomAccessFile? raf;
  String? partPath;
  String? destPath;
  final Set<int> doneChunks = <int>{};
  final _Lock lock = _Lock();

  TItem({
    required this.id,
    required this.incoming,
    required this.name,
    required this.size,
    this.mtime = 0,
    this.syncFolder,
  });

  int get chunks => size <= 0 ? 0 : (size + kChunkSize - 1) ~/ kChunkSize;

  int chunkLen(int i) => min(kChunkSize, size - i * kChunkSize);

  bool get active => state == FState.waiting || state == FState.queued || state == FState.running;

  double get progress {
    if (state == FState.done) return 1;
    if (size <= 0) return 0;
    final v = done / size;
    return v < 0 ? 0.0 : (v > 1 ? 1.0 : v);
  }

  String get displayName => baseName(name);

  int get doneChunkBytes {
    var b = 0;
    for (final c in doneChunks) {
      if (c < chunks) b += chunkLen(c);
    }
    return b;
  }
}

class FeedEntry {
  final String kind; // file | clip | info
  final bool incoming;
  final TItem? item;
  final String? text;
  final DateTime time = DateTime.now();

  FeedEntry.file(TItem this.item, {required this.incoming})
      : kind = 'file',
        text = null;
  FeedEntry.clip(String this.text, {required this.incoming})
      : kind = 'clip',
        item = null;
  FeedEntry.info(String this.text)
      : kind = 'info',
        incoming = false,
        item = null;
}

class _Job {
  final TItem item;
  final int index;
  final int offset;
  final int len;
  _Job(this.item, this.index, this.offset, this.len);
}

class _DataConn {
  final Socket socket;
  final SocketReader reader;
  final int epoch;
  bool alive = true;
  _DataConn(this.socket, this.reader, this.epoch);
}

class _SyncJob {
  final String folder;
  final List<OutgoingFile> files;
  final Completer<int> done = Completer<int>();
  _SyncJob(this.folder, this.files);
}

/// Expands the selection (files, folders, apps) into a flat list of files.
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
            final st = await e.stat();
            var rel = e.path.substring(root.length).replaceAll('\\', '/');
            while (rel.startsWith('/')) {
              rel = rel.substring(1);
            }
            if (rel.endsWith('.tspart')) continue;
            out.add(OutgoingFile(e.path, '${it.name}/$rel', st.size, st.modified.millisecondsSinceEpoch));
          } catch (_) {}
        }
      } else {
        final st = await File(it.path).stat();
        if (st.type == FileSystemEntityType.notFound) continue;
        out.add(OutgoingFile(it.path, it.name, st.size, st.modified.millisecondsSinceEpoch));
      }
    } catch (_) {}
  }
  return out;
}

class Session extends ChangeNotifier {
  Session._({
    required this.isClient,
    required this.sid,
    required this.peerId,
    required this.peerName,
    required this.peerOs,
  });

  final bool isClient;
  String sid;
  String peerId;
  String peerName;
  String peerOs;

  // client connection parameters
  List<String> _ips = const [];
  String? _ip;
  int _port = kPort;
  int _tlsPort = kTlsPort;
  bool tls = false;
  String _token = '';
  int streams = 4;

  SState state = SState.connecting;
  String? error;
  final DateTime started = DateTime.now();

  Socket? _ctrl;
  SocketReader? _ctrlReader;
  final List<_DataConn> _conns = [];
  int _epoch = 0;

  final List<FeedEntry> feed = [];
  final Map<String, TItem> outgoing = {};
  final Map<String, TItem> incoming = {};
  final ListQueue<_Job> _queue = ListQueue<_Job>();
  final List<Completer<_Job?>> _waiters = [];
  final List<TItem> _hashQueue = [];
  bool _hashing = false;
  final Map<String, _SyncJob> _syncJobs = {};

  int sentBytes = 0;
  int recvBytes = 0;
  double upSpeed = 0;
  double downSpeed = 0;
  final List<double> samples = [];
  Timer? _tick;
  int _lastSent = 0;
  int _lastRecv = 0;
  DateTime _lastT = DateTime.now();
  DateTime _lastRx = DateTime.now();
  DateTime _lastPing = DateTime.now();
  Timer? _graceTimer;

  /// Called whenever an item reaches a final state (done / failed / cancelled)
  /// or its verification result changes.
  void Function(Session s, TItem it)? onItemUpdate;
  void Function(Session s, String text)? onClip;

  // ------------------------------------------------------------------ getters
  bool get isOpen =>
      state == SState.connecting || state == SState.waiting || state == SState.active || state == SState.reconnecting;

  bool get canAcceptData => state == SState.active;

  bool get canResume => state == SState.active || state == SState.reconnecting;

  Iterable<TItem> get allItems sync* {
    yield* outgoing.values;
    yield* incoming.values;
  }

  bool get busy => allItems.any((i) => i.active);

  int get totalBytes {
    var t = 0;
    for (final i in allItems) {
      if (i.state != FState.cancelled) t += i.size;
    }
    return t;
  }

  int get doneBytes {
    var t = 0;
    for (final i in allItems) {
      if (i.state == FState.cancelled) continue;
      t += i.state == FState.done ? i.size : min(i.done, i.size);
    }
    return t;
  }

  int get remainingBytes {
    var t = 0;
    for (final i in allItems) {
      if (i.active) t += max(0, i.size - i.done);
    }
    return t;
  }

  double get speed => upSpeed + downSpeed;

  Duration? get eta {
    final s = speed;
    if (s < 1) return null;
    return Duration(seconds: (remainingBytes / s).round());
  }

  // ------------------------------------------------------------------ creation
  /// Client side: connect to a receiver.
  static Session connect({
    required String name,
    required List<String> ips,
    int port = kPort,
    int tlsPort = kTlsPort,
    String peerId = '',
    String token = '',
  }) {
    final s = Session._(isClient: true, sid: '', peerId: peerId, peerName: name, peerOs: '');
    s._ips = ips;
    s._port = port;
    s._tlsPort = tlsPort;
    s.tls = Cfg.encrypt;
    s._token = token;
    s.streams = Cfg.streams;
    s._info('بيتصل بـ $name…');
    s._startTick();
    s._clientRun(resume: false);
    return s;
  }

  /// Server side: a hello was accepted.
  static Session fromServer({
    required Socket ctrl,
    required SocketReader reader,
    required Map<String, dynamic> hello,
    required int streams,
    required bool tls,
  }) {
    final s = Session._(
      isClient: false,
      sid: randomHex(12),
      peerId: (hello['id'] ?? '').toString(),
      peerName: (hello['n'] ?? 'جهاز').toString(),
      peerOs: (hello['os'] ?? '').toString(),
    );
    s.streams = streams;
    s.tls = tls;
    s._startTick();
    s._sendWelcome(ctrl);
    s._attachCtrl(ctrl, reader);
    return s;
  }

  void _sendWelcome(Socket so) {
    writeFrame(so, {
      't': 'welcome',
      'ok': true,
      'sid': sid,
      'id': Cfg.id,
      'n': Cfg.name,
      'os': Platform.operatingSystem,
      'streams': streams,
    });
  }

  /// Server side: the same client came back after a disconnect.
  void reattach(Socket ctrl, SocketReader reader) {
    if (state != SState.reconnecting) _markDropped();
    _sendWelcome(ctrl);
    _attachCtrl(ctrl, reader);
  }

  Future<Socket> _open(String ip) async {
    final Socket so;
    if (tls) {
      so = await SecureSocket.connect(
        ip,
        _tlsPort,
        timeout: const Duration(seconds: 5),
        onBadCertificate: TurboTls.accept,
      );
    } else {
      so = await Socket.connect(ip, _port, timeout: const Duration(seconds: 4));
    }
    return so;
  }

  Future<void> _clientRun({required bool resume}) async {
    try {
      Socket? so;
      final order = <String>[];
      final last = _ip;
      if (last != null) order.add(last);
      for (final ip in _ips) {
        if (!order.contains(ip)) order.add(ip);
      }
      for (final ip in order) {
        try {
          so = await _open(ip);
          _ip = ip;
          break;
        } catch (e) {
          if (e is HandshakeException || e is TlsException) rethrow;
        }
      }
      if (so == null) {
        throw 'مش قادر أوصل للجهاز التاني. اتأكد إنه فاتح "استقبال" وإنكم على نفس الشبكة أو نقطة الاتصال.';
      }
      noDelay(so);
      final reader = SocketReader(so);
      writeFrame(so, {
        't': 'hello',
        'm': kMagic,
        'v': kProtocolVersion,
        'id': Cfg.id,
        'n': Cfg.name,
        'os': Platform.operatingSystem,
        'k': _token,
        'streams': streams,
        if (resume) 'resume': sid,
      });
      await so.flush();
      if (!resume) {
        state = SState.waiting;
        notifyListeners();
      }
      final w = await reader.readFrame().timeout(Duration(seconds: resume ? 15 : 120));
      if (w['t'] != 'welcome') throw 'رد غير متوقع من الجهاز التاني';
      if (w['ok'] != true) {
        so.destroy();
        final reason = (w['reason'] ?? 'الجهاز التاني رفض الاتصال').toString();
        if (resume) {
          _fail(reason);
          return;
        }
        state = SState.rejected;
        error = reason;
        _info(reason);
        _stopTick();
        notifyListeners();
        return;
      }
      sid = (w['sid'] ?? '').toString();
      peerId = (w['id'] ?? peerId).toString();
      peerName = (w['n'] ?? peerName).toString();
      peerOs = (w['os'] ?? '').toString();
      final st = (w['streams'] as num?)?.toInt() ?? streams;
      streams = st < 1 ? 1 : (st > 8 ? 8 : st);
      _attachCtrl(so, reader);
      final ep = _epoch;
      try {
        for (var i = 0; i < streams; i++) {
          final d = await _open(_ip!);
          if (ep != _epoch) {
            d.destroy();
            return;
          }
          noDelay(d);
          writeFrame(d, {'t': 'data', 'sid': sid});
          await d.flush();
          addData(d, SocketReader(d));
        }
      } catch (e) {
        if (_conns.isEmpty && ep == _epoch) {
          if (resume) {
            _markDropped();
            notifyListeners();
            rethrow;
          }
          _fail('تعذّر فتح قنوات نقل البيانات: ${errMsg(e)}');
        }
        return;
      }
    } catch (e) {
      if (resume) rethrow;
      _fail(errMsg(e));
    }
  }

  // ------------------------------------------------------------------ attach
  void _attachCtrl(Socket ctrl, SocketReader reader) {
    _epoch++;
    final ep = _epoch;
    for (final c in _conns) {
      c.alive = false;
      try {
        c.socket.destroy();
      } catch (_) {}
    }
    _conns.clear();
    _ctrl = ctrl;
    _ctrlReader = reader;
    final wasReconnect = state == SState.reconnecting;
    state = SState.active;
    error = null;
    _graceTimer?.cancel();
    _graceTimer = null;
    _lastRx = DateTime.now();
    _info(wasReconnect ? 'رجع الاتصال — بنكمّل من مكان ما وقفنا' : 'متصل بـ $peerName');
    _ctrlLoop(ep);
    _offerPending();
    notifyListeners();
  }

  void addData(Socket so, SocketReader reader) {
    if (state != SState.active) {
      so.destroy();
      return;
    }
    final c = _DataConn(so, reader, _epoch);
    _conns.add(c);
    _readerLoop(c);
    _writerLoop(c);
  }

  Future<void> _ctrlLoop(int ep) async {
    final r = _ctrlReader;
    if (r == null) return;
    try {
      while (true) {
        final m = await r.readFrame();
        if (ep != _epoch) return;
        _lastRx = DateTime.now();
        await _onMessage(m);
        _lastRx = DateTime.now();
      }
    } catch (_) {
      if (ep == _epoch) _onDrop();
    }
  }

  void _send(Map<String, dynamic> m) {
    final c = _ctrl;
    if (c == null) return;
    try {
      writeFrame(c, m);
    } catch (_) {}
  }

  // ------------------------------------------------------------------ drop / reconnect
  void _teardownSockets() {
    _epoch++;
    try {
      _ctrl?.destroy();
    } catch (_) {}
    _ctrl = null;
    _ctrlReader = null;
    for (final c in _conns) {
      c.alive = false;
      try {
        c.socket.destroy();
      } catch (_) {}
    }
    _conns.clear();
    for (final w in _waiters) {
      if (!w.isCompleted) w.complete(null);
    }
    _waiters.clear();
  }

  void _markDropped() {
    _teardownSockets();
    _queue.clear();
    for (final it in outgoing.values) {
      if (it.active) {
        it.offered = false;
        it.hashSent = false;
        it.state = FState.waiting;
      }
    }
    for (final it in incoming.values) {
      if (it.active) it.state = FState.waiting;
    }
    state = SState.reconnecting;
  }

  void _onDrop() {
    if (state != SState.active) return;
    if (!busy) {
      _teardownSockets();
      state = SState.closed;
      _info('الاتصال اتقفل');
      _stopTick();
      notifyListeners();
      return;
    }
    _markDropped();
    _info('الاتصال اتقطع… بيحاول يرجع تلقائي');
    notifyListeners();
    if (isClient) {
      _reconnectLoop();
    } else {
      _graceTimer?.cancel();
      _graceTimer = Timer(const Duration(seconds: 75), () {
        if (state == SState.reconnecting) _fail('الاتصال ماترجعش. ابعت تاني وهيكمّل من مكان ما وقف.');
      });
    }
  }

  Future<void> _reconnectLoop() async {
    final until = DateTime.now().add(const Duration(seconds: 60));
    while (state == SState.reconnecting && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (state != SState.reconnecting) return;
      try {
        await _clientRun(resume: true);
        return;
      } catch (_) {}
    }
    if (state == SState.reconnecting) _fail('الاتصال ماترجعش. ابعت تاني وهيكمّل من مكان ما وقف.');
  }

  void _fail(String msg) {
    _teardownSockets();
    _graceTimer?.cancel();
    state = SState.failed;
    error = msg;
    for (final it in allItems.toList()) {
      if (it.active) {
        it.state = FState.failed;
        it.error = msg;
        _closeRaf(it);
        onItemUpdate?.call(this, it);
      }
    }
    _info(msg);
    _stopTick();
    notifyListeners();
  }

  /// User pressed "disconnect".
  Future<void> disconnect() async {
    if (!isOpen) return;
    _send({'t': 'bye'});
    try {
      await _ctrl?.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _closeLocal('قطعت الاتصال');
  }

  void _closeLocal(String msg) {
    _teardownSockets();
    _graceTimer?.cancel();
    state = SState.closed;
    for (final it in allItems.toList()) {
      if (it.active) {
        it.state = FState.cancelled;
        it.error = msg;
        _closeRaf(it);
        onItemUpdate?.call(this, it);
      }
    }
    _info(msg);
    _stopTick();
    notifyListeners();
  }

  void _closeRaf(TItem it) {
    if (!it.incoming) return;
    it.lock.run(() async {
      final raf = it.raf;
      it.raf = null;
      if (raf != null) {
        try {
          await raf.close();
        } catch (_) {}
      }
    });
  }

  // ------------------------------------------------------------------ telemetry
  void _startTick() {
    _tick ??= Timer.periodic(const Duration(milliseconds: 500), (_) => _onTick());
  }

  void _stopTick() {
    _tick?.cancel();
    _tick = null;
    upSpeed = 0;
    downSpeed = 0;
    for (final i in allItems) {
      i.speed = 0;
    }
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = now.difference(_lastT).inMicroseconds / 1e6;
    if (dt > 0) {
      final up = (sentBytes - _lastSent) / dt;
      final down = (recvBytes - _lastRecv) / dt;
      upSpeed = upSpeed == 0 ? up : upSpeed * 0.55 + up * 0.45;
      downSpeed = downSpeed == 0 ? down : downSpeed * 0.55 + down * 0.45;
      for (final it in allItems) {
        if (it.state == FState.running) {
          final s = (it.done - it._lastDone) / dt;
          it.speed = it.speed == 0 ? s : it.speed * 0.55 + s * 0.45;
        } else {
          it.speed = 0;
        }
        it._lastDone = it.done;
      }
    }
    _lastT = now;
    _lastSent = sentBytes;
    _lastRecv = recvBytes;
    samples.add(speed < 0 ? 0 : speed);
    if (samples.length > 80) samples.removeAt(0);
    if (state == SState.active) {
      if (now.difference(_lastPing).inSeconds >= 4) {
        _lastPing = now;
        _send({'t': 'ping'});
      }
      if (now.difference(_lastRx).inSeconds > 30) _onDrop();
    }
    notifyListeners();
  }

  void _info(String text) {
    feed.add(FeedEntry.info(text));
  }

  // ------------------------------------------------------------------ sending
  /// Adds files to the session (works before and after the connection is up).
  Future<int> offer(List<ShareItem> items) async {
    final files = await expandItems(items);
    _addOutgoing(files, null);
    return files.length;
  }

  void _addOutgoing(List<OutgoingFile> files, String? syncFolder) {
    for (final f in files) {
      final it = TItem(
        id: randomHex(6),
        incoming: false,
        name: f.rel,
        size: f.size,
        mtime: f.mtime,
        syncFolder: syncFolder,
      )
        ..path = f.path
        ..expectHash = Cfg.verify && f.size > 0;
      outgoing[it.id] = it;
      feed.add(FeedEntry.file(it, incoming: false));
      if (it.expectHash) _hashQueue.add(it);
    }
    _offerPending();
    _pumpHash();
    notifyListeners();
  }

  void _offerPending() {
    if (state != SState.active) return;
    final groups = <String, List<TItem>>{};
    for (final it in outgoing.values) {
      if (it.active && !it.offered) {
        groups.putIfAbsent(it.syncFolder ?? '', () => <TItem>[]).add(it);
      }
    }
    groups.forEach((folder, items) {
      for (var i = 0; i < items.length; i += 2000) {
        final part = items.sublist(i, min(i + 2000, items.length));
        for (final it in part) {
          it.offered = true;
        }
        _send({
          't': 'offer',
          if (folder.isNotEmpty) 'sync': folder,
          'files': [
            for (final it in part) {'id': it.id, 'n': it.name, 's': it.size, 'm': it.mtime, 'h': it.expectHash}
          ],
        });
      }
      for (final it in items) {
        _sendHashIfReady(it);
      }
    });
  }

  void _sendHashIfReady(TItem it) {
    if (it.incoming || !it.offered || it.hashSent || it.ownHash == null) return;
    if (state != SState.active) return;
    it.hashSent = true;
    _send({'t': 'hash', 'f': it.id, 'h': it.ownHash});
  }

  Future<void> _pumpHash() async {
    if (_hashing) return;
    _hashing = true;
    try {
      while (_hashQueue.isNotEmpty) {
        final it = _hashQueue.removeAt(0);
        if (it.state == FState.cancelled || it.state == FState.failed) continue;
        final p = it.path;
        if (p == null) continue;
        try {
          it.ownHash = await sha256File(p);
        } catch (_) {
          it.ownHash = '';
        }
        if (it.incoming) {
          _compare(it);
        } else {
          _sendHashIfReady(it);
        }
      }
    } finally {
      _hashing = false;
    }
  }

  void _compare(TItem it) {
    final own = it.ownHash;
    final remote = it.remoteHash;
    if (own == null || remote == null) return;
    if (remote.isEmpty || own.isEmpty) {
      it.verify = VState.none;
    } else if (own == remote) {
      it.verify = VState.ok;
    } else {
      it.verify = VState.mismatch;
      it.error = 'الملف وصل تالف (البصمة مش متطابقة) — ابعته تاني';
    }
    _send({'t': 'verify', 'f': it.id, 'r': it.verify == VState.ok ? 'ok' : (it.verify == VState.mismatch ? 'mismatch' : 'none')});
    onItemUpdate?.call(this, it);
    notifyListeners();
  }

  void _enqueue(_Job j) {
    while (_waiters.isNotEmpty) {
      final w = _waiters.removeAt(0);
      if (!w.isCompleted) {
        w.complete(j);
        return;
      }
    }
    _queue.add(j);
  }

  Future<_Job?> _nextJob() {
    if (_queue.isNotEmpty) return Future<_Job?>.value(_queue.removeFirst());
    final c = Completer<_Job?>();
    _waiters.add(c);
    return c.future;
  }

  void _onAccept(Map<String, dynamic> m) {
    final files = (m['files'] as List?) ?? const [];
    for (final raw in files) {
      if (raw is! Map) continue;
      final it = outgoing[(raw['id'] ?? '').toString()];
      if (it == null || !it.active) continue;
      final skip = <int>{};
      final sk = raw['skip'];
      if (sk is List) {
        for (final x in sk) {
          if (x is num) skip.add(x.toInt());
        }
      }
      var doneBytes = 0;
      final jobs = <_Job>[];
      for (var i = 0; i < it.chunks; i++) {
        final len = it.chunkLen(i);
        if (skip.contains(i)) {
          doneBytes += len;
          continue;
        }
        jobs.add(_Job(it, i, i * kChunkSize, len));
      }
      it.done = doneBytes;
      it._lastDone = doneBytes;
      it.state = FState.queued;
      for (final j in jobs) {
        _enqueue(j);
      }
    }
    notifyListeners();
  }

  Future<void> _writerLoop(_DataConn c) async {
    final ep = c.epoch;
    while (ep == _epoch && c.alive) {
      final job = await _nextJob();
      if (job == null) return;
      if (ep != _epoch || !c.alive) {
        if (ep == _epoch) _queue.addFirst(job);
        return;
      }
      final it = job.item;
      if (!it.active) continue;
      final src = it.path;
      if (src == null || !File(src).existsSync()) {
        it.state = FState.failed;
        it.error = 'الملف الأصلي اتمسح أو اتنقل';
        _queue.removeWhere((j) => j.item == it);
        _send({'t': 'cancel', 'f': it.id});
        onItemUpdate?.call(this, it);
        continue;
      }
      if (it.state == FState.queued) it.state = FState.running;
      var written = 0;
      try {
        writeFrame(c.socket, {'t': 'c', 'f': it.id, 'i': job.index, 'o': job.offset, 'l': job.len});
        if (job.len > 0) {
          final stream = File(src).openRead(job.offset, job.offset + job.len).map<List<int>>((b) {
            final room = job.len - written;
            final out = b.length > room ? b.sublist(0, room) : b;
            written += out.length;
            it.done += out.length;
            sentBytes += out.length;
            return out;
          });
          await c.socket.addStream(stream);
          if (written < job.len) {
            // The file got shorter while sending: pad so both sides stay in sync.
            final pad = job.len - written;
            c.socket.add(Uint8List(pad));
            written += pad;
            it.done += pad;
          }
        }
      } catch (_) {
        it.done -= written;
        c.alive = false;
        if (ep == _epoch) {
          _queue.addFirst(job);
          _onDataConnDead(c);
        }
        return;
      }
    }
  }

  void _onDataConnDead(_DataConn c) {
    c.alive = false;
    try {
      c.socket.destroy();
    } catch (_) {}
    _conns.remove(c);
    if (state == SState.active && _conns.every((x) => !x.alive)) {
      _onDrop();
    }
  }

  // ------------------------------------------------------------------ receiving
  Future<void> _readerLoop(_DataConn c) async {
    final ep = c.epoch;
    try {
      while (ep == _epoch) {
        final h = await c.reader.readFrame();
        if (ep != _epoch) return;
        if (h['t'] != 'c') continue;
        final id = (h['f'] ?? '').toString();
        final idx = (h['i'] as num).toInt();
        final off = (h['o'] as num).toInt();
        final len = (h['l'] as num).toInt();
        final it = incoming[id];
        if (it == null || !it.active || it.doneChunks.contains(idx) || it.partPath == null) {
          await c.reader.skip(len);
          recvBytes += len;
          continue;
        }
        await _receiveChunk(c.reader, it, idx, off, len);
      }
    } catch (_) {
      c.alive = false;
      if (ep == _epoch) _onDataConnDead(c);
    }
  }

  Future<void> _ensureOpen(TItem it) async {
    if (it.raf != null || !it.active) return;
    final f = File(it.partPath!);
    await f.parent.create(recursive: true);
    final raf = await f.open(mode: FileMode.append);
    if (await raf.length() != it.size) await raf.truncate(it.size);
    it.raf = raf;
  }

  Future<void> _receiveChunk(SocketReader r, TItem it, int idx, int off, int len) async {
    try {
      await it.lock.run(() => _ensureOpen(it));
    } catch (e) {
      _failIncoming(it, 'مش قادر أكتب الملف: ${errMsg(e)}');
    }
    if (it.state == FState.waiting || it.state == FState.queued) it.state = FState.running;
    var remaining = len;
    var at = off;
    final bb = BytesBuilder(copy: false);
    while (remaining > 0) {
      final c = await r.readChunk(min(remaining, 1 << 20));
      if (c == null) throw const SocketException('closed');
      remaining -= c.length;
      recvBytes += c.length;
      if (!it.active) continue;
      it.done += c.length;
      bb.add(c);
      if (bb.length >= (1 << 20) || remaining == 0) {
        final bytes = bb.takeBytes();
        final pos = at;
        at += bytes.length;
        try {
          await it.lock.run(() async {
            final raf = it.raf;
            if (raf == null || !it.active) return;
            await raf.setPosition(pos);
            await raf.writeFrom(bytes);
          });
        } catch (e) {
          _failIncoming(it, 'الكتابة فشلت (ممكن المساحة خلصت): ${errMsg(e)}');
        }
      }
    }
    if (!it.active) return;
    it.doneChunks.add(idx);
    Partials.put(Partials.key(peerId, it.name, it.size), it.partPath!, it.doneChunks);
    if (it.doneChunks.length >= it.chunks) await _finishIncoming(it);
  }

  void _failIncoming(TItem it, String msg) {
    if (!it.active) return;
    it.state = FState.failed;
    it.error = msg;
    _closeRaf(it);
    _send({'t': 'cancel', 'f': it.id});
    onItemUpdate?.call(this, it);
    notifyListeners();
  }

  Future<void> _prepareIncoming(TItem it, String base) async {
    final dest = joinPath(base, safeRel(it.name));
    it.destPath = dest;
    final key = Partials.key(peerId, it.name, it.size);
    final old = Partials.partPath(key);
    final inUse = old != null && incoming.values.any((o) => !identical(o, it) && o.partPath == old && o.active);
    if (old != null && !inUse && File(old).existsSync()) {
      it.partPath = old;
      for (final c in Partials.chunks(key)) {
        if (c < it.chunks) it.doneChunks.add(c);
      }
      it.done = it.doneChunkBytes;
    } else {
      await Directory(File(dest).parent.path).create(recursive: true);
      it.partPath = uniquePath('$dest.tspart');
    }
  }

  Future<void> _onOffer(Map<String, dynamic> m) async {
    final folder = (m['sync'] ?? '').toString();
    final root = Cfg.receiveDir;
    final base = folder.isEmpty ? root : joinPath(joinPath(root, 'Sync'), safeName(folder));
    final resp = <Map<String, dynamic>>[];
    final finishNow = <TItem>[];
    final resendOk = <TItem>[];
    final files = (m['files'] as List?) ?? const [];
    if (folder.isNotEmpty) _info('بيستقبل مزامنة المجلد "$folder"');
    for (final raw in files) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString();
      final name = (raw['n'] ?? 'file').toString();
      final size = (raw['s'] as num?)?.toInt() ?? 0;
      final mt = (raw['m'] as num?)?.toInt() ?? 0;
      var it = incoming[id];
      if (it == null) {
        final n = TItem(
          id: id,
          incoming: true,
          name: name,
          size: size,
          mtime: mt,
          syncFolder: folder.isEmpty ? null : folder,
        )..expectHash = raw['h'] == true;
        incoming[id] = n;
        feed.add(FeedEntry.file(n, incoming: true));
        try {
          await _prepareIncoming(n, base);
        } catch (e) {
          n.state = FState.failed;
          n.error = errMsg(e);
          _send({'t': 'cancel', 'f': id});
          continue;
        }
        it = n;
      } else {
        if (it.state == FState.done) {
          resendOk.add(it);
        } else if (!it.active) {
          _send({'t': 'cancel', 'f': id});
          continue;
        }
        it.done = it.state == FState.done ? it.size : it.doneChunkBytes;
      }
      if (it.active) it.state = FState.queued;
      resp.add({'id': id, 'skip': it.state == FState.done ? List<int>.generate(it.chunks, (i) => i) : it.doneChunks.toList()});
      if (it.active && it.doneChunks.length >= it.chunks) finishNow.add(it);
    }
    _send({'t': 'accept', 'files': resp});
    for (final it in finishNow) {
      await _finishIncoming(it);
    }
    for (final it in resendOk) {
      _send({'t': 'ok', 'f': it.id});
    }
    notifyListeners();
  }

  Future<void> _finishIncoming(TItem it) async {
    if (!it.active || it.finishing) return;
    it.finishing = true;
    it.state = FState.running;
    try {
      await it.lock.run(() async {
        final raf = it.raf;
        it.raf = null;
        if (raf != null) {
          await raf.flush();
          await raf.close();
        }
      });
      final part = it.partPath!;
      final pf = File(part);
      if (!pf.existsSync()) await pf.create(recursive: true);
      String finalPath;
      if (it.syncFolder != null) {
        finalPath = it.destPath!;
        final ex = File(finalPath);
        if (ex.existsSync()) await ex.delete();
      } else {
        finalPath = uniquePath(it.destPath!);
      }
      await pf.rename(finalPath);
      if (it.mtime > 0) {
        try {
          await File(finalPath).setLastModified(DateTime.fromMillisecondsSinceEpoch(it.mtime));
        } catch (_) {}
      }
      it.path = finalPath;
      it.done = it.size;
      it.state = FState.done;
      Partials.remove(Partials.key(peerId, it.name, it.size));
      _send({'t': 'ok', 'f': it.id});
      if (Platform.isAndroid) Native.scanFile(finalPath);
      if (it.expectHash) {
        it.verify = VState.pending;
        _hashQueue.add(it);
        _pumpHash();
      }
      onItemUpdate?.call(this, it);
    } catch (e) {
      it.state = FState.failed;
      it.error = errMsg(e);
      _send({'t': 'cancel', 'f': it.id});
      onItemUpdate?.call(this, it);
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------ control messages
  Future<void> _onMessage(Map<String, dynamic> m) async {
    final t = m['t'];
    if (t == 'ping') return;
    if (t == 'offer') {
      await _onOffer(m);
    } else if (t == 'accept') {
      _onAccept(m);
    } else if (t == 'ok') {
      final it = outgoing[(m['f'] ?? '').toString()];
      if (it != null && it.state != FState.cancelled && it.state != FState.failed && it.state != FState.done) {
        it.state = FState.done;
        it.done = it.size;
        if (it.expectHash) it.verify = VState.pending;
        onItemUpdate?.call(this, it);
        notifyListeners();
      }
    } else if (t == 'hash') {
      final it = incoming[(m['f'] ?? '').toString()];
      if (it != null) {
        it.remoteHash = (m['h'] ?? '').toString();
        _compare(it);
      }
    } else if (t == 'verify') {
      final it = outgoing[(m['f'] ?? '').toString()];
      if (it != null) {
        final r = (m['r'] ?? '').toString();
        it.verify = r == 'ok' ? VState.ok : (r == 'mismatch' ? VState.mismatch : VState.none);
        if (it.verify == VState.mismatch) it.error = 'الملف وصل تالف عند الجهاز التاني';
        onItemUpdate?.call(this, it);
        notifyListeners();
      }
    } else if (t == 'cancel') {
      final id = (m['f'] ?? '').toString();
      final it = outgoing[id] ?? incoming[id];
      if (it != null) await _cancelLocal(it, remote: true);
    } else if (t == 'clip') {
      final text = (m['text'] ?? '').toString();
      if (text.isNotEmpty) {
        feed.add(FeedEntry.clip(text, incoming: true));
        try {
          await Clipboard.setData(ClipboardData(text: text));
        } catch (_) {}
        onClip?.call(this, text);
        notifyListeners();
      }
    } else if (t == 'sync_req') {
      await _onSyncReq(m);
    } else if (t == 'sync_need') {
      _onSyncNeed(m);
    } else if (t == 'bye') {
      _closeLocal('الجهاز التاني قفل الجلسة');
    }
  }

  // ------------------------------------------------------------------ cancel
  Future<void> cancelItem(TItem it) async {
    if (!it.active) return;
    await _cancelLocal(it);
    _send({'t': 'cancel', 'f': it.id});
  }

  Future<void> _cancelLocal(TItem it, {bool remote = false}) async {
    if (!it.active) return;
    it.state = FState.cancelled;
    it.error = remote ? 'اتلغى من الجهاز التاني' : null;
    if (!it.incoming) {
      _queue.removeWhere((j) => j.item == it);
      _hashQueue.remove(it);
    } else {
      await it.lock.run(() async {
        final raf = it.raf;
        it.raf = null;
        if (raf != null) {
          try {
            await raf.close();
          } catch (_) {}
        }
      });
      final p = it.partPath;
      if (p != null) {
        try {
          await File(p).delete();
        } catch (_) {}
      }
      Partials.remove(Partials.key(peerId, it.name, it.size));
    }
    onItemUpdate?.call(this, it);
    notifyListeners();
  }

  // ------------------------------------------------------------------ clipboard
  Future<bool> sendText(String text) async {
    if (state != SState.active || text.isEmpty) return false;
    _send({'t': 'clip', 'text': text});
    feed.add(FeedEntry.clip(text, incoming: false));
    notifyListeners();
    return true;
  }

  /// Sends what's in the clipboard right now. Returns false if empty/offline.
  Future<bool> sendClipboard() async {
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      final t = d?.text ?? '';
      return sendText(t);
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------ folder sync
  /// Compares a local folder with "TurboShare/Sync/<name>" on the other device
  /// and sends only new or modified files. Returns how many files will be sent.
  Future<int> syncFolder(String dirPath) async {
    if (state != SState.active) throw 'لازم تكون متصل بجهاز الأول';
    final name = baseName(dirPath);
    final raw = await expandItems([ShareItem(path: dirPath, name: name, size: 0, isDir: true)]);
    final list = <OutgoingFile>[];
    for (final f in raw) {
      final rel = f.rel.length > name.length + 1 ? f.rel.substring(name.length + 1) : f.rel;
      list.add(OutgoingFile(f.path, rel, f.size, f.mtime));
    }
    final key = randomHex(4);
    final job = _SyncJob(name, list);
    _syncJobs[key] = job;
    _info('بيقارن المجلد "$name" (${list.length} ملف)…');
    notifyListeners();
    _send({
      't': 'sync_req',
      'k': key,
      'folder': name,
      'files': [
        for (final f in list) {'r': f.rel, 's': f.size, 'm': f.mtime}
      ],
    });
    return job.done.future.timeout(const Duration(seconds: 90));
  }

  Future<void> _onSyncReq(Map<String, dynamic> m) async {
    final key = (m['k'] ?? '').toString();
    final folder = (m['folder'] ?? 'Folder').toString();
    final base = joinPath(joinPath(Cfg.receiveDir, 'Sync'), safeName(folder));
    final need = <String>[];
    final files = (m['files'] as List?) ?? const [];
    for (final raw in files) {
      if (raw is! Map) continue;
      final r = (raw['r'] ?? '').toString();
      final s = (raw['s'] as num?)?.toInt() ?? 0;
      final mt = (raw['m'] as num?)?.toInt() ?? 0;
      final f = File(joinPath(base, safeRel(r)));
      try {
        final st = await f.stat();
        if (st.type == FileSystemEntityType.notFound) {
          need.add(r);
        } else if (st.size != s) {
          need.add(r);
        } else if (mt > 0 && st.modified.millisecondsSinceEpoch + 2000 < mt) {
          need.add(r);
        }
      } catch (_) {
        need.add(r);
      }
    }
    _info('الجهاز التاني بيزامن "$folder": ${need.length} ملف جديد/متعدّل');
    _send({'t': 'sync_need', 'k': key, 'need': need});
    notifyListeners();
  }

  void _onSyncNeed(Map<String, dynamic> m) {
    final job = _syncJobs.remove((m['k'] ?? '').toString());
    if (job == null) return;
    final need = <String>{};
    final l = m['need'];
    if (l is List) {
      for (final x in l) {
        need.add(x.toString());
      }
    }
    final send = job.files.where((f) => need.contains(f.rel)).toList();
    if (send.isEmpty) {
      _info('المجلد "${job.folder}" متزامن بالفعل ✓');
      notifyListeners();
    } else {
      _info('هيتبعت ${send.length} ملف من "${job.folder}"');
      _addOutgoing(send, job.folder);
    }
    if (!job.done.isCompleted) job.done.complete(send.length);
  }
}
