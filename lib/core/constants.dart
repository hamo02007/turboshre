/// Global constants shared by every layer of Turbo Share.
const String kAppName = 'Turbo Share';

/// Plain TCP port (control + data connections).
const int kPort = 48620;

/// UDP port for auto-discovery (broadcast + multicast).
const int kDiscoveryPort = 48621;

/// TLS (encrypted) TCP port.
const int kTlsPort = 48623;

/// First port tried by the WebShare (browser) server. Up to +9 is tried.
const int kWebPort = 48630;

/// Multicast group used for discovery (in addition to broadcast).
const String kMulticastGroup = '239.255.48.62';

const String kMagic = 'TURBOSHARE2';
const int kProtocolVersion = 2;

/// Files are split into chunks of this size and sent over parallel streams.
const int kChunkSize = 4 * 1024 * 1024;
