import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/firestore_appwrite_backup/engine.dart';
import '../../tool/firestore_appwrite_backup/preprod_destination.dart';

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
}
