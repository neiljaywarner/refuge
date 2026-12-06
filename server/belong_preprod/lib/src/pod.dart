import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

const belongPreprodOrigins = <String>{
  'https://belongonthespectrum.web.app',
  'https://dev-belongonthespectrum.web.app',
  'https://stg-belongonthespectrum.web.app',
  'https://qa-belongonthespectrum.web.app',
};

/// One Serverpod [Route] per Belong path. [path] is the route key.
class BelongApiRoute extends Route {
  BelongApiRoute(this.handlers, String routePath)
    : super(methods: const {Method.get, Method.post, Method.put, Method.options}, path: routePath);

  final BelongHandlers handlers;

  @override
  FutureOr<Result> handleCall(Session session, Request request) async {
    final origin = request.headers['origin']?.firstOrNull;
    final allowed = origin == null ? null : allowedPreprodOrigin(origin);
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
      path: path,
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

/// Firebase Hosting origins plus loopback. A wildcard is not used.
String? allowedPreprodOrigin(String origin) {
  final uri = Uri.tryParse(origin);
  if (uri == null || uri.host.isEmpty) return null;
  if ((uri.host == 'localhost' || uri.host == '127.0.0.1') && uri.scheme == 'http') {
    return origin;
  }
  if (uri.scheme == 'https' && belongPreprodOrigins.contains(origin)) return origin;
  return null;
}

/// Sends one FCM HTTP v1 message when [accessToken] is set. The token is not logged.
Future<bool> sendFcmHttpV1({
  required String accessToken,
  required String token,
  required String body,
  required bool quiet,
  required String schedule,
  String projectId = 'belongonthespectrum',
}) async {
  final payload = fcmMessage(token: token, body: body, quiet: quiet, schedule: schedule);
  final client = HttpClient();
  try {
    final uri = Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send');
    final request = await client.postUrl(uri);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    request.write(jsonEncode(payload));
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode >= 200 && response.statusCode < 300;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
