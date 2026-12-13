import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Control-socket wire format:  frame = [u32 big-endian length][UTF-8 JSON]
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

  Future<Map<String, dynamic>> readFrame() async {
    final h = await readExact(4);
    final len = ByteData.sublistView(h).getUint32(0);
    if (len == 0 || len > 64 * 1024 * 1024) throw const SocketException('bad frame');
    final body = await readExact(len);
    final j = jsonDecode(utf8.decode(body));
    if (j is! Map) throw const SocketException('bad frame');
    return Map<String, dynamic>.from(j);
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
