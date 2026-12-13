import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'constants.dart';
import 'protocol.dart' show encodeFrame;
import 'tls.dart';

/*
 * ============================== TURBO DATA ENGINE ==============================
 *
 * Why the old version was slow: every byte went through the UI isolate
 * (sockets + file writes + UI rendering on ONE thread), the receiver locked
 * the file for every 1 MB write so the parallel streams waited for each other,
 * and the sender read every file twice at the same time (SHA-256 + sending).
 *
 * Now:
 *  - N worker isolates (one per CPU core, 2..6) do ALL the heavy I/O on their
 *    own threads. The UI isolate only receives small progress messages.
 *  - Raw sockets (RawSocket / RawSecureSocket): write until the kernel send
 *    buffer is full, continue on the write event - no Stream overhead, no
 *    unbounded buffering.
 *  - Synchronous disk I/O inside the workers (fastest path, never blocks UI).
 *  - Every data connection has its own file handle -> no lock between streams.
 *  - All workers listen on the same data port (shared: true): incoming
 *    connections are spread over all CPU cores.
 *
 *  Main -> worker messages:
 *    reg {sid,f,path,size}   unreg {sid,f,id}   kill {sid,id}   drop {sid,id}
 *    open {cid,sid,host,port,tls}   job {cid,f,i,o,l,path}   close {cid}
 *  Worker -> main messages:
 *    ready {port,err}  ack {id}
 *    opened {cid}  need {cid}  sent {cid,f,i}  jobfail {cid,f,i,n}  jobbad {cid,f,err}  cdead {cid,err}
 *    prog {cid?,sid,f,d:'o'|'i',n}  rchunk {sid,f,i}  rundo {sid,f,n}  werr {sid,f,err}
 * ==============================================================================
 */

/// Receives data-engine events (implemented by Session).
abstract class DataClient {
  void onData(Map<String, dynamic> m);
}

class _AckWait {
  int left;
  final Completer<void> c = Completer<void>();
  _AckWait(this.left);
}

class DataEngine {
  DataEngine._();
  static final DataEngine I = DataEngine._();

  final List<SendPort> _ports = [];
  ReceivePort? _rp;
  Future<void>? _starting;
  String? error;
  int _rr = 0;
  int _cidSeq = 0;
  int _ackSeq = 0;
  final Map<int, DataClient> _byCid = {};
  final Map<int, SendPort> _cidPort = {};
  final Map<String, DataClient> _bySid = {};
  final Map<int, _AckWait> _acks = {};

  int get workers => _ports.length;
  bool get ready => _ports.isNotEmpty;

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    final rp = ReceivePort();
    _rp = rp;
    final n = Platform.numberOfProcessors.clamp(2, 6).toInt();
    final done = Completer<void>();
    var answered = 0;
    var bindErrors = 0;
    rp.listen((msg) {
      if (msg is! Map) return;
      final m = Map<String, dynamic>.from(msg);
      if (m['t'] == 'ready') {
        final p = m['port'];
        if (p is SendPort) _ports.add(p);
        if (m['err'] != null) bindErrors++;
        answered++;
        if (answered >= n && !done.isCompleted) done.complete();
        return;
      }
      _route(m);
    });
    for (var i = 0; i < n; i++) {
      try {
        await Isolate.spawn(dataWorkerMain, <Object>[rp.sendPort, i], debugName: 'turbo-data-$i');
      } catch (_) {
        answered++;
        bindErrors++;
      }
    }
    if (answered >= n && !done.isCompleted) done.complete();
    await done.future.timeout(const Duration(seconds: 10), onTimeout: () {});
    if (_ports.isEmpty || bindErrors >= n) {
      error = 'مش قادر أفتح منفذ نقل البيانات $kDataPort — ممكن تكون في نسخة تانية من التطبيق شغالة.';
    }
  }

  void _route(Map<String, dynamic> m) {
    if (m['t'] == 'ack') {
      final id = m['id'];
      final w = _acks[id];
      if (w != null) {
        w.left--;
        if (w.left <= 0) {
          _acks.remove(id);
          if (!w.c.isCompleted) w.c.complete();
        }
      }
      return;
    }
    final cid = m['cid'];
    if (cid is int) {
      _byCid[cid]?.onData(m);
      if (m['t'] == 'cdead') {
        _byCid.remove(cid);
        _cidPort.remove(cid);
      }
      return;
    }
    final sid = m['sid'];
    if (sid is String) _bySid[sid]?.onData(m);
  }

  void bindSession(String sid, DataClient c) => _bySid[sid] = c;

  void unbindSession(String sid, DataClient c) {
    if (identical(_bySid[sid], c)) _bySid.remove(sid);
  }

  /// Opens an outgoing data connection. Returns its id.
  int open(DataClient c, {required String sid, required String host, required int port, required bool tls}) {
    final cid = ++_cidSeq;
    _byCid[cid] = c;
    if (_ports.isEmpty) {
      scheduleMicrotask(() {
        _byCid.remove(cid);
        c.onData({'t': 'cdead', 'cid': cid, 'err': 'محرك النقل مش شغال'});
      });
      return cid;
    }
    final p = _ports[_rr++ % _ports.length];
    _cidPort[cid] = p;
    p.send({'t': 'open', 'cid': cid, 'sid': sid, 'host': host, 'port': port, 'tls': tls});
    return cid;
  }

  void job(int cid, String f, int index, int offset, int len, String path) {
    _cidPort[cid]?.send({'t': 'job', 'cid': cid, 'f': f, 'i': index, 'o': offset, 'l': len, 'path': path});
  }

  void close(int cid) {
    _byCid.remove(cid);
    _cidPort.remove(cid)?.send({'t': 'close', 'cid': cid});
  }

  void _all(Map<String, dynamic> m) {
    for (final p in _ports) {
      p.send(m);
    }
  }

  /// Receiver: tell every worker where chunks of file [f] must be written.
  void reg(String sid, String f, String path, int size) =>
      _all({'t': 'reg', 'sid': sid, 'f': f, 'path': path, 'size': size});

  /// Receiver: stop writing file [f] and close its handles (needed before rename/delete).
  Future<void> unreg(String sid, String f) => _acked({'t': 'unreg', 'sid': sid, 'f': f});

  /// Close incoming data connections of a session (keeps the registry for resume).
  Future<void> kill(String sid) => _acked({'t': 'kill', 'sid': sid});

  /// Forget a session completely.
  Future<void> drop(String sid) => _acked({'t': 'drop', 'sid': sid});

  Future<void> _acked(Map<String, dynamic> m) {
    if (_ports.isEmpty) return Future<void>.value();
    final id = ++_ackSeq;
    final w = _AckWait(_ports.length);
    _acks[id] = w;
    _all({...m, 'id': id});
    return w.c.future.timeout(const Duration(seconds: 5), onTimeout: () {
      _acks.remove(id);
    });
  }
}

// =============================================================================
//                                WORKER ISOLATE
// =============================================================================

@pragma('vm:entry-point')
void dataWorkerMain(List<Object> args) {
  _Worker(args[0] as SendPort, args[1] as int).run();
}

class _Reg {
  final String path;
  final int size;
  _Reg(this.path, this.size);
}

class _Worker {
  final SendPort main;
  final int index;
  final ReceivePort rp = ReceivePort();
  final Map<String, Map<String, _Reg>> reg = {};
  final Set<_In> ins = {};
  final Map<int, _Out> outs = {};
  final Map<String, int> prog = {};

  _Worker(this.main, this.index);

  Future<void> run() async {
    rp.listen(_onMsg);
    String? err;
    try {
      final s = await RawServerSocket.bind(InternetAddress.anyIPv4, kDataPort, shared: true);
      s.listen((rs) => _accept(rs), onError: (_) {});
    } catch (e) {
      err = '$e';
    }
    try {
      final s = await RawSecureServerSocket.bind(
        InternetAddress.anyIPv4,
        kDataTlsPort,
        TurboTls.serverContext(),
        shared: true,
      );
      s.listen((rs) => _accept(rs), onError: (_) {});
    } catch (_) {}
    Timer.periodic(const Duration(milliseconds: 120), (_) => flush());
    main.send({'t': 'ready', 'port': rp.sendPort, 'err': err});
  }

  // progress is aggregated and sent ~8 times per second
  void add(String key, int n) {
    prog[key] = (prog[key] ?? 0) + n;
  }

  void flush() {
    if (prog.isEmpty) return;
    prog.forEach((k, n) {
      final p = k.split('|'); // cid|sid|f|d
      main.send({
        't': 'prog',
        if (p[0].isNotEmpty) 'cid': int.parse(p[0]),
        'sid': p[1],
        'f': p[2],
        'd': p[3],
        'n': n,
      });
    });
    prog.clear();
  }

  void _ack(Map<dynamic, dynamic> m) => main.send({'t': 'ack', 'id': m['id']});

  void _onMsg(dynamic msg) {
    if (msg is! Map) return;
    final t = msg['t'];
    switch (t) {
      case 'reg':
        reg.putIfAbsent(msg['sid'] as String, () => <String, _Reg>{})[msg['f'] as String] =
            _Reg(msg['path'] as String, msg['size'] as int);
        for (final i in ins.toList()) {
          i.regArrived();
        }
        break;
      case 'unreg':
        final sid = msg['sid'] as String;
        final f = msg['f'] as String;
        final r = reg[sid]?.remove(f);
        for (final i in ins) {
          if (i.sid == sid && i.f == f) i.skip = true;
          if (r != null) i.closeFile(r.path);
        }
        _ack(msg);
        break;
      case 'kill':
        for (final i in ins.toList()) {
          if (i.sid == msg['sid']) i.destroy(report: false);
        }
        _ack(msg);
        break;
      case 'drop':
        reg.remove(msg['sid']);
        for (final i in ins.toList()) {
          if (i.sid == msg['sid']) i.destroy(report: false);
        }
        _ack(msg);
        break;
      case 'open':
        _open(msg);
        break;
      case 'job':
        outs[msg['cid']]?.setJob(msg);
        break;
      case 'close':
        outs.remove(msg['cid'])?.destroy();
        break;
    }
  }

  void _accept(RawSocket rs) {
    try {
      rs.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    final i = _In(this, rs);
    ins.add(i);
    rs.writeEventsEnabled = false;
    rs.listen(i.onEvent, onError: (_) => i.destroy(), onDone: () => i.destroy());
  }

  Future<void> _open(Map<dynamic, dynamic> m) async {
    final o = _Out(this, m['cid'] as int, m['sid'] as String);
    outs[o.cid] = o;
    try {
      final host = m['host'] as String;
      final port = m['port'] as int;
      final RawSocket s = m['tls'] == true
          ? await RawSecureSocket.connect(host, port,
              onBadCertificate: TurboTls.accept, timeout: const Duration(seconds: 6))
          : await RawSocket.connect(host, port, timeout: const Duration(seconds: 5));
      if (o.dead) {
        s.close();
        return;
      }
      try {
        s.setOption(SocketOption.tcpNoDelay, true);
      } catch (_) {}
      o.s = s;
      o.buf = encodeFrame({'t': 'data', 'sid': o.sid});
      o.bufOff = 0;
      o.bufData = false;
      s.listen(o.onEvent, onError: (_) => o.fail(), onDone: o.fail);
      main.send({'t': 'opened', 'cid': o.cid});
      o.pump();
    } catch (e) {
      outs.remove(o.cid);
      if (!o.dead) main.send({'t': 'cdead', 'cid': o.cid, 'err': '$e'});
      o.dead = true;
    }
  }
}

/// Incoming data connection: parses chunk frames and writes them to disk.
class _In {
  final _Worker w;
  final RawSocket s;
  String? sid;

  int stage = 0; // 0 = length, 1 = json header, 2 = chunk payload
  final Uint8List lenBuf = Uint8List(4);
  int lenGot = 0;
  Uint8List js = Uint8List(0);
  int jsGot = 0;

  String f = '';
  int idx = 0;
  int left = 0;
  int wrote = 0;
  bool skip = false;

  RandomAccessFile? raf;
  String? rafPath;

  // waiting for the registry entry of a file
  Uint8List? pending;
  Map<dynamic, dynamic>? pendingHeader;
  int waitTries = 0;
  Timer? waitTimer;

  bool dead = false;

  _In(this.w, this.s);

  void onEvent(RawSocketEvent e) {
    if (e == RawSocketEvent.read) {
      while (!dead && pending == null) {
        final d = s.read(kIoBlock);
        if (d == null || d.isEmpty) break;
        feed(d, 0);
      }
    } else if (e == RawSocketEvent.readClosed || e == RawSocketEvent.closed) {
      destroy();
    }
  }

  void feed(Uint8List d, int start) {
    var p = start;
    while (p < d.length && !dead) {
      if (stage == 2) {
        final take = min(left, d.length - p);
        if (!skip) {
          try {
            raf!.writeFromSync(d, p, p + take);
            wrote += take;
            w.add('|$sid|$f|i', take);
          } catch (e) {
            skip = true;
            w.flush();
            w.main.send({'t': 'werr', 'sid': sid, 'f': f, 'err': '$e'});
          }
        }
        p += take;
        left -= take;
        if (left == 0) endChunk();
        continue;
      }
      if (stage == 0) {
        final take = min(4 - lenGot, d.length - p);
        lenBuf.setRange(lenGot, lenGot + take, d, p);
        lenGot += take;
        p += take;
        if (lenGot == 4) {
          final len = ByteData.sublistView(lenBuf).getUint32(0);
          if (len == 0 || len > (1 << 20)) {
            destroy();
            return;
          }
          js = Uint8List(len);
          jsGot = 0;
          stage = 1;
        }
        continue;
      }
      final take = min(js.length - jsGot, d.length - p);
      js.setRange(jsGot, jsGot + take, d, p);
      jsGot += take;
      p += take;
      if (jsGot == js.length) {
        lenGot = 0;
        stage = 0;
        Map<dynamic, dynamic> h;
        try {
          h = jsonDecode(utf8.decode(js)) as Map<dynamic, dynamic>;
        } catch (_) {
          destroy();
          return;
        }
        if (!header(h)) {
          // registry not here yet: keep the rest and pause reading
          pending = Uint8List.fromList(Uint8List.sublistView(d, p));
          pendingHeader = h;
          s.readEventsEnabled = false;
          waitTimer?.cancel();
          waitTimer = Timer(const Duration(milliseconds: 50), retry);
          return;
        }
      }
    }
  }

  /// Returns false when the file is not registered yet (caller pauses).
  bool header(Map<dynamic, dynamic> h) {
    final t = h['t'];
    if (t == 'data') {
      sid = h['sid']?.toString();
      return true;
    }
    if (t != 'c') return true;
    f = '${h['f']}';
    idx = (h['i'] as num).toInt();
    final off = (h['o'] as num).toInt();
    left = (h['l'] as num).toInt();
    wrote = 0;
    final r = w.reg[sid]?[f];
    if (r == null && waitTries < 60) return false;
    waitTries = 0;
    if (r == null) {
      skip = true;
    } else {
      skip = false;
      try {
        if (rafPath != r.path) {
          closeRaf();
          raf = File(r.path).openSync(mode: FileMode.append);
          rafPath = r.path;
        }
        raf!.setPositionSync(off);
      } catch (e) {
        skip = true;
        w.main.send({'t': 'werr', 'sid': sid, 'f': f, 'err': '$e'});
      }
    }
    stage = 2;
    if (left == 0) endChunk();
    return true;
  }

  void regArrived() {
    if (pending != null) {
      waitTimer?.cancel();
      retry();
    }
  }

  void retry() {
    final h = pendingHeader;
    final d = pending;
    if (dead || h == null || d == null) return;
    waitTries++;
    if (!header(h)) {
      waitTimer?.cancel();
      waitTimer = Timer(const Duration(milliseconds: 50), retry);
      return;
    }
    pending = null;
    pendingHeader = null;
    feed(d, 0);
    if (!dead && pending == null) s.readEventsEnabled = true;
  }

  void endChunk() {
    stage = 0;
    if (!skip) {
      w.flush();
      w.main.send({'t': 'rchunk', 'sid': sid, 'f': f, 'i': idx});
    }
    skip = false;
    wrote = 0;
  }

  void closeFile(String path) {
    if (rafPath == path) closeRaf();
  }

  void closeRaf() {
    try {
      raf?.closeSync();
    } catch (_) {}
    raf = null;
    rafPath = null;
  }

  void destroy({bool report = true}) {
    if (dead) return;
    dead = true;
    waitTimer?.cancel();
    if (report && stage == 2 && !skip && wrote > 0 && sid != null) {
      w.flush();
      w.main.send({'t': 'rundo', 'sid': sid, 'f': f, 'n': wrote});
    }
    closeRaf();
    try {
      s.close();
    } catch (_) {}
    w.ins.remove(this);
  }
}

/// Outgoing data connection: reads file chunks and pushes them into the socket.
class _Out {
  final _Worker w;
  final int cid;
  final String sid;
  RawSocket? s;
  bool dead = false;
  bool closedByMain = false;

  Map<dynamic, dynamic>? job;
  String f = '';
  int idx = 0;
  int jobLeft = 0;
  int jobDone = 0;
  bool asked = false;

  RandomAccessFile? raf;
  String? rafPath;

  Uint8List? buf;
  int bufOff = 0;
  bool bufData = false;

  _Out(this.w, this.cid, this.sid);

  String get _key => '$cid|$sid|$f|o';

  void onEvent(RawSocketEvent e) {
    switch (e) {
      case RawSocketEvent.write:
        pump();
        break;
      case RawSocketEvent.read:
        try {
          s?.read();
        } catch (_) {}
        break;
      case RawSocketEvent.readClosed:
      case RawSocketEvent.closed:
        fail();
        break;
    }
  }

  void setJob(Map<dynamic, dynamic> m) {
    asked = false;
    f = '${m['f']}';
    idx = m['i'] as int;
    final off = m['o'] as int;
    jobLeft = m['l'] as int;
    jobDone = 0;
    final path = m['path'] as String;
    try {
      if (rafPath != path) {
        closeRaf();
        raf = File(path).openSync();
        rafPath = path;
      }
      raf!.setPositionSync(off);
    } catch (e) {
      w.main.send({'t': 'jobbad', 'cid': cid, 'f': f, 'err': '$e'});
      job = null;
      pump();
      return;
    }
    job = m;
    buf = encodeFrame({'t': 'c', 'f': f, 'i': idx, 'o': off, 'l': jobLeft});
    bufOff = 0;
    bufData = false;
    pump();
  }

  /// Writes as much as the kernel accepts, then waits for the next write event.
  void pump() {
    final so = s;
    if (so == null || dead) return;
    try {
      while (true) {
        final b = buf;
        if (b != null) {
          final want = b.length - bufOff;
          final n = so.write(b, bufOff, want);
          if (n > 0) {
            bufOff += n;
            if (bufData) {
              jobDone += n;
              w.add(_key, n);
            }
          }
          if (n < want) {
            so.writeEventsEnabled = true;
            return;
          }
          buf = null;
          continue;
        }
        if (job == null) {
          if (!asked) {
            asked = true;
            w.flush();
            w.main.send({'t': 'need', 'cid': cid});
          }
          return;
        }
        if (jobLeft == 0) {
          w.flush();
          w.main.send({'t': 'sent', 'cid': cid, 'f': f, 'i': idx});
          job = null;
          continue;
        }
        final size = min(jobLeft, kIoBlock);
        var data = raf!.readSync(size);
        if (data.length < size) {
          // the file got shorter while sending: pad so both sides stay in sync
          final pad = Uint8List(size);
          pad.setRange(0, data.length, data);
          data = pad;
        }
        jobLeft -= size;
        buf = data;
        bufOff = 0;
        bufData = true;
      }
    } catch (_) {
      fail();
    }
  }

  void closeRaf() {
    try {
      raf?.closeSync();
    } catch (_) {}
    raf = null;
    rafPath = null;
  }

  void fail() {
    if (dead) return;
    dead = true;
    w.outs.remove(cid);
    try {
      s?.close();
    } catch (_) {}
    closeRaf();
    if (!closedByMain) {
      w.flush();
      if (job != null) w.main.send({'t': 'jobfail', 'cid': cid, 'f': f, 'i': idx, 'n': jobDone});
      w.main.send({'t': 'cdead', 'cid': cid});
    }
  }

  void destroy() {
    closedByMain = true;
    fail();
  }
}
