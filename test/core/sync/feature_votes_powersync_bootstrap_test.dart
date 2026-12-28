import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveFeatureVotesSyncEndpointConfig', () {
    test('returns null in production even when defines and web origin are provided', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .prod,
        gatewayBaseUrlDefine: 'https://preprod.example.com',
        powerSyncUrlDefine: 'https://preprod.example.com',
        webOrigin: Uri.parse('https://preprod.example.com'),
      );
      expect(config, isNull);
    });

    test('uses explicit HTTPS defines in non-prod', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: 'https://gateway.example.com',
        powerSyncUrlDefine: 'https://sync.example.com',
      );
      expect(config?.gatewayBaseUrl, 'https://gateway.example.com');
      expect(config?.powerSyncUrl, 'https://sync.example.com');
    });

    test('falls back to secure webOrigin when defines are empty', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: '',
        powerSyncUrlDefine: '',
        webOrigin: Uri.parse('https://belong-dev.refugesite.com/feed'),
      );
      expect(config?.gatewayBaseUrl, 'https://belong-dev.refugesite.com');
      expect(config?.powerSyncUrl, 'https://belong-dev.refugesite.com');
    });

    test('rejects insecure non-loopback HTTP origins', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: 'http://insecure.example.com',
        powerSyncUrlDefine: 'http://insecure.example.com',
      );
      expect(config, isNull);
    });
  });

  group('bootstrapFeatureVotesPowerSync', () {
    test('returns null in production and never opens a database', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .prod,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://preprod.example.com',
          powerSyncUrl: 'https://preprod.example.com',
        ),
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });

    test('returns null when backend mode is firestore', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .firestore,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://preprod.example.com',
          powerSyncUrl: 'https://preprod.example.com',
        ),
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });

    test('opens real local PowerSync DB and activates synced FeatureVotesRepository', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_bootstrap_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbPath = '${tempDir.path}/feature_votes_bootstrap.db';

      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://belong-dev.refugesite.com',
          powerSyncUrl: 'https://belong-dev.refugesite.com',
        ),
        getIdToken: () async => null,
        authStateChanges: const Stream.empty(),
        databasePath: dbPath,
      );

      expect(handle, isNotNull);
      addTearDown(() async => handle!.dispose());

      final container = ProviderContainer(
        overrides: [
          appFlavorProvider.overrideWithValue(.dev),
          backendModeProvider.overrideWithValue(.powersync),
          featureVotesSyncDatabaseProvider.overrideWithValue(handle!.database),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(featureVotesRepositoryProvider);
      expect(repo, isA<PowerSyncFeatureVotesRepository>());
      expect((repo as PowerSyncFeatureVotesRepository).usesLocalSyncStore, isTrue);

      final voted = await repo.vote(
        featureId: 'planned-powersync-live',
        voterId: 'member-1',
        wantVoted: true,
      );
      expect(voted.votes, 1);
      expect(voted.voterIds, ['member-1']);
    });
  });
}
