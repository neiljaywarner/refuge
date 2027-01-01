/// Storage backend switch for media uploads (Part of #1247, #999).
///
/// Production and unset builds stay on [StorageBackendMode.firebase] until
/// self-hosted RackNerd media gateway cutover is complete.
enum StorageBackendMode { firebase, gateway }

/// Compile-time `STORAGE_BACKEND` value. Empty / unknown → Firebase.
const String kStorageBackendDefine = String.fromEnvironment(
  'STORAGE_BACKEND',
  defaultValue: 'firebase',
);

/// Optional self-hosted media gateway origin (`--dart-define=MEDIA_GATEWAY_URL=`).
const String kMediaGatewayUrlDefine = String.fromEnvironment('MEDIA_GATEWAY_URL', defaultValue: '');

/// Resolves the media storage backend. [isProduction] locks Firebase.
StorageBackendMode resolveStorageBackendMode({required String define, required bool isProduction}) {
  if (isProduction) return .firebase;
  return switch (define.trim().toLowerCase()) {
    'gateway' => .gateway,
    _ => .firebase,
  };
}
