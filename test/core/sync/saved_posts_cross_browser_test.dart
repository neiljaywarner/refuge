import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';

const _gateway = 'https://gateway.example.test';
const _powerSyncUrl = 'https://sync.example.test';
const _syncJwt = 'eyJhbGciOiJub25lIn0.eyJleHAiOjE5OTk5OTk5OTl9.sig';

/// Opens the startup database through [bootstrapFeatureVotesPowerSync] and
/// returns the schema it was opened with, plus the live handle.
Future<(Schema, FeatureVotesPowerSyncHandle)> _openStartup({
  required AppFlavor flavor,
  required BackendMode backendMode,
  required BackendMode savedPostsBackendMode,
  required String path,
}) async {
  Schema? opened;
  final handle = await bootstrapFeatureVotesPowerSync(
    flavor: flavor,
    backendMode: backendMode,
    savedPostsBackendMode: savedPostsBackendMode,
    endpointConfig: const RefugeSyncEndpointConfig(
      gatewayBaseUrl: _gateway,
      powerSyncUrl: _powerSyncUrl,
    ),
    authUids: const Stream<String?>.empty(),
    sharedTabDrain: false,
    databasePath: path,
    openDatabase: ({required schema, required path}) {
      opened = schema;
      return PowerSyncDatabase(schema: schema, path: path);
    },
  );
  return (opened!, handle!);
}

bool _savedPostsLocalOnly(Schema schema) =>
    schema.tables.firstWhere((table) => table.name == 'belong_saved_posts').localOnly;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('savedPostsUploadsEnabledFor', () {
    test('pre-prod Saved Posts on PowerSync uploads bookmarks', () {
      expect(
        savedPostsUploadsEnabledFor(isProduction: false, savedPostsBackendMode: .powersync),
        isTrue,
      );
    });

    test('Saved Posts on Firestore keeps the local-only table', () {
      expect(
        savedPostsUploadsEnabledFor(isProduction: false, savedPostsBackendMode: .firestore),
        isFalse,
      );
    });

    test('production never uploads bookmarks through PowerSync', () {
      expect(
        savedPostsUploadsEnabledFor(isProduction: true, savedPostsBackendMode: .powersync),
        isFalse,
      );
    });
  });

  group('startup schema for Saved Posts', () {
    late Directory tempDir;

    setUp(() async => tempDir = await Directory.systemTemp.createTemp('saved-posts-startup-'));
    tearDown(() => tempDir.delete(recursive: true));

    test('pre-prod SAVED_POSTS_BACKEND=powersync opens belong_saved_posts synced', () async {
      final (schema, handle) = await _openStartup(
        flavor: .dev,
        backendMode: .powersync,
        savedPostsBackendMode: .powersync,
        path: '${tempDir.path}/synced.db',
      );
      addTearDown(handle.dispose);
      expect(_savedPostsLocalOnly(schema), isFalse);
    });

    test('pre-prod Saved Posts on Firestore keeps belong_saved_posts local-only', () async {
      final (schema, handle) = await _openStartup(
        flavor: .dev,
        backendMode: .powersync,
        savedPostsBackendMode: .firestore,
        path: '${tempDir.path}/local.db',
      );
      addTearDown(handle.dispose);
      expect(_savedPostsLocalOnly(schema), isTrue);
    });

    test('a bookmark saved on the startup database uploads to /batch', () async {
      final (_, handle) = await _openStartup(
        flavor: .dev,
        backendMode: .powersync,
        savedPostsBackendMode: .powersync,
        path: '${tempDir.path}/upload.db',
      );
      addTearDown(handle.dispose);
      final database = handle.database;
      final repo = PowerSyncSavedPostsRepository.synced(database: database);
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2027-01-01T10:00:00.000Z'},
      );

      http.Request? batch;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => 'member-id-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          batch = request;
          return http.Response('{"ok":true}', 200);
        }),
      );
      await connector.uploadData(database);

      expect(batch, isNotNull);
      expect(batch!.url, Uri.parse('$_gateway/batch'));
      final body = jsonDecode(batch!.body) as Map<String, dynamic>;
      final tables = [
        for (final item in body['crud'] as List<dynamic>) (item as Map<String, dynamic>)['table'],
      ];
      expect(tables, contains('belong_saved_posts'));
      expect(await database.getNextCrudTransaction(), isNull);

      // Rows synced down for the same member are readable; another member sees none.
      await database.execute(
        'INSERT OR REPLACE INTO belong_saved_posts (id, user_id, post_id, data, saved_at) '
        'VALUES (?, ?, ?, ?, ?)',
        ['member-a|p2', 'member-a', 'p2', '{"content":"from browser A"}', '2027-01-01T10:05:00Z'],
      );
      expect(await repo.readSavedIds('member-a'), containsAll(['p1', 'p2']));
      expect(await repo.readSavedIds('member-b'), isEmpty);
    });
  });
}
