/// Belong QA / beta channel targets for Mux-backed video (#belong-qa).
class BelongQaMuxTargets {
  const BelongQaMuxTargets._();

  /// In-app label for the QA channel (feature parity checks vs production).
  static const String channelLabel = 'belong-beta';

  /// Hosted QA surface for belong-beta parity reviews.
  static const String hostingUrl = 'https://belong-qa.refugesite.com';
}

/// Whether this process may call the Mux HTTP API.
///
/// Requires both `MUX_TOKEN_ID` and `MUX_TOKEN_SECRET` in [environment].
/// Values are never logged.
bool muxApiCallsAllowed(Map<String, String> environment) {
  final id = environment['MUX_TOKEN_ID']?.trim();
  final secret = environment['MUX_TOKEN_SECRET']?.trim();
  return id != null && id.isNotEmpty && secret != null && secret.isNotEmpty;
}
