import 'dart:io';

import 'package:belong_preprod_server/src/firebase_token.dart';
import 'package:belong_preprod_server/src/handlers.dart';
import 'package:belong_preprod_server/src/migrations.dart';
import 'package:belong_preprod_server/src/pod.dart';
import 'package:belong_preprod_server/src/postgres_store.dart';
import 'package:belong_preprod_server/src/runtime.dart';
import 'package:serverpod/serverpod.dart';

Future<void> main(List<String> args) async {
  final config = BelongRuntimeConfig.fromEnv();
  try {
    ensurePasswordsFile(config);
  } on PasswordConfigException catch (error) {
    stderr.writeln(error.message);
    exitCode = 78;
    return;
  }

  final pool = config.openPool();
  final migrations = loadMigrations(Directory('migrations'));
  await applyMigrations(pool, migrations);
  final store = PostgresBelongStore(pool);
  final handlers = BelongHandlers(
    store: store,
    apiToken: config.apiToken,
    backupToken: config.backupToken,
    canSendPush: config.canSendPush,
    memberVerifier: verifyFirebaseIdToken,
    pushSender: config.canSendPush
        ? ({
            required String token,
            required String body,
            required bool quiet,
            required String schedule,
          }) {
            return sendFcmHttpV1(
              accessToken: config.fcmAccessToken,
              token: token,
              body: body,
              quiet: quiet,
              schedule: schedule,
            );
          }
        : null,
  );

  final pod = Serverpod(args, BelongProtocol(), BelongEndpoints());
  const paths = <String>[
    '/api/v1/dm-mirror',
    '/api/v1/mailbox',
    '/api/v1/dm-push',
    '/api/v1/feature-votes',
    '/api/v1/feedback',
    '/api/v1/session-audit',
    '/api/v1/backup/rows',
    '/api/v1/account-deletion',
  ];
  for (final path in paths) {
    // Mount at `/`. Serverpod joins this argument with Route.path, so passing
    // the same path twice would publish `/status/status`.
    pod.webServer.addRoute(BelongApiRoute(handlers, path));
  }
  pod.webServer.addRoute(BelongApiRoute(handlers, '/status'));
  await pod.start();
}
