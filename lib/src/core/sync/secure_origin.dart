/// HTTPS-or-loopback origin checks shared by the sync endpoint config, the gateway
/// connector, and the startup bootstrap, so the three checks cannot drift apart.
library;

/// True when [value] parses as an HTTPS origin, or HTTP on loopback for local QA.
///
/// Malformed input and origins without a host return false.
bool isSecureSyncOrigin(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && isSecureSyncOriginUri(uri);
}

/// True when [uri] is an HTTPS origin, or HTTP on loopback for local QA.
bool isSecureSyncOriginUri(Uri uri) {
  if (uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  final loopback = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  return uri.scheme == 'https' || (uri.scheme == 'http' && loopback);
}
