import 'dart:convert';
import 'dart:io';

import 'package:belong_preprod_server/src/firebase_token.dart';
import 'package:belong_preprod_server/src/pod.dart';
import 'package:test/test.dart';

void main() {
  test('token verification still reads a finished body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'aud': 'belongonthespectrum',
          'iss': 'https://securetoken.google.com/belongonthespectrum',
          'sub': 'member-a',
        }),
      );
      await request.response.close();
    });
    final uid = await verifyFirebaseIdToken(
      'a' * 40,
      tokenInfoUri: Uri.parse('http://127.0.0.1:${server.port}/tokeninfo'),
    );
    expect(uid, 'member-a');
  });

  test('token verification rejects an oversized body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"aud":');
      request.response.write('x' * 70_000);
      await request.response.close();
    });
    final uid = await verifyFirebaseIdToken(
      'a' * 40,
      tokenInfoUri: Uri.parse('http://127.0.0.1:${server.port}/tokeninfo'),
    );
    expect(uid, isNull);
  });

  test('token verification returns when the body stalls', () async {
    final server = await _stall();
    addTearDown(() => server.close(force: true));
    final uid = await verifyFirebaseIdToken(
      'a' * 40,
      tokenInfoUri: Uri.parse('http://127.0.0.1:${server.port}/tokeninfo'),
      timeout: const Duration(milliseconds: 400),
    ).timeout(const Duration(seconds: 3));
    expect(uid, isNull);
  });

  test('fcm send accepts a finished response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 200;
      request.response.write('{}');
      await request.response.close();
    });
    final ok = await sendFcmHttpV1(
      accessToken: 'token',
      token: 'device',
      body: 'Hello',
      quiet: false,
      schedule: 'immediate',
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/send'),
    );
    expect(ok, isTrue);
  });

  test('fcm send returns when the body stalls', () async {
    final server = await _stall();
    addTearDown(() => server.close(force: true));
    final ok = await sendFcmHttpV1(
      accessToken: 'token',
      token: 'device',
      body: 'Hello',
      quiet: true,
      schedule: 'immediateGentle',
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/send'),
      timeout: const Duration(milliseconds: 400),
    ).timeout(const Duration(seconds: 3));
    expect(ok, isFalse);
  });
}

Future<HttpServer> _stall() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    try {
      await request.drain<void>();
      request.response.statusCode = 200;
      request.response.write('{"partial":');
      await request.response.flush();
    } catch (_) {}
  });
  return server;
}
