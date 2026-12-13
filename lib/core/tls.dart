import 'dart:convert';
import 'dart:io';

/// Encryption for the transfer channel (TLS 1.2/1.3 through BoringSSL,
/// hardware accelerated AES-GCM on most devices).
///
/// Every Turbo Share build ships the same certificate. The client accepts
/// only this exact certificate (pinning), so traffic is encrypted and can't
/// be read by other devices on the same Wi-Fi / hotspot.
class TurboTls {
  static const String certPem = '''-----BEGIN CERTIFICATE-----
MIIBkDCCATWgAwIBAgIUUuuItOjNooMqhk0o/KxOE3LNXy4wCgYIKoZIzj0EAwIw
HDEaMBgGA1UEAwwRdHVyYm8tc2hhcmUubG9jYWwwIBcNMjYxMjEzMjAwNjA3WhgP
MjEyNjExMTkyMDA2MDdaMBwxGjAYBgNVBAMMEXR1cmJvLXNoYXJlLmxvY2FsMFkw
EwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE1ot/nilJdGBFCTpe+4K7/ybYeVDeb137
E3qC9aJdOBupsXK23S4m2JmQ0iiq2/9iySQt3zHiuJ0T9P3/IIQhv6NTMFEwHQYD
VR0OBBYEFCgH5skAPaQvb/YX7du9L3vdtW6XMB8GA1UdIwQYMBaAFCgH5skAPaQv
b/YX7du9L3vdtW6XMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSQAwRgIh
AMCtElGe+VM+d5bS4AVde9i7MLviIoGM6zparlPEX2CeAiEA9tO53ZehiF+0Ql6H
bXfqp6AV7Q+J+ebCHxREvpe+gt0=
-----END CERTIFICATE-----''';

  static const String keyPem = '''-----BEGIN PRIVATE KEY-----
MEECAQAwEwYHKoZIzj0CAQYIKoZIzj0DAQcEJzAlAgEBBCBXRjazd48w95EgYzbL
x9Wdeb1Pqkf+79xS1hOTP8aEGw==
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

  /// onBadCertificate callback for the client: accept only our certificate.
  static bool accept(X509Certificate cert) {
    try {
      return _norm(cert.pem) == _norm(certPem);
    } catch (_) {
      return false;
    }
  }
}
