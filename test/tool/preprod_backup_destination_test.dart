import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/firestore_appwrite_backup/engine.dart';
import '../../tool/firestore_appwrite_backup/errors.dart';
import '../../tool/firestore_appwrite_backup/preprod_destination.dart';
import '../../tool/firestore_appwrite_backup/transport.dart';

void main() {
  test('the default destination stays Appwrite', () {
    expect(preprodBackupSelected(const {}), isFalse);
    expect(preprodBackupSelected(const {'BACKUP_DESTINATION': 'appwrite'}), isFalse);
    expect(preprodBackupSelected(const {'BACKUP_DESTINATION': 'preprod'}), isTrue);
  });

  test('only https and loopback http are accepted', () {
    expect(preprodBackupEndpoint('http://example.com'), isNull);
    expect(
      preprodBackupEndpoint('https://belong-preprod.refugesite.com')!.path,
      '/api/v1/backup/rows',
    );
    expect(preprodBackupEndpoint('http://127.0.0.1:8082')!.host, '127.0.0.1');
  });

  test('a backup put carries the row and the token header', () {
    const row = MirrorRow(
      rowId: 'member-a',
      tableId: 'backup_users',
      data: {'sourcePath': 'users/member-a', 'payload': '{}'},
    );
    final request = preprodBackupPut(
      endpoint: Uri.parse('https://belong-preprod.refugesite.com/api/v1/backup/rows'),
      token: 'backup-token',
      row: row,
    );
    expect(request.method, 'PUT');
    expect(request.headers['X-Belong-Preprod-Token'], 'backup-token');
    final body = jsonDecode(request.body!) as Map<String, dynamic>;
    expect(body['tableId'], 'backup_users');
    expect(body['rowId'], 'member-a');
    expect(request.url.path, '/api/v1/backup/rows');
  });

  test('a backup put JSON body preserves non-ASCII characters with utf-8 charset', () {
    const row = MirrorRow(
      rowId: 'member-emoji',
      tableId: 'backup_users',
      data: {'displayName': 'Community Member 🌈', 'note': 'café'},
    );
    final request = preprodBackupPut(
      endpoint: Uri.parse('https://belong-preprod.refugesite.com/api/v1/backup/rows'),
      token: 'backup-token',
      row: row,
    );
    expect(request.headers['Content-Type'], 'application/json; charset=utf-8');
    final decoded = utf8.decode(utf8.encode(request.body!));
    final body = jsonDecode(decoded) as Map<String, dynamic>;
    final data = body['data'] as Map<String, dynamic>;
    expect(data['displayName'], 'Community Member 🌈');
    expect(data['note'], 'café');
  });

  test('preprod authenticated GET does not follow cross-origin redirects with the token', () async {
    final redirectSink = await HttpServer.bind('127.0.0.1', 0);
    final redirectPort = redirectSink.port;
    addTearDown(() => redirectSink.close(force: true));

    var tokenSeenOnRedirectSink = false;
    redirectSink.listen((request) async {
      tokenSeenOnRedirectSink = request.headers.value('X-Belong-Preprod-Token') != null;
      request.response.statusCode = 200;
      await request.response.close();
    });

    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 302;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        'http://127.0.0.1:$redirectPort/evil',
      );
      await request.response.close();
    });

    final endpoint = Uri.parse('http://127.0.0.1:${server.port}/api/v1/backup/rows');
    final transport = IoBackupTransport();
    await expectLater(
      readPreprodBackup(
        transport: transport,
        endpoint: endpoint,
        token: 'secret-token',
        tableId: 'backup_users',
      ),
      throwsA(isA<BackupCliException>()),
    );
    expect(tokenSeenOnRedirectSink, isFalse);
    expect(
      preprodBackupPut(
        endpoint: endpoint,
        token: 'secret-token',
        row: const MirrorRow(rowId: 'r', tableId: 'backup_users', data: {}),
      ).followRedirects,
      isFalse,
    );
  });

  test('Appwrite backup requests still follow redirects by default', () async {
    final redirectSink = await HttpServer.bind('127.0.0.1', 0);
    final redirectPort = redirectSink.port;
    addTearDown(() => redirectSink.close(force: true));

    var redirectSinkHit = false;
    redirectSink.listen((request) async {
      redirectSinkHit = true;
      request.response.statusCode = 200;
      request.response.write('{}');
      await request.response.close();
    });

    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 302;
      request.response.headers.set(
        HttpHeaders.locationHeader,
        'http://127.0.0.1:$redirectPort/tables',
      );
      await request.response.close();
    });

    final transport = IoBackupTransport();
    final response = await transport.send(
      BackupRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:${server.port}/v1/tablesdb/db/tables'),
        headers: const {'X-Appwrite-Project': 'test-project'},
      ),
    );

    expect(response.statusCode, 200);
    expect(redirectSinkHit, isTrue);
  });
}
