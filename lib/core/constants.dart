/// Global constants shared by every layer of Turbo Share.
const String kAppName = 'Turbo Share';

/// Control connection (plain TCP).
const int kPort = 48620;

/// UDP auto-discovery (broadcast + multicast).
const int kDiscoveryPort = 48621;

/// High-speed data connections (plain TCP), served by the worker isolates.
const int kDataPort = 48622;

/// Control connection (TLS).
const int kTlsPort = 48623;

/// High-speed data connections (TLS).
const int kDataTlsPort = 48624;

/// First port tried by the WebShare (browser) server. Up to +9 is tried.
const int kWebPort = 48630;

/// Multicast group used for discovery (in addition to broadcast).
const String kMulticastGroup = '239.255.48.62';

const String kMagic = 'TURBOSHARE3';
const int kProtocolVersion = 3;

/// Files are split into chunks of this size and sent over parallel streams.
const int kChunkSize = 4 * 1024 * 1024;

/// Size of each disk read / socket write inside the data engine.
const int kIoBlock = 1024 * 1024;
