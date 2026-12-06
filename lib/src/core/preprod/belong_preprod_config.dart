/// Preprod RackNerd API for Belong. Off unless the build asks for it, and
/// never on the production flavor. Appwrite remains the default.
///
/// `--dart-define=BELONG_PREPROD_SERVERPOD=true`
/// `--dart-define=BELONG_PREPROD_API_URL=https://belong-preprod.refugesite.com`
/// `--dart-define=BELONG_PREPROD_API_TOKEN=` (optional shared header)
class const BelongPreprodConfig({
  required final bool enabled,
  required final String apiUrl,
  required final String apiToken,
  required final String flavorSlug,
}) {
  static const fromEnvironment = BelongPreprodConfig(
    enabled: bool.fromEnvironment('BELONG_PREPROD_SERVERPOD', defaultValue: false),
    apiUrl: String.fromEnvironment('BELONG_PREPROD_API_URL', defaultValue: ''),
    apiToken: String.fromEnvironment('BELONG_PREPROD_API_TOKEN', defaultValue: ''),
    flavorSlug: String.fromEnvironment('FLAVOR', defaultValue: 'dev'),
  );

  /// True only for a non-production flavor with an https, or loopback http, URL.
  bool get active {
    if (!enabled || flavorSlug.trim().toLowerCase() == 'prod') return false;
    return endpoint != null;
  }

  Uri? get endpoint => _parse(apiUrl);

  Uri? uri(String path) {
    final base = endpoint;
    if (base == null) return null;
    final suffix = path.startsWith('/') ? path : '/$path';
    return base.replace(path: suffix);
  }

  Uri? get sessionAuditUri => active ? uri('/api/v1/session-audit') : null;

  Map<String, String> get headers => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    if (apiToken.trim().isNotEmpty) 'X-Belong-Preprod-Token': apiToken.trim(),
  };
}

bool get belongPreprodActive => BelongPreprodConfig.fromEnvironment.active;

Uri? _parse(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty || uri.host.contains('@')) return null;
  if (uri.scheme == 'https') return _origin(uri);
  final host = uri.host.toLowerCase();
  final loopback = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  if (uri.scheme == 'http' && loopback) return _origin(uri);
  return null;
}

Uri _origin(Uri uri) {
  return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null);
}
