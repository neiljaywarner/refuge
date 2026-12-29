import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'http_limits.dart';

import 'package:serverpod/protocol.dart' as sp_protocol;
import 'package:serverpod/serverpod.dart';

import 'handlers.dart';

/// Minimal protocol. HTTP routes carry Belong traffic without generated models.
class BelongProtocol extends DatabaseSerializationManager {
  @override
  Table<dynamic>? getTableForType(Type t) => null;

  @override
  List<sp_protocol.TableDefinition> getTargetTableDefinitions() => const [];

  @override
  String getModuleName() => 'belong_preprod';

  @override
  String? getClassNameForObject(Object? data) => null;

  @override
  dynamic deserializeByClassName(Map<String, dynamic> data) => null;

  @override
  T deserialize<T>(dynamic data, [Type? t]) =>
      throw UnimplementedError('Direct protocol deserialization is unused.');
}

/// Empty dispatch. The web server routes below are the Belong endpoints.
class BelongEndpoints extends EndpointDispatch {
  @override
  void initializeEndpoints(Server server) {}
}

/// Paths mounted on the web server. Each [BelongApiRoute] uses Relic path `/`
/// and [registerBelongRoutes] passes the public path as the mount point.
/// Mounting every route at `/` with its own child path makes PathTrie reject
/// the second registration (`Conflicting children`).
const belongWebPaths = <String>[
  '/status',
  '/api/v1/dm-mirror',
  '/api/v1/mailbox',
  '/api/v1/dm-push',
  '/api/push/register',
  '/api/push/direct-message',
  '/api/v1/feature-votes',
  '/api/v1/feedback',
  '/api/v1/session-audit',
  '/api/v1/backup/rows',
  '/api/v1/account-deletion',
];

/// Registers every Belong route on a real Serverpod [WebServer].
void registerBelongRoutes(WebServer server, BelongHandlers handlers) {
  for (final path in belongWebPaths) {
    server.addRoute(BelongApiRoute(handlers, path), path);
  }
}

/// One Serverpod [Route] per Belong path.
///
/// [Route.path] stays `/`. The public URL is the [addRoute] mount path.
/// [dispatchPath] is what the handler switches on.
class BelongApiRoute extends Route {
  BelongApiRoute(this.handlers, this.dispatchPath)
    : super(methods: const {Method.get, Method.post, Method.put, Method.options});

  final BelongHandlers handlers;
  final String dispatchPath;

  @override
  FutureOr<Result> handleCall(Session session, Request request) async {
    final origin = request.headers['origin']?.firstOrNull;
    final allowed = accessControlAllowOrigin(origin);
    if (request.method == Method.options) {
      if (allowed == null) {
        return Response(403, body: Body.fromString('origin refused', mimeType: MimeType.plainText));
      }
      return Response(204, headers: _corsHeaders(allowed, preflight: true));
    }
    Object? decoded;
    if (request.method != Method.get) {
      try {
        final text = await request.readAsString();
        if (text.trim().isNotEmpty) decoded = jsonDecode(text);
      } on FormatException {
        return _json(const HandlerResult(400, {'error': 'invalid json'}), allowed);
      }
    }
    final tokenValues = request.headers['x-belong-preprod-token'];
    final authValues = request.headers['authorization'];
    final headers = <String, String>{
      if (tokenValues != null && tokenValues.isNotEmpty)
        'x-belong-preprod-token': tokenValues.first,
      if (authValues != null && authValues.isNotEmpty) 'authorization': authValues.first,
    };
    final forwarded = request.headers['x-forwarded-for']?.firstOrNull;
    final remote = sessionCallerKey(
      directAddress: request.connectionInfo.remote.address.toString(),
      forwardedFor: forwarded,
    );
    final result = await handlers.handle(
      method: request.method.name,
      path: dispatchPath,
      headers: headers,
      body: decoded,
      query: request.url.queryParameters,
      callerKey: remote,
    );
    return _json(result, allowed);
  }
}

Response _json(HandlerResult result, String? origin) {
  return Response(
    result.status,
    body: Body.fromString(jsonEncode(result.body), mimeType: MimeType.json),
    headers: origin == null ? null : _corsHeaders(origin, preflight: false),
  );
}

Headers _corsHeaders(String origin, {required bool preflight}) {
  return Headers.fromMap({
    'access-control-allow-origin': [origin],
    'vary': ['Origin'],
    if (preflight) 'access-control-allow-methods': ['GET, POST, PUT, OPTIONS'],
    if (preflight)
      'access-control-allow-headers': ['Content-Type, X-Belong-Preprod-Token, Authorization'],
    if (preflight) 'access-control-max-age': ['600'],
  });
}

/// Sends one FCM HTTP v1 message when [accessToken] is set. The token is not logged.
///
/// [timeout] bounds the connection, response headers, and body drain. On expiry
/// the owned client is closed and the send returns false.
/// [endpoint] overrides the FCM URL in tests.
Future<bool> sendFcmHttpV1({
  required String accessToken,
  required String token,
  required String body,
  required bool quiet,
  required String schedule,
  String projectId = 'belongonthespectrum',
  Uri? endpoint,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final payload = fcmMessage(token: token, body: body, quiet: quiet, schedule: schedule);
  final client = HttpClient();
  final uri =
      endpoint ?? Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send');
  final operation = _postFcm(client: client, uri: uri, accessToken: accessToken, payload: payload);
  try {
    final status = await operation.timeout(timeout);
    return status >= 200 && status < 300;
  } on TimeoutException {
    unawaited(operation.catchError((Object _) => 0));
    return false;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

Future<int> _postFcm({
  required HttpClient client,
  required Uri uri,
  required String accessToken,
  required Map<String, Object?> payload,
}) async {
  final request = await client.postUrl(uri);
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
  request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
  request.write(jsonEncode(payload));
  final response = await request.close();
  await drainHttpBodyBounded(response);
  return response.statusCode;
}
