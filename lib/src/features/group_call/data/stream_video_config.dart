/// Secret-free Stream Video credential contract (#874).
///
/// Reads names only from compile-time dart-defines or an injected map.
/// Missing or blank values mean calls stay disabled. This type never throws
/// and never prints key or secret material.
///
/// The Flutter client may receive [STREAM_API_KEY] (and optional
/// [STREAM_APP_ID]) plus a server-minted user token. [STREAM_API_SECRET] is
/// server-only: [fromDefines] never reads it, so a client bundle cannot bake
/// the secret in. Operators keep the secret in function secrets or a local
/// process environment, never in git.
class const StreamVideoConfig({
  final String apiKey = '',
  final String apiSecret = '',
  final String appId = '',
}) {
  /// Public Stream API key. Safe to ship to a client after a mint.
  static const apiKeyName = 'STREAM_API_KEY';

  /// Server-only HMAC secret. Never a Flutter dart-define.
  static const apiSecretName = 'STREAM_API_SECRET';

  /// Optional Stream app id when the dashboard shows one besides the key.
  static const appIdName = 'STREAM_APP_ID';

  static const _definedApiKey = String.fromEnvironment(apiKeyName);
  static const _definedAppId = String.fromEnvironment(appIdName);

  /// Unconfigured default. Calls stay disabled.
  static const empty = StreamVideoConfig();

  /// Compile-time dart-defines for a client build.
  ///
  /// Reads [STREAM_API_KEY] and [STREAM_APP_ID] only. [STREAM_API_SECRET] is
  /// ignored even if a mistaken define is present.
  static StreamVideoConfig fromDefines() =>
      StreamVideoConfig(apiKey: _definedApiKey, appId: _definedAppId).trimmed;

  /// Reads the three names from [environment], such as a test map or process env.
  ///
  /// Unknown keys are ignored. Null-like absence and blank strings disable calls.
  static StreamVideoConfig fromMap(Map<String, String> environment) => StreamVideoConfig(
    apiKey: environment[apiKeyName] ?? '',
    apiSecret: environment[apiSecretName] ?? '',
    appId: environment[appIdName] ?? '',
  ).trimmed;

  /// Copy with leading and trailing whitespace removed.
  StreamVideoConfig get trimmed =>
      StreamVideoConfig(apiKey: apiKey.trim(), apiSecret: apiSecret.trim(), appId: appId.trim());

  /// True when a non-empty API key is present. The secret is not required here
  /// because the client joins with [apiKey] plus a server-minted token.
  bool get isConfigured => apiKey.trim().isNotEmpty;

  /// True when a server process also has the HMAC secret.
  bool get isServerConfigured => isConfigured && apiSecret.trim().isNotEmpty;

  /// True when an optional app id was supplied.
  bool get hasAppId => appId.trim().isNotEmpty;

  /// Presence flags only. Never includes key, secret, or app-id values.
  @override
  String toString() =>
      'StreamVideoConfig(isConfigured: $isConfigured, '
      'isServerConfigured: $isServerConfigured, hasAppId: $hasAppId)';
}
