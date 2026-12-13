import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

Future<String> _sha256(String path) async {
  final out = _DigestSink();
  final input = sha256.startChunkedConversion(out);
  await for (final chunk in File(path).openRead()) {
    input.add(chunk);
  }
  input.close();
  return out.value.toString();
}

/// SHA-256 of a file, computed in a background isolate (no UI jank).
Future<String> sha256File(String path) => Isolate.run(() => _sha256(path));
