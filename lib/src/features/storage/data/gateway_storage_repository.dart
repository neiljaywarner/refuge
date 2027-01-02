import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../core/sync/secure_origin.dart';
import '../../feedback/data/feature_voting_repository.dart';
import 'storage_repository.dart';

/// Raised when a self-hosted media storage request fails validation or HTTP upload.
///
/// Messages must never contain bearer tokens, cookies, or authorization headers.
final class GatewayStorageException implements Exception {
  const GatewayStorageException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode == null
      ? 'GatewayStorageException: $message'
      : 'GatewayStorageException($statusCode): $message';
}

/// Self-hosted HTTPS media storage repository targeting the RackNerd media
/// gateway (`POST /api/media/upload`, `DELETE /api/media`).
///
/// Removes the Firebase Cloud Storage billing blocker for non-production builds
/// opted in via `--dart-define=STORAGE_BACKEND=gateway` (Part of #1247, #999).
class GatewayStorageRepository implements StorageRepository {
  GatewayStorageRepository({
    required this.gatewayBaseUrl,
    required this.getAuthToken,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _baseUri = _validatedBaseUri(gatewayBaseUrl),
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  /// Base origin serving `/api/media/upload` and `/api/media`.
  final String gatewayBaseUrl;

  /// Supplies a bearer token for authenticated uploads and deletes.
  final Future<String?> Function() getAuthToken;

  /// Per-request HTTP timeout.
  final Duration requestTimeout;

  static const int maxAvatarBytes = 5 * 1024 * 1024;
  static const int maxMediaBytes = 10 * 1024 * 1024;

  static const Map<String, String> _imageMimeByExt = {
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.webp': 'image/webp',
    '.gif': 'image/gif',
  };

  static const Map<String, String> _logMimeByExt = {
    '.log': 'text/plain',
    '.txt': 'text/plain',
    '.json': 'application/json',
  };

  final Uri _baseUri;
  final http.Client _httpClient;
  final bool _ownsClient;

  static Uri _validatedBaseUri(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !isSecureSyncOriginUri(uri)) {
      throw ArgumentError.value(
        raw,
        'gatewayBaseUrl',
        'Media gateway origin must use https:// (or http:// on loopback).',
      );
    }
    return uri;
  }

  /// Releases the internal HTTP client if owned by this repository.
  void close() {
    if (_ownsClient) _httpClient.close();
  }

  @override
  BackendTarget get target => BackendTarget.appwrite;

  @override
  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String filename,
  }) => _upload(
    category: 'avatar',
    pathPrefix: 'avatars/$userId',
    bytes: bytes,
    filename: filename,
    maxBytes: maxAvatarBytes,
    allowedMimeByExt: _imageMimeByExt,
  );

  @override
  Future<String> uploadPostMedia({
    required String spaceSlug,
    required Uint8List bytes,
    required String filename,
  }) => _upload(
    category: 'post_media',
    pathPrefix: 'spaces/$spaceSlug',
    bytes: bytes,
    filename: filename,
    maxBytes: maxMediaBytes,
    allowedMimeByExt: _imageMimeByExt,
  );

  @override
  Future<String> uploadFeedbackAttachment({required Uint8List bytes, required String filename}) =>
      _upload(
        category: 'feedback_attachment',
        pathPrefix: 'feedback/attachments',
        bytes: bytes,
        filename: filename,
        maxBytes: maxMediaBytes,
        allowedMimeByExt: _imageMimeByExt,
      );

  @override
  Future<String> uploadDiagnosticLogs({required Uint8List bytes, required String filename}) =>
      _upload(
        category: 'diagnostic_log',
        pathPrefix: 'diagnostics/logs',
        bytes: bytes,
        filename: filename,
        maxBytes: maxMediaBytes,
        allowedMimeByExt: _logMimeByExt,
      );

  @override
  Future<void> deleteMedia(String downloadUrl) async {
    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || !isSecureSyncOriginUri(uri)) {
      throw const GatewayStorageException('Refusing to delete an invalid media URL.');
    }
    final token = await _requireToken();
    final endpoint = _baseUri.resolve('/api/media').replace(queryParameters: {'url': downloadUrl});
    final response = await _httpClient
        .delete(endpoint, headers: {'Authorization': 'Bearer $token'})
        .timeout(requestTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GatewayStorageException(
        'Media deletion failed with HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<String> _upload({
    required String category,
    required String pathPrefix,
    required Uint8List bytes,
    required String filename,
    required int maxBytes,
    required Map<String, String> allowedMimeByExt,
  }) async {
    final sanitizedName = filename.trim();
    if (sanitizedName.isEmpty || sanitizedName.contains('..') || sanitizedName.contains('/')) {
      throw const GatewayStorageException('Invalid media filename.');
    }
    if (bytes.isEmpty) {
      throw const GatewayStorageException('Cannot upload an empty file.');
    }
    if (bytes.length > maxBytes) {
      final maxMb = (maxBytes / (1024 * 1024)).round();
      throw GatewayStorageException('File exceeds the $maxMb MiB upload limit.');
    }

    final dotIndex = sanitizedName.lastIndexOf('.');
    final ext = dotIndex == -1 ? '' : sanitizedName.substring(dotIndex).toLowerCase();
    final contentType = allowedMimeByExt[ext];
    if (contentType == null) {
      throw GatewayStorageException('Unsupported file type: "$ext".');
    }

    final token = await _requireToken();
    final endpoint = _baseUri.resolve('/api/media/upload');
    final payload = jsonEncode({
      'category': category,
      'path': '$pathPrefix/$sanitizedName',
      'filename': sanitizedName,
      'contentType': contentType,
      'contentBase64': base64Encode(bytes),
    });

    final response = await _httpClient
        .post(
          endpoint,
          headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          body: payload,
        )
        .timeout(requestTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GatewayStorageException(
        'Media upload failed with HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }

    final decoded = _tryDecodeJson(response.body);
    final url = decoded?['url'];
    if (url is! String || !isSecureSyncOriginUri(Uri.tryParse(url) ?? Uri())) {
      throw const GatewayStorageException('Gateway returned an invalid media URL.');
    }
    return url;
  }

  /// Returns a bearer the media gateway can verify.
  ///
  /// `/api/media` verifies an HS256 PowerSync JWT (`aud: powersync`), the same
  /// token `/batch` checks. A Firebase ID token is RS256, so sending one is a
  /// token-type mismatch and always answers 401. When a caller supplies a
  /// Firebase ID token, exchange it at `POST /api/auth/token` for the sync JWT.
  Future<String> _requireToken() async {
    final token = (await getAuthToken())?.trim();
    if (token == null || token.isEmpty) {
      throw const GatewayStorageException('Sign in is required to upload media.', statusCode: 401);
    }
    if (!_isFirebaseIdToken(token)) return token;
    return _exchangeFirebaseIdToken(token);
  }

  static bool _isFirebaseIdToken(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    try {
      final header = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[0]))));
      if (header is Map && header['alg'] == 'RS256') return true;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final issuer = payload is Map ? payload['iss'] : null;
      return issuer is String && issuer.startsWith('https://securetoken.google.com/');
    } on FormatException {
      return false;
    }
  }

  Future<String> _exchangeFirebaseIdToken(String idToken) async {
    final response = await _httpClient
        .post(
          _baseUri.resolve('/api/auth/token'),
          headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
          body: jsonEncode({'firebaseIdToken': idToken}),
        )
        .timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw GatewayStorageException(
        'Could not exchange the sign-in token for a media upload token.',
        statusCode: response.statusCode,
      );
    }
    final exchanged = _tryDecodeJson(response.body)?['token'];
    if (exchanged is! String || exchanged.trim().isEmpty) {
      throw const GatewayStorageException(
        'Token exchange returned no media upload token.',
        statusCode: 502,
      );
    }
    return exchanged.trim();
  }

  Map<String, Object?>? _tryDecodeJson(String body) {
    try {
      final parsed = jsonDecode(body);
      return parsed is Map<String, Object?> ? parsed : null;
    } on FormatException {
      return null;
    }
  }
}
