import 'dart:io';

import 'package:belong_preprod_server/src/firebase_token.dart';
import 'package:belong_preprod_server/src/handlers.dart';
import 'package:belong_preprod_server/src/migrations.dart';
import 'package:belong_preprod_server/src/pod.dart';
import 'package:belong_preprod_server/src/postgres_store.dart';
import 'package:belong_preprod_server/src/runtime.dart';
import 'package:belong_preprod_server/src/tenant.dart';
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
  final catalog = TenantCatalog.loadDefault(Platform.environment);
  final certificates = SecureTokenCertificateCache();
  final stores = {
    for (final tenant in catalog.tenants)
      tenant.slug: PostgresBelongStore(pool, tenantId: tenant.slug),
  };
  final handlers = BelongHandlers(
    store: stores['belong']!,
    stores: stores,
    catalog: catalog,
    apiToken: config.apiToken,
    backupToken: config.backupToken,
    canSendPush: config.canSendPush,
    memberVerifier: (token) => verifyFirebaseIdToken(
      token,
      projectId: BelongHandlers.activeTenant.firebaseProjectId,
      cache: certificates,
    ),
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
              projectId: BelongHandlers.activeTenant.firebaseProjectId,
            );
          }
        : null,
  );

  final pod = Serverpod(args, BelongProtocol(), BelongEndpoints());
  registerBelongRoutes(pod.webServer, handlers);
  await pod.start();
}
