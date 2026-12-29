import 'dart:io';

import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:test/test.dart';

void main() {
  test('the migration script creates one table per Appwrite piece', () {
    final file = File('migrations/0001_belong_appwrite_duplicate.sql');
    final sql = file.readAsStringSync();
    final statements = sqlStatements(sql);
    expect(statements, isNotEmpty);
    for (final table in [
      'dm_messages',
      'push_devices',
      'push_outbox',
      'feature_votes',
      'member_feedback',
      'client_session_audits',
      'backup_rows',
      'account_deletions',
    ]) {
      expect(sql, contains('CREATE TABLE IF NOT EXISTS $table'));
    }
    expect(sql.toLowerCase(), isNot(contains('supabase')));
    expect(sql.toLowerCase(), isNot(contains('powersync')));
  });

  test('vote revisions are stored per member', () {
    final sql = File('migrations/0002_feature_vote_member_revisions.sql').readAsStringSync();
    expect(sql, contains('member_revisions'));
    expect(sql, contains('feature_votes'));
    expect(sqlStatements(sql).single, contains('ADD COLUMN IF NOT EXISTS member_revisions'));
  });

  test('push migration renames the owner column and keeps devices private', () {
    final sql = File('migrations/0003_push_devices_uid.sql').readAsStringSync();
    expect(sql, contains('ALTER TABLE push_devices RENAME COLUMN member_id TO uid;'));
    expect(sql, contains('CREATE TABLE IF NOT EXISTS push_deliveries'));
    expect(sql, contains('REVOKE ALL ON push_devices FROM PUBLIC'));
    expect(sqlStatements(sql), hasLength(4));
  });

  test('passwords file is refused when the secret is missing', () {
    final directory = Directory.systemTemp.createTempSync('belong-preprod-');
    addTearDown(() => directory.deleteSync(recursive: true));
    expect(
      () => ensurePasswordsFile(
        const BelongRuntimeConfig(
          dbHost: 'postgres',
          dbPort: 5432,
          dbName: 'belong_preprod',
          dbUser: 'belong_preprod_user',
          dbPassword: '',
          serviceSecret: '',
          apiToken: '',
          backupToken: '',
          fcmAccessToken: '',
        ),
        directory: directory,
      ),
      throwsA(isA<PasswordConfigException>()),
    );
  });

  test('a backslash in a database password is kept in the YAML scalar', () {
    final directory = Directory.systemTemp.createTempSync('belong-preprod-pw-');
    addTearDown(() => directory.deleteSync(recursive: true));
    ensurePasswordsFile(
      const BelongRuntimeConfig(
        dbHost: 'postgres',
        dbPort: 5432,
        dbName: 'belong_preprod',
        dbUser: 'belong_preprod_user',
        dbPassword: r'a\b',
        serviceSecret: '0123456789abcdef0123',
        apiToken: '',
        backupToken: '',
        fcmAccessToken: '',
      ),
      directory: directory,
    );
    final text = File('${directory.path}/passwords.yaml').readAsStringSync();
    expect(text, contains("'a\\b'"));
  });
}
