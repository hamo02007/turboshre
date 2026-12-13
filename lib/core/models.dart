import 'dart:convert';

import 'constants.dart';

/// Something the user picked to send (file, folder, app, photo...).
class ShareItem {
  final String path;
  final String name;
  int size;
  final bool isDir;
  final String kind;

  ShareItem({
    required this.path,
    required this.name,
    required this.size,
    this.isDir = false,
    this.kind = 'file',
  });
}

/// A real file on disk ready to be sent. [rel] keeps the folder structure.
class OutgoingFile {
  final String path;
  final String rel;
  final int size;
  final int mtime;
  OutgoingFile(this.path, this.rel, this.size, this.mtime);
}

/// A receiver found on the local network (UDP broadcast / multicast).
class Peer {
  final String id;
  String name;
  final Set<String> ips;
  int port;
  int tlsPort;
  String os;
  DateTime seen;

  Peer({
    required this.id,
    required this.name,
    required this.ips,
    required this.port,
    required this.tlsPort,
    required this.os,
    required this.seen,
  });
}

/// A receiver found over Bluetooth LE.
class BlePeer {
  final String id;
  final String name;
  final int rssi;
  BlePeer(this.id, this.name, this.rssi);
}

/// Everything needed to reach a receiver. Shared through QR code / BLE / paste.
class ConnectInfo {
  final String id;
  final String name;
  final List<String> ips;
  final int port;
  final int tlsPort;
  final String token;
  final String ssid;
  final String pass;
  final int sec;

  /// '' | 'p2p' (Wi-Fi Direct turbo link) | 'ap' (normal hotspot)
  final String link;

  /// Wi-Fi Direct / hotspot frequency in MHz (0 = unknown)
  final int freq;

  ConnectInfo({
    this.id = '',
    required this.name,
    required this.ips,
    this.port = kPort,
    this.tlsPort = kTlsPort,
    this.token = '',
    this.ssid = '',
    this.pass = '',
    this.sec = 1,
    this.link = '',
    this.freq = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'ips': ips,
        'p': port,
        'tp': tlsPort,
        'k': token,
        'ssid': ssid,
        'pass': pass,
        'sec': sec,
        'lk': link,
        'fq': freq,
      };

  String encode() => 'turboshare:${jsonEncode(toJson())}';

  static ConnectInfo fromJson(Map<String, dynamic> j) => ConnectInfo(
        id: (j['id'] ?? '').toString(),
        name: (j['n'] ?? 'جهاز').toString(),
        ips: ((j['ips'] as List?) ?? const []).map((e) => e.toString()).toList(),
        port: (j['p'] as num?)?.toInt() ?? (j['port'] as num?)?.toInt() ?? kPort,
        tlsPort: (j['tp'] as num?)?.toInt() ?? kTlsPort,
        token: (j['k'] ?? '').toString(),
        ssid: (j['ssid'] ?? '').toString(),
        pass: (j['pass'] ?? '').toString(),
        sec: (j['sec'] as num?)?.toInt() ?? 1,
        link: (j['lk'] ?? '').toString(),
        freq: (j['fq'] as num?)?.toInt() ?? 0,
      );

  /// Accepts "turboshare:{json}", raw json, "192.168.1.5" or "192.168.1.5:48620".
  static ConnectInfo? parse(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    try {
      if (s.startsWith('turboshare:')) s = s.substring('turboshare:'.length);
      if (s.startsWith('{')) {
        return fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
      }
    } catch (_) {
      return null;
    }
    final m = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?$').firstMatch(s);
    if (m == null) return null;
    final port = int.tryParse(m.group(2) ?? '') ?? kPort;
    return ConnectInfo(name: m.group(1)!, ips: [m.group(1)!], port: port);
  }
}

/// One line in the transfer history (persisted).
class HistoryEntry {
  final String id;
  final String name;
  String path;
  final int size;
  final bool incoming;
  final String peer;
  final int time;
  String status; // ok | failed | cancelled | mismatch

  HistoryEntry({
    required this.id,
    required this.name,
    required this.path,
    required this.size,
    required this.incoming,
    required this.peer,
    required this.time,
    required this.status,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'p': path,
        's': size,
        'in': incoming,
        'peer': peer,
        't': time,
        'st': status,
      };

  static HistoryEntry fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: (j['id'] ?? '').toString(),
        name: (j['n'] ?? '').toString(),
        path: (j['p'] ?? '').toString(),
        size: (j['s'] as num?)?.toInt() ?? 0,
        incoming: j['in'] == true,
        peer: (j['peer'] ?? '').toString(),
        time: (j['t'] as num?)?.toInt() ?? 0,
        status: (j['st'] ?? 'ok').toString(),
      );
}

/// A photo / video / audio / app / installer entry shown in the picker.
class MediaEntry {
  final String path;
  final String name;
  final int size;
  final int date; // ms
  final String bucket; // album / folder
  final int duration; // ms
  final String artist;
  final String album;
  final int width;
  final int height;
  final String pkg;
  final bool split;

  MediaEntry({
    required this.path,
    required this.name,
    required this.size,
    this.date = 0,
    this.bucket = '',
    this.duration = 0,
    this.artist = '',
    this.album = '',
    this.width = 0,
    this.height = 0,
    this.pkg = '',
    this.split = false,
  });

  static int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  static MediaEntry fromMap(Map<dynamic, dynamic> m) => MediaEntry(
        path: (m['path'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        size: _i(m['size']),
        date: _i(m['date']),
        bucket: (m['bucket'] ?? '').toString(),
        duration: _i(m['duration']),
        artist: (m['artist'] ?? '').toString(),
        album: (m['album'] ?? '').toString(),
        width: _i(m['width']),
        height: _i(m['height']),
        pkg: (m['pkg'] ?? '').toString(),
        split: _i(m['splits']) > 0,
      );
}
