import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/config/storage_backend_mode.dart';
import '../../../core/sync/feature_votes_powersync_bootstrap.dart'
    show resolveFeatureVotesSyncEndpointConfig;
import '../../feedback/application/feedback_attachment_ref.dart';
import '../../feedback/data/feature_voting_repository.dart';
import 'gateway_session_token.dart';
import 'gateway_storage_repository.dart';

/// Pluggable storage repository seam supporting:
/// - Firebase Cloud Storage (Production uploads)
/// - In-Memory Storage (Fast, deterministic BDD and widget tests)
abstract interface class StorageRepository {
  BackendTarget get target;

  /// Uploads a member profile avatar image and returns the download URL.
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String filename,
  });

  /// Uploads media for posts, reflections, or memes and returns the download URL.
  Future<String> uploadPostMedia({
    required String spaceSlug,
    required Uint8List bytes,
    required String filename,
  });

  /// Uploads feedback attachment screenshot and returns the download URL.
  Future<String> uploadFeedbackAttachment({required Uint8List bytes, required String filename});

  /// Uploads diagnostic session logs / replay dump and returns the download URL.
  Future<String> uploadDiagnosticLogs({required Uint8List bytes, required String filename});

  /// Deletes a previously uploaded media asset.
  Future<void> deleteMedia(String downloadUrl);
}

/// Deterministic, zero-network in-memory storage repository for unit and BDD tests.
class InMemoryStorageRepository implements StorageRepository {
  final Map<String, Uint8List> _storage = {};

  /// Paths whose bytes are held in this process.
  Iterable<String> get retainedPaths => _storage.keys;

  @override
  BackendTarget get target => BackendTarget.inMemory;

  @override
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String filename,
  }) async {
    final path = 'avatars/$userId/$filename';
    _storage[path] = bytes;
    return 'https://storage.belongonthespectrum.com/$path';
  }

  @override
  Future<String> uploadPostMedia({
    required String spaceSlug,
    required Uint8List bytes,
    required String filename,
  }) async {
    final path = 'spaces/$spaceSlug/$filename';
    _storage[path] = bytes;
    return 'https://storage.belongonthespectrum.com/$path';
  }

  @override
  Future<String> uploadFeedbackAttachment({
    required Uint8List bytes,
    required String filename,
  }) async {
    final path = 'feedback/attachments/$filename';
    _storage[path] = bytes;
    return FeedbackAttachmentRef.localHandoff(filename);
  }

  @override
  Future<String> uploadDiagnosticLogs({required Uint8List bytes, required String filename}) async {
    final path = 'diagnostics/logs/$filename';
    _storage[path] = bytes;
    return 'https://storage.belongonthespectrum.com/$path';
  }

  @override
  Future<void> deleteMedia(String downloadUrl) async {
    _storage.removeWhere((key, _) => downloadUrl.endsWith(key));
  }
}

/// Production Firebase Cloud Storage repository seam.
class FirebaseStorageRepository implements StorageRepository {
  FirebaseStorageRepository({InMemoryStorageRepository? fallback})
    : _fallback = fallback ?? InMemoryStorageRepository();

  final InMemoryStorageRepository _fallback;

  /// Guard flag: When Spark plan has no default GCS bucket, custom photo binary uploads
  /// must be explicitly enabled via --dart-define=FIREBASE_STORAGE_ENABLED=true
  static const bool isStorageEnabled = bool.fromEnvironment(
    'FIREBASE_STORAGE_ENABLED',
    defaultValue: false,
  );

  @override
  BackendTarget get target => BackendTarget.firebase;

  @override
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String filename,
  }) async {
    if (!isStorageEnabled) {
      throw UnsupportedError(
        'Custom photo uploads are paused while cloud storage is provisioning. '
        'You can continue with your initials avatar or try again later.',
      );
    }
    return _fallback.uploadAvatar(userId: userId, bytes: bytes, filename: filename);
  }

  @override
  Future<String> uploadPostMedia({
    required String spaceSlug,
    required Uint8List bytes,
    required String filename,
  }) async {
    if (!isStorageEnabled) {
      throw UnsupportedError(
        'Media upload is temporarily paused. Please use preset artwork or text reflections.',
      );
    }
    return _fallback.uploadPostMedia(spaceSlug: spaceSlug, bytes: bytes, filename: filename);
  }

  @override
  Future<String> uploadFeedbackAttachment({
    required Uint8List bytes,
    required String filename,
  }) async => _fallback.uploadFeedbackAttachment(bytes: bytes, filename: filename);

  @override
  Future<String> uploadDiagnosticLogs({required Uint8List bytes, required String filename}) async {
    if (!isStorageEnabled) {
      throw UnsupportedError(
        'Diagnostic log upload is paused while cloud storage is provisioning.',
      );
    }
    return _fallback.uploadDiagnosticLogs(bytes: bytes, filename: filename);
  }

  @override
  Future<void> deleteMedia(String downloadUrl) async {
    await _fallback.deleteMedia(downloadUrl);
  }
}

final storageBackendTargetProvider = Provider<BackendTarget>((ref) => BackendTarget.firebase);

final storageBackendModeProvider = Provider<StorageBackendMode>(
  (ref) => resolveStorageBackendMode(
    define: kStorageBackendDefine,
    isProduction: ref.watch(appFlavorProvider).isProduction,
  ),
);

final mediaGatewayUrlProvider = Provider<String>((ref) => kMediaGatewayUrlDefine);

/// Supplies the bearer token for gateway media uploads.
///
/// Returns the gateway session JWT (the PowerSync sync JWT) that the rest of the
/// pre-prod app already uses, never a Firebase ID token (#1306). Override it in
/// tests to inject a fixed token.
final storageAuthTokenProvider = Provider<Future<String?> Function()>((ref) {
  final gatewayUrl = ref.watch(mediaGatewayUrlProvider).trim();
  final syncGatewayUrl = resolveFeatureVotesSyncEndpointConfig(flavor: ref.watch(appFlavorProvider))
      ?.gatewayBaseUrl;
  final source = RefugeGatewaySessionTokenSource(
    gatewayBaseUrl: gatewayUrl.isNotEmpty ? gatewayUrl : (syncGatewayUrl ?? ''),
  );
  ref.onDispose(source.close);
  return source.call;
});

final storageRepositoryProvider = Provider<StorageRepository>((ref) {
  final mode = ref.watch(storageBackendModeProvider);
  final gatewayUrl = ref.watch(mediaGatewayUrlProvider).trim();
  if (mode == StorageBackendMode.gateway && gatewayUrl.isNotEmpty) {
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gatewayUrl,
      getAuthToken: ref.watch(storageAuthTokenProvider),
    );
    ref.onDispose(repo.close);
    return repo;
  }
  if (mode == StorageBackendMode.gateway) {
    AppLogger.warning(
      '[Media] STORAGE_BACKEND=gateway but MEDIA_GATEWAY_URL is empty; '
      'falling back to Firebase Storage, so uploads will not reach /api/media.',
    );
  }
  final target = ref.watch(storageBackendTargetProvider);
  return switch (target) {
    BackendTarget.inMemory => InMemoryStorageRepository(),
    BackendTarget.firebase => FirebaseStorageRepository(),
    _ => InMemoryStorageRepository(),
  };
});
