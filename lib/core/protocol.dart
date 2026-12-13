import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Wire format (both control and data sockets):
///   frame = [u32 big-endian length][UTF-8 JSON]
/// Data sockets: a frame {t:'c', f:fileId, i:chunkIndex, o:offset, l:length}
/// followed by exactly `l` raw bytes of the file.
class SocketReader {
  final StreamIterator<Uint8List> _it;
  Uint8List _buf = Uint8List(0);
  int _off = 0;

  SocketReader(Stream<Uint8List> s) : _it = StreamIterator<Uint8List>(s);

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
      if (!await _fill()) throw const SocketException('connection closed');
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

  /// Reads and drops [n] bytes.
  Future<void> skip(int n) async {
    var left = n;
    while (left > 0) {
      if (!await _fill()) throw const SocketException('connection closed');
      final take = min(left, _buf.length - _off);
      _off += take;
      left -= take;
    }
  }

  Future<Map<String, dynamic>> readFrame() async {
    final h = await readExact(4);
    final len = ByteData.sublistView(h).getUint32(0);
    if (len == 0 || len > 64 * 1024 * 1024) throw const SocketException('bad frame');
    final body = await readExact(len);
    final j = jsonDecode(utf8.decode(body));
    if (j is! Map) throw const SocketException('bad frame');
    return Map<String, dynamic>.from(j);
  }

  Future<void> cancel() async {
    try {
      await _it.cancel();
    } catch (_) {}
  }
}

Uint8List encodeFrame(Map<String, dynamic> m) {
  final body = utf8.encode(jsonEncode(m));
  final out = Uint8List(4 + body.length);
  ByteData.sublistView(out).setUint32(0, body.length);
  out.setRange(4, out.length, body);
  return out;
}

void writeFrame(Socket s, Map<String, dynamic> m) {
  s.add(encodeFrame(m));
}

void noDelay(Socket s) {
  try {
    s.setOption(SocketOption.tcpNoDelay, true);
  } catch (_) {}
}
