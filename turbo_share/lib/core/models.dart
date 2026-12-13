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

/// A receiver found on the local network.
class Peer {
  final String id;
  String name;
  final Set<String> ips;
  int port;
  String os;
  DateTime seen;

  Peer({
    required this.id,
    required this.name,
    required this.ips,
    required this.port,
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
