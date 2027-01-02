import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:powersync/powersync.dart';

import 'secure_origin.dart';

/// Token exchange failed. Messages never include credential values.
class const GatewayAuthException(final int statusCode, final String message) implements Exception {
  @override
  String toString() => 'GatewayAuthException($statusCode): $message';
}

/// One queued row inside a refused `/batch` transaction.
class const GatewayUploadCrud({
  required final String table,
  required final String id,
  required final String op,
  final String content = '',
  final String? postId,
  final String? authorId,
  final String? spaceKey,
});

/// Terminal gateway refusal of a queued upload.
///
/// [featureIds] keeps the historical name. It lists every refused row id,
/// including posts and comments, not only feature votes.
class const GatewayUploadFailure({
  required final int statusCode,
  required final List<String> featureIds,
  final List<GatewayUploadCrud> entries = const [],
});

/// Raised after a terminal `/batch` refusal so callers can tell it from 2xx delivery.
class const GatewayUploadRejectedException(final GatewayUploadFailure failure)
    implements Exception {
  @override
  String toString() =>
      'GatewayUploadRejectedException(${failure.statusCode}): POST /batch refused the queued vote';
}

/// Uploads queued local writes through the sync gateway.
///
/// `fetchCredentials()` posts a Firebase ID token to `POST /api/auth/token`.
/// `uploadData()` drains `ps_crud` and posts `feature_votes` and `belong_saved_posts`
/// ops to `POST /batch`. A conclusive reject is surfaced and
/// completes the transaction so it cannot block later uploads. Bookmarks only
/// reach this queue once `refugeSyncSchemaFor` marks the server as ready.
class GatewayPowerSyncConnector extends PowerSyncBackendConnector {
  GatewayPowerSyncConnector({
    required this.gatewayBaseUrl,
    required this.powerSyncUrl,
    required this.getIdToken,
    this.demoToken,
    this.renewDemoToken,
    this.onDemoSessionExpired,
    this.demoClock,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 15),
    this.onUploadRejected,
    this.onUploadConfirmed,
    this.expectedOwnerUid,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  /// Origin serving `POST /api/auth/token` and `POST /batch`.
  final String gatewayBaseUrl;

  /// Sync service origin returned as the PowerSync credentials endpoint.
  final String powerSyncUrl;

  /// Per-request HTTP timeout.
  final Duration requestTimeout;

  /// Returns the signed-in Firebase ID token, or `null` when signed out.
  final Future<String?> Function() getIdToken;

  /// Returns a gateway-minted demo JWT used as-is, skipping the Firebase
  /// `POST /api/auth/token` exchange. `null` outside a pre-prod demo session.
  final String? Function()? demoToken;

  /// Asks `POST /api/auth/demo-token` for a fresh demo JWT. `null` when renewal fails.
  final Future<String?> Function()? renewDemoToken;

  /// Called when an expired demo JWT cannot be renewed, so the session can be cleared.
  final void Function()? onDemoSessionExpired;

  /// Clock used to decide whether a demo JWT is expired or inside the refresh skew.
  final DateTime Function()? demoClock;

  /// Renew a demo JWT this long before `exp`, so PowerSync does not reuse an expired token.
  static const demoRefreshSkew = Duration(seconds: 60);

  /// Optional sink for a terminal upload refusal.
  final void Function(GatewayUploadFailure failure)? onUploadRejected;

  /// Optional sink for a later 2xx upload after a previous refusal.
  final void Function()? onUploadConfirmed;
  final http.Client _httpClient;
  final bool _ownsClient;
  final String? expectedOwnerUid;

  final _uploadCancellation = Completer<void>();
  final _activeUploads = <Completer<void>>{};

  /// Whether any upload through this connector is still using the database.
  bool get hasActiveUploads => _activeUploads.isNotEmpty;

  /// Cancels uploads and waits until they have released their upload leases.
  ///
  /// Queued transactions that were not completed stay in the database for a
  /// later upload. The connector cannot upload again after cancellation.
  Future<void> cancelUploads() async {
    if (!_uploadCancellation.isCompleted) _uploadCancellation.complete();
    await Future.wait([for (final upload in _activeUploads) upload.future]);
  }

  void _checkUploadActive() {
    if (_uploadCancellation.isCompleted) {
      throw const GatewayAuthException(409, 'Upload cancelled during shutdown');
    }
  }

  Future<T> _awaitUpload<T>(Future<T> operation) {
    if (_uploadCancellation.isCompleted) {
      operation.ignore();
      return Future<T>.error(const GatewayAuthException(409, 'Upload cancelled during shutdown'));
    }
    return Future.any<T>([
      operation,
      _uploadCancellation.future.then<T>(
        (_) => throw const GatewayAuthException(409, 'Upload cancelled during shutdown'),
      ),
    ]);
  }

  Future<void> _trackUpload(Future<void> Function() action) async {
    final done = Completer<void>();
    _activeUploads.add(done);
    try {
      _checkUploadActive();
      await action();
    } finally {
      _activeUploads.remove(done);
      done.complete();
    }
  }

  /// True only after the latest `/batch` upload received a 2xx response.
  var lastUploadConfirmed = false;

  /// Latest terminal refusal, or `null` after confirmed delivery or before any upload.
  GatewayUploadFailure? lastUploadFailure;

  /// Local tables whose queued writes are posted to `POST /batch`.
  static const _uploadTables = {
    'feature_votes',
    'belong_saved_posts',
    'belong_posts',
    'belong_comments',
    'direct_messages',
  };

  static const _conclusiveRejects = {400, 403, 409, 413, 422};

  Uri _endpoint(String path) {
    final trimmed = gatewayBaseUrl.endsWith('/')
        ? gatewayBaseUrl.substring(0, gatewayBaseUrl.length - 1)
        : gatewayBaseUrl;
    final suffix = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$trimmed$suffix');
  }

  void _requireSecureGateway() {
    if (!isSecureSyncOrigin(gatewayBaseUrl)) {
      throw const GatewayAuthException(400, 'Gateway origin must use HTTPS');
    }
  }

  @override
  Future<PowerSyncCredentials?> fetchCredentials() {
    if (_uploadCancellation.isCompleted) return Future.value();
    // The SDK disconnects only after its credential request returns, so shutdown
    // must interrupt credential retrieval as well as uploads.
    return _awaitUpload(_fetchCredentials());
  }

  Future<PowerSyncCredentials?> _fetchCredentials() async {
    final demo = demoToken?.call()?.trim();
    if (demo != null && demo.isNotEmpty) {
      _requireSecureGateway();
      final resolved = await _resolveDemoToken(demo);
      if (resolved == null) return null;
      return PowerSyncCredentials(
        endpoint: powerSyncUrl,
        token: resolved,
        userId: 'demo-preprod-member',
        expiresAt: PowerSyncCredentials.getExpiryDate(resolved),
      );
    }
    final idToken = (await getIdToken().timeout(requestTimeout))?.trim();
    if (idToken == null || idToken.isEmpty) return null;
    _requireSecureGateway();

    final response = await _httpClient
        .post(
          _endpoint('/api/auth/token'),
          headers: const {'content-type': 'application/json', 'accept': 'application/json'},
          body: jsonEncode({'firebaseIdToken': idToken}),
        )
        .timeout(requestTimeout);

    if (response.statusCode != 200) {
      throw GatewayAuthException(
        response.statusCode,
        'POST /api/auth/token failed with HTTP ${response.statusCode}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const GatewayAuthException(502, 'Unexpected token response shape');
    }
    final token = decoded['token'];
    if (token is! String || token.isEmpty) {
      throw const GatewayAuthException(502, 'Missing sync JWT in token response');
    }
    final user = decoded['user'];
    final userId = user is Map ? user['id'] as String? : null;
    return PowerSyncCredentials(
      endpoint: powerSyncUrl,
      token: token,
      userId: userId,
      expiresAt: PowerSyncCredentials.getExpiryDate(token),
    );
  }

  /// Returns a demo JWT that is still valid, renewing it before expiry.
  ///
  /// An expired JWT is never returned: PowerSync would reject it and call
  /// [fetchCredentials] again, which previously handed back the same token.
  Future<String?> _resolveDemoToken(String demo) async {
    final expiresAt = PowerSyncCredentials.getExpiryDate(demo);
    if (expiresAt == null) return demo;
    final now = (demoClock ?? DateTime.now)().toUtc();
    final refreshAt = expiresAt.toUtc().subtract(demoRefreshSkew);
    if (now.isBefore(refreshAt)) return demo;

    final renewed = await _renewDemoToken();
    // Renewal takes time, so judge expiry by the clock after it completes.
    final checkedAt = (demoClock ?? DateTime.now)().toUtc();
    if (renewed != null && renewed.isNotEmpty) {
      final renewedExpiry = PowerSyncCredentials.getExpiryDate(renewed);
      if (renewedExpiry == null || renewedExpiry.toUtc().isAfter(checkedAt)) return renewed;
    }
    if (checkedAt.isBefore(expiresAt.toUtc())) return demo;
    onDemoSessionExpired?.call();
    return null;
  }

  Future<String?> _renewDemoToken() async {
    final renew = renewDemoToken;
    if (renew == null) return null;
    try {
      return (await renew().timeout(requestTimeout))?.trim();
    } on Exception {
      return null;
    }
  }

  // 31-bit bound: on JavaScript `1 << 32` is 0, and `Random().nextInt(0)` throws a RangeError.
  static final _lockHolder =
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(uploadLockRandomBound)}';
  static var _lockCounter = 0;

  /// Databases whose `sync_upload_lock` table this isolate already created.
  static final _lockTablesReady = Expando<bool>('sync_upload_lock ready');

  static Future<void> _ensureUploadLockTable(
    PowerSyncDatabase database,
    void Function() checkActive,
  ) async {
    checkActive();
    if (_lockTablesReady[database] ?? false) return;
    await database.execute(
      'CREATE TABLE IF NOT EXISTS sync_upload_lock '
      '(id INTEGER PRIMARY KEY NOT NULL, holder TEXT, expires_at INTEGER NOT NULL DEFAULT 0)',
    );
    _lockTablesReady[database] = true;
  }

  /// Claims the cross-tab upload lock stored in the shared database.
  ///
  /// Browser tabs share one database, and on web the shared sync worker uploads
  /// through whichever tab connected first. The tab that owns the queue may
  /// upload it directly, so every upload path takes this lock first.
  static Future<String?> _claimUploadLock(
    PowerSyncDatabase database,
    void Function() checkActive,
  ) async {
    await _ensureUploadLockTable(database, checkActive);
    final holder = '$_lockHolder-${_lockCounter++}';
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.execute(
      'INSERT OR IGNORE INTO sync_upload_lock (id, holder, expires_at) VALUES (1, NULL, 0)',
    );
    checkActive();
    await database.execute(
      'UPDATE sync_upload_lock SET holder = ?, expires_at = ? '
      'WHERE id = 1 AND (holder IS NULL OR expires_at < ?)',
      [holder, now + _uploadLockLease.inMilliseconds, now],
    );
    final row = await database.getOptional('SELECT holder FROM sync_upload_lock WHERE id = 1');
    return row?['holder'] == holder ? holder : null;
  }

  /// Extends [holder]'s lease. Returns false when another uploader took the lock.
  static Future<bool> _renewUploadLock(
    PowerSyncDatabase database,
    String holder,
    void Function() checkActive,
  ) async {
    final expires = DateTime.now().millisecondsSinceEpoch + _uploadLockLease.inMilliseconds;
    await database.execute(
      'UPDATE sync_upload_lock SET expires_at = ? WHERE id = 1 AND holder = ?',
      [expires, holder],
    );
    checkActive();
    final row = await database.getOptional('SELECT holder FROM sync_upload_lock WHERE id = 1');
    return row?['holder'] == holder;
  }

  static Future<void> _releaseUploadLock(PowerSyncDatabase database, String holder) =>
      database.execute(
        'UPDATE sync_upload_lock SET holder = NULL, expires_at = 0 WHERE id = 1 AND holder = ?',
        [holder],
      );

  static const _uploadLockLease = Duration(seconds: 30);

  /// Uploads queued writes that belong to [expectedOwnerUid] when another tab's
  /// connector is the one the shared sync worker calls.
  ///
  /// Does nothing while another member owns the queue, so it never uploads or
  /// discards rows queued by that member.
  Future<void> uploadOwnedQueue(PowerSyncDatabase database) => _trackUpload(() async {
    if (expectedOwnerUid != null) {
      final owner = (await database.getOptional('SELECT uid FROM sync_owner'))?['uid'];
      if (owner != expectedOwnerUid) return;
    }
    _checkUploadActive();
    if (await database.getNextCrudTransaction() == null) return;
    _checkUploadActive();
    await uploadData(database);
  });

  @override
  Future<void> uploadData(PowerSyncDatabase database) =>
      _trackUpload(() => _uploadLocked(database));

  Future<void> _uploadLocked(PowerSyncDatabase database) async {
    String? holder;
    for (var attempt = 0; holder == null; attempt++) {
      _checkUploadActive();
      holder = await _claimUploadLock(database, _checkUploadActive);
      if (holder != null) break;
      if (attempt >= 400) {
        throw const GatewayAuthException(409, 'Another tab is uploading the queue');
      }
      await _awaitUpload(Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    try {
      await _uploadTransactions(database, holder);
    } finally {
      await _releaseUploadLock(database, holder);
    }
  }

  /// Renews [holder]'s lease, or stops this upload when another uploader took the lock.
  Future<void> _requireUploadLock(PowerSyncDatabase database, String holder) async {
    _checkUploadActive();
    final renewed = await _renewUploadLock(database, holder, _checkUploadActive);
    _checkUploadActive();
    if (!renewed) {
      throw const GatewayAuthException(409, 'Another tab took over the upload lock');
    }
  }

  /// Completes [tx] only while [holder] still owns the lock, so a stale uploader never
  /// removes a transaction that the new holder has not finished uploading.
  Future<void> _completeIfHeld(
    PowerSyncDatabase database,
    String holder,
    CrudTransaction tx,
  ) async {
    await _requireUploadLock(database, holder);
    _checkUploadActive();
    await tx.complete();
  }

  Future<void> _uploadTransactions(PowerSyncDatabase database, String holder) async {
    while (true) {
      // Keep the lease alive across a long backlog, and stop if another tab took the lock.
      await _requireUploadLock(database, holder);
      final tx = await database.getNextCrudTransaction();
      _checkUploadActive();
      if (tx == null) break;
      final crud = [
        for (final entry in tx.crud)
          if (_uploadTables.contains(entry.table))
            {'op': entry.op.toJson(), 'table': entry.table, 'id': entry.id, 'opData': entry.opData},
      ];
      if (crud.isEmpty) {
        await _completeIfHeld(database, holder, tx);
        continue;
      }

      lastUploadConfirmed = false;
      _requireSecureGateway();
      final credentials = await _awaitUpload(getCredentialsCached());
      _checkUploadActive();
      if (credentials == null || credentials.token.isEmpty) {
        throw const GatewayAuthException(401, 'Not signed in for batch upload');
      }

      if (expectedOwnerUid != null) {
        final owner = (await database.getOptional('SELECT uid FROM sync_owner'))?['uid'];
        _checkUploadActive();
        if (owner != expectedOwnerUid) {
          throw const GatewayAuthException(409, 'Upload queue belongs to another member');
        }
      }
      // If the lease lapsed during credential retrieval and another
      // uploader sent this transaction and later ones, posting the saved copy now would
      // resend it out of order.
      await _requireUploadLock(database, holder);

      final response = await _awaitUpload(
        _httpClient
            .post(
              _endpoint('/batch'),
              headers: {
                'authorization': 'Bearer ${credentials.token}',
                'content-type': 'application/json',
                'accept': 'application/json',
              },
              body: jsonEncode({'crud': crud}),
            )
            .timeout(requestTimeout),
      );
      _checkUploadActive();

      if (response.statusCode >= 200 && response.statusCode < 300) {
        lastUploadConfirmed = true;
        lastUploadFailure = null;
        await _completeIfHeld(database, holder, tx);
        try {
          if (!_uploadCancellation.isCompleted) onUploadConfirmed?.call();
        } on Object {
          // Delivery already completed; a notification failure must not fail the upload.
        }
        continue;
      }
      if (_conclusiveRejects.contains(response.statusCode)) {
        final failure = GatewayUploadFailure(
          statusCode: response.statusCode,
          featureIds: [for (final item in crud) item['id']! as String],
          entries: [for (final item in crud) _crudFromUpload(item)],
        );
        lastUploadConfirmed = false;
        lastUploadFailure = failure;
        await _completeIfHeld(database, holder, tx);
        try {
          if (!_uploadCancellation.isCompleted) onUploadRejected?.call(failure);
        } on Object {
          // Surface the refusal even if the notification sink throws.
        }
        throw GatewayUploadRejectedException(failure);
      }
      if (response.statusCode == 401) invalidateCredentials();
      throw GatewayAuthException(
        response.statusCode,
        'POST /batch failed with HTTP ${response.statusCode}',
      );
    }
  }

  GatewayUploadCrud _crudFromUpload(Map<String, Object?> item) {
    final raw = item['opData'];
    final data = raw is Map ? Map<String, Object?>.from(raw) : const <String, Object?>{};
    return GatewayUploadCrud(
      table: item['table']! as String,
      id: item['id']! as String,
      op: item['op']! as String,
      content: _contentFromOpData(data['data']),
      postId: data['post_id'] as String?,
      authorId: data['author_id'] as String?,
      spaceKey: data['space_key'] as String?,
    );
  }

  String _contentFromOpData(Object? raw) {
    if (raw is! String || raw.isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['content'] is String) {
        return (decoded['content'] as String).trim();
      }
    } on Object {
      return '';
    }
    return '';
  }

  /// Closes the owned HTTP client, if one was created internally.
  void close() {
    if (_ownsClient) _httpClient.close();
  }
}

/// Largest exclusive bound passed to `Random().nextInt` for an upload-lock holder id.
///
/// Kept to 31 bits so it stays positive on the JavaScript web runtime.
const uploadLockRandomBound = 0x7fffffff;
