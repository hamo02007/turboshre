import 'dart:convert';
import 'dart:io';

/// Encryption for the transfer channel (TLS through BoringSSL, hardware
/// accelerated AES-GCM on most devices).
///
/// Every Turbo Share build ships the same certificate. The client accepts
/// only this exact certificate (pinning), so other devices on the same
/// Wi-Fi / hotspot can't read the traffic.
class TurboTls {
  static const String certPem = '''-----BEGIN CERTIFICATE-----
MIIBkDCCATWgAwIBAgIUY/Byt9Kw3xoBcPnlactcl7jm0E4wCgYIKoZIzj0EAwIw
HDEaMBgGA1UEAwwRdHVyYm8tc2hhcmUubG9jYWwwIBcNMjYxMjEzMjExNDM1WhgP
MjEyNjExMTkyMTE0MzVaMBwxGjAYBgNVBAMMEXR1cmJvLXNoYXJlLmxvY2FsMFkw
EwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEJ3McC/E9P1QtoQnrsi7CpDRjcrO3nUy4
dTT9jJ41NguLZc/SqiaufBNPe4Sdku3frtELuVwj56sEZyjS4tV7u6NTMFEwHQYD
VR0OBBYEFE48uEzejHqR5mLQf7J3SLb46xEHMB8GA1UdIwQYMBaAFE48uEzejHqR
5mLQf7J3SLb46xEHMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSQAwRgIh
AM49exLuti2pGkVRPyO6VmLzSkNq0/8HXrN7F1C2KVobAiEAjkXVcfuHDpsPPt6G
dPfToLN4dle782ZPsIVBFLjfLJ8=
-----END CERTIFICATE-----''';

  static const String keyPem = '''-----BEGIN PRIVATE KEY-----
MEECAQAwEwYHKoZIzj0CAQYIKoZIzj0DAQcEJzAlAgEBBCB7izHcDfAf3R8toZ6l
jN1xZwQ+UApkEELyABVdJqZlfw==
-----END PRIVATE KEY-----''';

  static SecurityContext? _ctx;

  static SecurityContext serverContext() {
    final c = _ctx;
    if (c != null) return c;
    final ctx = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(certPem))
      ..usePrivateKeyBytes(utf8.encode(keyPem));
    _ctx = ctx;
    return ctx;
  }

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), '');

  /// onBadCertificate callback for clients: accept only our certificate.
  static bool accept(X509Certificate cert) {
    try {
      return _norm(cert.pem) == _norm(certPem);
    } catch (_) {
      return false;
    }
  }
}
