import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'models.dart';
import 'store.dart';
import 'tenant.dart';

class const HandlerResult(final int status, final Map<String, Object?> body);

typedef PushSender = Future<bool> Function({
  required String token,
  required String body,
  required bool quiet,
  required String schedule,
});

/// Returns the Firebase uid for a valid ID token, or null when it is refused.
typedef MemberTokenVerifier = Future<String?> Function(String idToken);

const memberRefused = '\u0000refused';

const belongPreprodOrigins = <String>{
  'https://dev-belongonthespectrum.web.app',
  'https://stg-belongonthespectrum.web.app',
  'https://qa-belongonthespectrum.web.app',
};

/// Dev, staging, and QA web origins, plus loopback. The production site is refused.
String? allowedPreprodOrigin(String origin) {
  final uri = Uri.tryParse(origin);
  if (uri == null || uri.host.isEmpty) return null;
  if ((uri.host == 'localhost' || uri.host == '127.0.0.1') && uri.scheme == 'http') {
    return origin;
  }
  if (uri.scheme == 'https' && belongPreprodOrigins.contains(origin)) return origin;
  return null;
}

/// Header value for a browser `Origin`, or null when the response must not
/// send `Access-Control-Allow-Origin`.
///
/// Belong's dev, staging, and QA origins stay allowed. A tenant may add its
/// own origins in config.
String? accessControlAllowOrigin(String? originHeader, {Tenant? tenant}) {
  if (originHeader == null || originHeader.isEmpty) return null;
  final allowed = allowedPreprodOrigin(originHeader);
  if (allowed != null) return allowed;
  if (tenant != null && tenant.origins.contains(originHeader)) return originHeader;
  return null;
}

/// HTTP behavior for the Belong preprod tenant. Routes in `pod.dart` call
/// [handle]. Tests call [handle] with the memory store.
class BelongHandlers {
  BelongHandlers({
    required BelongStore store,
    Map<String, BelongStore>? stores,
    TenantCatalog? catalog,
    this.apiToken = '',
    this.backupToken = '',
    this.canSendPush = false,
    this.pushSender,
    this.memberVerifier,
    this.issueFiler,
    DateTime Function()? clock,
    Random? random,
    this.idFactory,
  }) : _belongStore = store,
       _stores = stores ?? const <String, BelongStore>{},
       catalog = catalog ?? TenantCatalog.loadDefault(),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  static const tenantKey = #belongTenant;
  static const storeKey = #belongStore;

  /// Tenant for the request currently running on this zone.
  static Tenant get activeTenant {
    final bound = Zone.current[tenantKey];
    return bound is Tenant ? bound : Tenant.belong;
  }

  final BelongStore _belongStore;
  final Map<String, BelongStore> _stores;
  final TenantCatalog catalog;
  final String apiToken;

  /// Store for this request. Outside a request this is the Belong store.
  BelongStore get store {
    final bound = Zone.current[storeKey];
    return bound is BelongStore ? bound : _belongStore;
  }

  Tenant get tenant {
    final bound = Zone.current[tenantKey];
    return bound is Tenant ? bound : Tenant.belong;
  }

  BelongStore? _storeFor(Tenant resolved) {
    final mapped = _stores[resolved.slug];
    if (mapped != null) return mapped;
    if (resolved.slug == 'belong') return _belongStore;
    return null;
  }

  final String backupToken;
  final bool canSendPush;
  final PushSender? pushSender;
  final MemberTokenVerifier? memberVerifier;
  final Future<({int number, String htmlUrl})?> Function(FeedbackNote note)? issueFiler;
  final DateTime Function() _clock;
  final Random _random;
  final String Function()? idFactory;

  final Map<String, List<DateTime>> _sessionHitsByTenant = {};
  final Map<String, Map<String, List<DateTime>>> _sessionCallerHitsByTenant = {};
  final Set<String> _endedSessions = {};
  int _sequence = 0;

  Future<HandlerResult> handle({
    required String method,
    required String path,
    Map<String, String> headers = const {},
    Object? body,
    Map<String, String> query = const {},
    String callerKey = 'local',
  }) async {
    final verb = method.toUpperCase();
    final normalized = _normalizeHeaders(headers);
    final resolved = catalog.resolveHost(normalized['host']);
    final bound = resolved == null ? null : _storeFor(resolved);
    if (resolved == null || bound == null) {
      return const HandlerResult(404, {'error': 'unknown tenant'});
    }
    // Health checks stay open while a tenant's Firebase project is still a placeholder.
    final openForHealth = verb == 'GET' && path == '/status';
    if (!resolved.configured && !openForHealth) {
      return const HandlerResult(503, {'error': 'tenant not configured'});
    }
    final module = moduleForPath(path);
    if (module != null && !resolved.allows(module)) {
      return const HandlerResult(404, {'error': 'module is off'});
    }
    if (Zone.current[tenantKey] != resolved) {
      return runZoned(
        () => handle(
          method: method,
          path: path,
          headers: headers,
          body: body,
          query: query,
          callerKey: callerKey,
        ),
        zoneValues: {tenantKey: resolved, storeKey: bound},
      );
    }
    if (verb == 'GET' && path == '/status') {
      return HandlerResult(200, {
        'status': 'ok',
        'tenant': tenant.slug,
        'displayName': tenant.displayName,
        'flavor': tenant.slug,
        'theme': tenant.theme,
        'auth': apiToken.trim().isEmpty ? 'open' : 'token',
        'timestamp': _clock().toUtc().toIso8601String(),
      });
    }

    final backup = path == '/api/v1/backup/rows';
    final openSession = path == '/api/v1/session-audit' || (verb == 'GET' && path == '/status');
    if (!openSession) {
      final refused = _authorize(normalized, backup: backup);
      if (refused != null) return refused;
    }
    final memberUid = await _verifiedMember(verb, path, normalized, body);
    if (memberUid == memberRefused) {
      return const HandlerResult(401, {'error': 'member token was refused'});
    }

    try {
      return await switch ((verb, path)) {
        ('POST', '/api/v1/dm-mirror') => _mirror(body, memberUid),
        ('GET', '/api/v1/mailbox') => _mailbox(query, memberUid),
        ('POST', '/api/v1/dm-push') => _push(body, memberUid),
        ('GET', '/api/v1/feature-votes') => _listVotes(),
        ('POST', '/api/v1/feature-votes') => _vote(body, memberUid),
        ('POST', '/api/v1/feedback') => _feedback(body, memberUid),
        ('POST', '/api/v1/session-audit') => _session(body, callerKey),
        ('PUT' || 'POST', '/api/v1/backup/rows') => _backupWrite(body),
        ('GET', '/api/v1/backup/rows') => _backupList(query),
        ('POST', '/api/v1/account-deletion') => _deletion(body, memberUid),
        _ => Future<HandlerResult>.value(const HandlerResult(404, {'error': 'unknown route'})),
      };
    } on FormatException catch (error) {
      return HandlerResult(400, {'error': error.message});
    }
  }

  Future<String?> _verifiedMember(
    String verb,
    String path,
    Map<String, String> headers,
    Object? body,
  ) async {
    final verifier = memberVerifier;
    if (verifier == null) return null;
    if (path == '/api/v1/backup/rows' || path == '/api/v1/session-audit') return null;
    if (verb == 'GET' && path == '/api/v1/feature-votes') return null;
    final token = _idToken(headers, body);
    if (token == null) return memberRefused;
    final uid = await verifier(token);
    if (uid == null || uid.isEmpty) return memberRefused;
    return uid;
  }

  HandlerResult? _authorize(Map<String, String> headers, {required bool backup}) {
    final expected = (backup ? backupToken : apiToken).trim();
    if (expected.isEmpty) {
      if (backup) {
        return const HandlerResult(401, {'error': 'backup token is not configured'});
      }
      return null;
    }
    final got = headers['x-belong-preprod-token'] ?? '';
    if (got != expected) {
      return const HandlerResult(401, {'error': 'token was refused'});
    }
    return null;
  }

  Future<HandlerResult> _mirror(Object? body, String? memberUid) async {
    final json = _map(body);
    final message = dmMessageFromJson(_fieldMap(json, 'message') ?? json);
    if (memberUid != null && message.senderId != memberUid) {
      return const HandlerResult(403, {'error': 'not the sender'});
    }
    await store.upsertMessage(message);
    return HandlerResult(200, {'mirrored': true, 'id': message.id});
  }

  Future<HandlerResult> _mailbox(Map<String, String> query, String? memberUid) async {
    final requested = query['participantId']?.trim() ?? '';
    final participantId = memberUid ?? requested;
    if (memberUid != null && requested.isNotEmpty && requested != memberUid) {
      return const HandlerResult(403, {'error': 'not a participant'});
    }
    if (!_idOk(participantId, max: 128)) {
      throw const FormatException('participantId is required');
    }
    final rows = await store.messagesForParticipant(participantId);
    return HandlerResult(200, {
      'tenant': tenant.slug,
      'messages': [for (final row in rows) dmMessageToJson(row)],
    });
  }

  Future<HandlerResult> _push(Object? body, String? memberUid) async {
    final json = _map(body);
    if (memberUid != null) json['memberId'] = memberUid;
    final action = json['action'];
    if (action == 'register') return _register(json);
    if (action == 'send') return _send(json);
    return const HandlerResult(400, {'error': 'unknown action'});
  }

  Future<HandlerResult> _register(Map<String, Object?> json) async {
    final memberId = _requiredId(json['memberId'], 'memberId');
    final schedule = json['schedule'] is String ? json['schedule']! as String : 'twiceDaily';
    final enabled = json['enabled'] == true && schedule != 'muted';
    final raw = json['fcmToken'] is String ? (json['fcmToken']! as String).trim() : '';
    final token = raw.startsWith('fcm_token_calm') ? '' : raw;
    await store.upsertDevice(
      PushDevice(memberId: memberId, enabled: enabled, schedule: schedule, fcmToken: token),
    );
    return HandlerResult(200, {'ok': true, 'registered': enabled && token.isNotEmpty});
  }

  Future<HandlerResult> _send(Map<String, Object?> json) async {
    final memberId = _requiredId(json['memberId'], 'memberId');
    final messageId = _requiredId(json['messageId'], 'messageId');
    final message = await store.readMessage(messageId);
    if (message == null) {
      return const HandlerResult(200, {'sent': 0, 'reason': 'message not readable'});
    }
    if (message.senderId != memberId) {
      return const HandlerResult(403, {'error': 'not the sender'});
    }
    final text = directMessagePushBody(senderName: message.senderName, content: message.content);
    var sent = 0;
    var skipped = 0;
    var queued = 0;
    for (final recipientId in message.recipientIds) {
      if (recipientId.isEmpty || recipientId == memberId) continue;
      final device = await store.readDevice(recipientId);
      if (!shouldSendDirectMessagePush(device)) {
        skipped += 1;
        continue;
      }
      final quiet = device!.schedule == 'immediateGentle';
      final sender = pushSender;
      final deliver = canSendPush && sender != null;
      if (!deliver) {
        queued += 1;
        skipped += 1;
        await store.insertOutbox(
          id: _nextId('push'),
          messageId: messageId,
          recipientId: recipientId,
          body: text,
          quiet: quiet,
          status: 'queued',
        );
        continue;
      }
      final ok = await sender(
        token: device.fcmToken,
        body: text,
        quiet: quiet,
        schedule: device.schedule,
      );
      await store.insertOutbox(
        id: _nextId('push'),
        messageId: messageId,
        recipientId: recipientId,
        body: text,
        quiet: quiet,
        status: ok ? 'sent' : 'failed',
      );
      if (ok) {
        sent += 1;
      } else {
        skipped += 1;
      }
    }
    return HandlerResult(200, {
      'sent': sent,
      'skipped': skipped,
      'queued': queued,
      'reason': queued > 0 ? 'push credential is not configured' : null,
    });
  }

  Future<HandlerResult> _listVotes() async {
    final votes = await store.listVotes();
    return HandlerResult(200, {
      'features': [
        for (final vote in votes)
          {'featureId': vote.featureId, 'votes': vote.votes, 'voterIds': vote.voterIds},
      ],
    });
  }

  Future<HandlerResult> _vote(Object? body, String? memberUid) async {
    final json = _map(body);
    final featureId = json['featureId'];
    if (featureId is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(featureId)) {
      throw const FormatException('featureId is not valid');
    }
    final supplied = json['memberId'];
    final member =
        memberUid ?? (supplied is String && supplied.trim().isNotEmpty ? supplied.trim() : null);
    final revision = json['revision'] is int ? json['revision']! as int : 0;
    final vote = await store.applyVote(
      featureId: featureId,
      memberId: member,
      userVoted: json['userVoted'] == true,
      absoluteVotes: json['votes'] is int ? json['votes']! as int : null,
      revision: revision,
    );
    return HandlerResult(200, {
      'featureId': vote.featureId,
      'votes': vote.votes,
      'voterIds': vote.voterIds,
      'revision': vote.revision,
    });
  }

  Future<HandlerResult> _feedback(Object? body, String? memberUid) async {
    final json = _map(body);
    final message = json['message'];
    if (message is! String || message.trim().isEmpty || message.length > 8000) {
      throw const FormatException('message is required');
    }
    final sentiment = json['sentiment'] is String ? json['sentiment']! as String : 'note';
    if (sentiment.length > 40) throw const FormatException('sentiment is too long');
    final suppliedMember = json['memberId'];
    final member = memberUid ?? suppliedMember;
    final rating = json['rating'];
    final note = FeedbackNote(
      id: json['id'] is String && (json['id']! as String).trim().isNotEmpty
          ? _requiredId(json['id'], 'id')
          : _nextId('fb'),
      memberId: member is String && member.trim().isNotEmpty ? member.trim() : null,
      sentiment: sentiment.trim(),
      message: message.trim(),
      rating: rating is int ? rating : null,
      forwardStatus: 'stored',
    );
    await store.insertFeedback(note);
    final filer = issueFiler;
    ({int number, String htmlUrl})? issue;
    if (filer != null) {
      try {
        issue = await filer(note);
      } catch (_) {
        issue = null;
      }
      if (issue != null) {
        await store.insertFeedback(
          FeedbackNote(
            id: note.id,
            memberId: note.memberId,
            sentiment: note.sentiment,
            message: note.message,
            rating: note.rating,
            forwardStatus: 'forwarded',
          ),
        );
      }
    }
    return HandlerResult(200, {
      'stored': true,
      'id': note.id,
      'forwarded': issue != null,
      'githubIssueNumber': issue?.number,
      'githubIssueUrl': issue?.htmlUrl,
      'reason': issue == null ? 'github token is not configured' : null,
    });
  }

  Future<HandlerResult> _session(Object? body, String callerKey) async {
    if (body is! Map) return const HandlerResult(400, {'error': 'rejected'});
    final action = body['action'];
    if (action == 'start') return _sessionStart(body, callerKey);
    if (action == 'end') return _sessionEnd(body, callerKey);
    return const HandlerResult(400, {'error': 'rejected'});
  }

  Future<HandlerResult> _sessionStart(Map<dynamic, dynamic> body, String callerKey) async {
    if (body.length != 2 || !body.containsKey('row')) {
      return const HandlerResult(400, {'error': 'rejected'});
    }
    final row = admittedSessionRow(body['row'], _clock().toUtc());
    if (row == null) return const HandlerResult(400, {'error': 'rejected'});
    if (!_consumeSession(callerKey, _clock().toUtc())) {
      return const HandlerResult(429, {'error': 'rate_limited'});
    }
    final rowId = _hex(16);
    final token = _hex(24);
    await store.createSession(
      SessionAuditRow(id: rowId, endTokenHash: _sha256(token), fields: row, sessionEndedAt: null),
    );
    return HandlerResult(200, {'rowId': rowId, 'endToken': token});
  }

  Future<HandlerResult> _sessionEnd(Map<dynamic, dynamic> body, String callerKey) async {
    const expected = {'action', 'rowId', 'endToken', 'sessionEndedAt'};
    final keys = body.keys.map((key) => key.toString()).toSet();
    if (keys.length != expected.length || !keys.containsAll(expected)) {
      return const HandlerResult(400, {'error': 'rejected'});
    }
    final rowId = body['rowId'];
    final token = body['endToken'];
    final ended = body['sessionEndedAt'];
    if (rowId is! String || token is! String || ended is! String) {
      return const HandlerResult(400, {'error': 'rejected'});
    }
    if (!RegExp(r'^[A-Za-z0-9]{1,64}$').hasMatch(rowId) || token.length > 128) {
      return const HandlerResult(400, {'error': 'rejected'});
    }
    final canonical = canonicalAuditTimestamp(ended, _clock().toUtc());
    if (canonical == null) return const HandlerResult(400, {'error': 'rejected'});
    final endedKey = '${tenant.slug}:$rowId';
    if (_endedSessions.contains(endedKey)) {
      return const HandlerResult(200, {'ok': true});
    }
    final stored = await store.readSession(rowId);
    if (stored == null || stored.endTokenHash != _sha256(token)) {
      return const HandlerResult(400, {'error': 'rejected'});
    }
    if (!_consumeSession(callerKey, _clock().toUtc())) {
      return const HandlerResult(429, {'error': 'rate_limited'});
    }
    final when = DateTime.parse(canonical);
    await store.markSessionEnded(id: rowId, sessionEndedAt: when);
    _endedSessions.add(endedKey);
    return const HandlerResult(200, {'ok': true});
  }

  Future<HandlerResult> _backupWrite(Object? body) async {
    final json = _map(body);
    final tableId = json['tableId'];
    final rowId = json['rowId'];
    final data = json['data'];
    if (tableId is! String || !RegExp(r'^backup_[a-z0-9_]{1,60}$').hasMatch(tableId)) {
      throw const FormatException('tableId is not a backup table');
    }
    if (rowId is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(rowId)) {
      throw const FormatException('rowId is not valid');
    }
    if (data is! Map) throw const FormatException('data is required');
    final payload = data.map((key, value) => MapEntry(key.toString(), value));
    await store.upsertBackup(BackupRow(tableId: tableId, rowId: rowId, data: payload));
    return const HandlerResult(200, {'stored': true});
  }

  Future<HandlerResult> _backupList(Map<String, String> query) async {
    final tableId = query['tableId'] ?? '';
    if (!RegExp(r'^backup_[a-z0-9_]{1,60}$').hasMatch(tableId)) {
      throw const FormatException('tableId is not a backup table');
    }
    final rows = await store.listBackup(tableId);
    return HandlerResult(200, {
      'rows': [
        for (final row in rows) {'tableId': row.tableId, 'rowId': row.rowId, 'data': row.data},
      ],
    });
  }

  Future<HandlerResult> _deletion(Object? body, String? memberUid) async {
    final json = _map(body);
    final action = json['action'];
    final memberId = memberUid ?? _requiredId(json['memberId'], 'memberId');
    final flavor = json['flavor'] is String ? (json['flavor']! as String).trim() : '';
    if (flavor != 'dev' && flavor != 'qa' && flavor != 'stg') {
      throw const FormatException('flavor must be a non-production flavor');
    }
    if (action == 'status') {
      final row = await store.readDeletion(memberId: memberId, flavor: flavor);
      return HandlerResult(200, {'softDeleted': row?.softDeleted ?? false});
    }
    final at = _clock().toUtc();
    if (action == 'delete') {
      await store.upsertDeletion(
        AccountDeletionRow(
          memberId: memberId,
          flavor: flavor,
          softDeleted: true,
          deletedAt: at,
          restoredAt: null,
        ),
      );
      return const HandlerResult(200, {'ok': true, 'softDeleted': true});
    }
    if (action == 'restore') {
      await store.upsertDeletion(
        AccountDeletionRow(
          memberId: memberId,
          flavor: flavor,
          softDeleted: false,
          deletedAt: null,
          restoredAt: at,
        ),
      );
      return const HandlerResult(200, {'ok': true, 'softDeleted': false});
    }
    return const HandlerResult(400, {'error': 'unknown action'});
  }

  bool _consumeSession(String callerKey, DateTime now) {
    final instant = now.toUtc();
    final caller = callerKey.trim().isEmpty ? 'missing' : callerKey.trim();
    final hits = _sessionHitsByTenant.putIfAbsent(tenant.slug, () => []);
    hits.removeWhere((hit) => hit.isBefore(instant.subtract(const Duration(hours: 24))));
    final callers = _sessionCallerHitsByTenant.putIfAbsent(tenant.slug, () => {});
    final callerHits = callers.putIfAbsent(caller, () => []);
    callerHits.removeWhere((hit) => hit.isBefore(instant.subtract(const Duration(hours: 1))));
    if (callerHits.length >= 8) return false;
    if (_countSince(hits, instant, const Duration(minutes: 10)) >= 120) return false;
    if (hits.length >= 800) return false;
    callerHits.add(instant);
    hits.add(instant);
    return true;
  }

  int _countSince(List<DateTime> hits, DateTime now, Duration window) {
    final cutoff = now.subtract(window);
    return hits.where((hit) => !hit.isBefore(cutoff)).length;
  }

  String _nextId(String prefix) {
    final factory = idFactory;
    if (factory != null) return factory();
    _sequence += 1;
    return '$prefix-${_clock().toUtc().microsecondsSinceEpoch}-$_sequence';
  }

  String _hex(int bytes) {
    final buffer = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

String? _idToken(Map<String, String> headers, Object? body) {
  final header = headers['authorization'];
  if (header != null && header.startsWith('Bearer ')) {
    final token = header.substring('Bearer '.length).trim();
    if (token.isNotEmpty && !token.contains('\n')) return token;
  }
  if (body is Map) {
    final raw = body['idToken'];
    if (raw is String && raw.trim().isNotEmpty && !raw.contains('\n')) return raw.trim();
  }
  return null;
}

/// Direct peer behind Caddy is the proxy. Use `X-Forwarded-For` only then,
/// and keep the rightmost address that is not itself a private hop.
String sessionCallerKey({required String directAddress, String? forwardedFor}) {
  final direct = directAddress.trim();
  if (!_privatePeer(direct)) return direct;
  final hops = <String>[
    for (final part in (forwardedFor ?? '').split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  for (var i = hops.length - 1; i >= 0; i--) {
    if (!_privatePeer(hops[i])) return hops[i];
  }
  return hops.isEmpty ? direct : hops.first;
}

bool _privatePeer(String value) {
  final host = value.toLowerCase();
  if (host == '::1' || host.startsWith('fd') || host.startsWith('fc')) return true;
  if (host.startsWith('127.') || host.startsWith('10.') || host.startsWith('192.168.')) {
    return true;
  }
  if (!host.startsWith('172.')) return false;
  final parts = host.split('.');
  if (parts.length < 2) return false;
  final second = int.tryParse(parts[1]);
  return second != null && second >= 16 && second <= 31;
}

Map<String, String> _normalizeHeaders(Map<String, String> headers) {
  return {for (final entry in headers.entries) entry.key.toLowerCase(): entry.value};
}

Map<String, Object?> _map(Object? body) {
  if (body is Map<String, Object?>) return body;
  if (body is Map) {
    return body.map((key, value) => MapEntry(key.toString(), value));
  }
  throw const FormatException('JSON object is required');
}

Map<String, Object?>? _fieldMap(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is Map<String, Object?>) return value;
  if (value is Map) return value.map((itemKey, item) => MapEntry(itemKey.toString(), item));
  return null;
}

String _requiredId(Object? value, String name) {
  if (value is! String || !_idOk(value.trim(), max: 128)) {
    throw FormatException('$name is not valid');
  }
  return value.trim();
}

bool _idOk(String value, {required int max}) {
  if (value.isEmpty || value.length > max) return false;
  return RegExp(r'^[A-Za-z0-9][A-Za-z0-9._@-]*$').hasMatch(value);
}

DmMessage dmMessageFromJson(Map<String, Object?> json) {
  final id = _requiredId(json['id'], 'id');
  final threadId = _requiredId(json['threadId'], 'threadId');
  final senderId = _requiredId(json['senderId'], 'senderId');
  final senderName = json['senderName'] is String ? (json['senderName']! as String).trim() : '';
  if (senderName.isEmpty || senderName.length > 120) {
    throw const FormatException('senderName is required');
  }
  final content = json['content'] is String ? json['content']! as String : '';
  if (content.trim().isEmpty || content.length > 8000) {
    throw const FormatException('content is required');
  }
  final sentRaw = json['sentAt'];
  final sentAt = sentRaw is String ? DateTime.tryParse(sentRaw) : null;
  if (sentAt == null) throw const FormatException('sentAt is required');
  final subject = json['subject'] is String ? json['subject']! as String : '';
  if (subject.length > 200) throw const FormatException('subject is too long');
  return DmMessage(
    id: id,
    threadId: threadId,
    senderId: senderId,
    senderName: senderName,
    recipientIds: _stringList(json['recipientIds']),
    recipientNames: _stringList(json['recipientNames']),
    participantIds: _stringList(json['participantIds']),
    subject: subject,
    content: content.trim(),
    sentAt: sentAt.toUtc(),
  );
}

Map<String, Object?> dmMessageToJson(DmMessage message) => {
  'id': message.id,
  'threadId': message.threadId,
  'senderId': message.senderId,
  'senderName': message.senderName,
  'recipientIds': message.recipientIds,
  'recipientNames': message.recipientNames,
  'participantIds': message.participantIds,
  'subject': message.subject,
  'content': message.content,
  'sentAt': message.sentAt.toUtc().toIso8601String(),
};

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  if (value.length > 40) throw const FormatException('too many ids');
  return [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}

bool shouldSendDirectMessagePush(PushDevice? device) {
  if (device == null || !device.enabled || device.schedule == 'muted') return false;
  final token = device.fcmToken.trim();
  if (token.isEmpty || token.startsWith('fcm_token_calm')) return false;
  return true;
}

String directMessagePushBody({required String senderName, required String content}) {
  final name = senderName.trim().isEmpty ? 'Fellow Member' : senderName.trim();
  final snippet = content.trim();
  if (snippet.isEmpty) return '$name sent you a direct message';
  final short = snippet.length <= 80 ? snippet : snippet.substring(0, 80);
  return '$name sent you a direct message: "$short"';
}

/// Android payload for one opted-in device. Quiet schedule uses the calm channel.
Map<String, Object?> fcmMessage({
  required String token,
  required String body,
  required bool quiet,
  required String schedule,
}) {
  return {
    'message': {
      'token': token,
      'notification': {'body': body},
      'android': {
        'priority': quiet ? 'NORMAL' : 'HIGH',
        'notification': {
          'channel_id': quiet ? 'calm_digest_channel_v2' : 'direct_messages',
          'default_sound': !quiet,
          'default_vibrate_timings': !quiet,
        },
      },
      'data': {
        'type': 'direct_message',
        'category': 'direct_message',
        'quiet': quiet ? 'true' : 'false',
        'schedule': schedule,
      },
    },
  };
}

const sessionAuditFieldMax = <String, int>{
  'city': 128,
  'timezone': 128,
  'locale': 64,
  'osName': 32,
  'osVersion': 64,
  'appVersion': 32,
  'appBuild': 32,
  'platform': 32,
};

const sessionAuditPlatforms = <String>{
  'android',
  'ios',
  'web',
  'linux',
  'macos',
  'windows',
  'fuchsia',
  'unknown',
};

final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
final _ipv4 = RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b');
final _ipv6 = RegExp(r'(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}', caseSensitive: false);

Map<String, Object>? admittedSessionRow(Object? row, DateTime now) {
  if (row is! Map) return null;
  const required = {'timezone', 'osName', 'appVersion', 'platform', 'sessionStartedAt'};
  final keys = <String>{};
  for (final key in row.keys) {
    if (key is! String || !keys.add(key)) return null;
  }
  if (!keys.containsAll(required)) return null;
  const allowed = {
    'city',
    'timezone',
    'locale',
    'osName',
    'osVersion',
    'appVersion',
    'appBuild',
    'platform',
    'sessionStartedAt',
    'sessionEndedAt',
  };
  if (!allowed.containsAll(keys)) return null;
  final data = <String, Object>{};
  for (final key in keys) {
    final value = row[key];
    if (value is! String) return null;
    if (key == 'sessionStartedAt' || key == 'sessionEndedAt') {
      final canonical = canonicalAuditTimestamp(value, now);
      if (canonical == null) return null;
      data[key] = canonical;
      continue;
    }
    final max = sessionAuditFieldMax[key];
    if (max == null || value.length > max || value != value.trim()) return null;
    if (value.contains('::') || _ipv6.hasMatch(value) || _email.hasMatch(value)) return null;
    if (_ipv4.hasMatch(value)) return null;
    if (key == 'platform' && !sessionAuditPlatforms.contains(value)) return null;
    data[key] = value;
  }
  return data;
}

String? canonicalAuditTimestamp(String value, DateTime now) {
  if (value.length > 40 || value != value.trim()) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  final utc = parsed.toUtc();
  if (utc.isBefore(now.toUtc().subtract(const Duration(hours: 36)))) return null;
  if (utc.isAfter(now.toUtc().add(const Duration(minutes: 5)))) return null;
  return utc.toIso8601String();
}

String _sha256(String value) => sha256.convert(utf8.encode(value)).toString();
