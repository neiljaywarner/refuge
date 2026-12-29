import 'dart:io';

import 'package:belong_preprod_server/src/fcm_delivery.dart';
import 'package:belong_preprod_server/src/push_api.dart';
import 'package:postgres/postgres.dart' as pg;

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
  final firebaseVerifier = FirebaseIdTokenVerifier();
  // Server-only secret. The new push routes stay disabled for delivery when
  // it is absent or invalid.
  final fcmRaw = Platform.environment['FCM_SERVICE_ACCOUNT_JSON'];
  final fcm = FcmServiceAccountDelivery.fromJson(fcmRaw);
  if (fcm == null) {
    stderr.writeln('Direct-message push needs a valid server secret: FCM_SERVICE_ACCOUNT_JSON');
  }
  final pushApi = PushApi(
    store: store,
    readMessage: firestorePushMessageReader(),
    claimDelivery: (messageId, recipientId) async {
      final result = await pool.execute(
        pg.Sql.named('''
          INSERT INTO push_deliveries (message_id, recipient_uid)
          VALUES (@message_id, @recipient_uid)
          ON CONFLICT DO NOTHING
          RETURNING message_id
        '''),
        parameters: {'message_id': messageId, 'recipient_uid': recipientId},
      );
      return result.isNotEmpty;
    },
    releaseDelivery: (messageId, recipientId) async {
      await pool.execute(
        pg.Sql.named('''
          DELETE FROM push_deliveries
          WHERE message_id = @message_id AND recipient_uid = @recipient_uid
        '''),
        parameters: {'message_id': messageId, 'recipient_uid': recipientId},
      );
    },
    sender: fcm?.send,
  );

  final handlers = BelongHandlers(
    pushApi: pushApi,
    store: store,
    apiToken: config.apiToken,
    backupToken: config.backupToken,
    canSendPush: config.canSendPush,
    memberVerifier: firebaseVerifier.verify,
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
  registerBelongRoutes(pod.webServer, handlers);
  await pod.start();
}
