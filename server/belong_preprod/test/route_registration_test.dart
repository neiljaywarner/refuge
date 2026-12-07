import 'dart:convert';
import 'dart:io';

import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:belong_preprod_server/src/pod.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

void main() {
  test('every Belong route registers and answers on a real Serverpod web server', () async {
    final pod = Serverpod(
      [],
      BelongProtocol(),
      BelongEndpoints(),
      config: ServerpodConfig(
        apiServer: ServerConfig(
          port: 0,
          publicScheme: 'http',
          publicHost: 'localhost',
          publicPort: 0,
        ),
        webServer: ServerConfig(
          port: 0,
          publicScheme: 'http',
          publicHost: 'localhost',
          publicPort: 0,
        ),
        database: null,
        redis: null,
        futureCallExecutionEnabled: false,
      ),
    );
    addTearDown(() async {
      await pod.shutdown(exitProcess: false);
    });

    registerBelongRoutes(pod.webServer, BelongHandlers(store: MemoryBelongStore()));
    await pod.start();

    final port = pod.webServer.port;
    expect(port, isNotNull);

    final status = await _get('http://127.0.0.1:$port/status');
    expect(status.statusCode, 200);
    expect(status.body, contains('"tenant":"belong"'));

    final missing = await _get('http://127.0.0.1:$port/api/v1/missing');
    expect(missing.statusCode, 404);

    final mirror = await _post('http://127.0.0.1:$port/api/v1/dm-mirror', {
      'message': {
        'id': 'dm-1',
        'threadId': 'thread-1',
        'senderId': 'member-a',
        'senderName': 'Fellow Member',
        'recipientIds': ['member-b'],
        'recipientNames': ['Sarah K.'],
        'participantIds': ['member-a', 'member-b'],
        'subject': '',
        'content': 'Hello from the route test',
        'sentAt': '2026-12-06T18:00:00.000Z',
      },
    });
    expect(mirror.statusCode, 200);
    expect(mirror.body, contains('"mirrored":true'));

    final prodOrigin = await _get(
      'http://127.0.0.1:$port/status',
      headers: {'Origin': 'https://belongonthespectrum.web.app'},
    );
    expect(prodOrigin.statusCode, 200);
    expect(prodOrigin.headers['access-control-allow-origin'], isNull);
  });
}

Future<({int statusCode, String body, Map<String, String> headers})> _get(
  String url, {
  Map<String, String> headers = const {},
}) {
  return _send('GET', url, headers: headers);
}

Future<({int statusCode, String body, Map<String, String> headers})> _post(
  String url,
  Map<String, Object?> json,
) {
  return _send('POST', url, headers: {'content-type': 'application/json'}, body: jsonEncode(json));
}

Future<({int statusCode, String body, Map<String, String> headers})> _send(
  String method,
  String url, {
  Map<String, String> headers = const {},
  String? body,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    headers.forEach(request.headers.set);
    if (body != null) request.write(body);
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    final headerMap = <String, String>{};
    response.headers.forEach((name, values) {
      if (values.isNotEmpty) headerMap[name.toLowerCase()] = values.first;
    });
    return (statusCode: response.statusCode, body: text, headers: headerMap);
  } finally {
    client.close(force: true);
  }
}
