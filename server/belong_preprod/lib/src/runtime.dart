import 'dart:io';

import 'package:postgres/postgres.dart' as pg;

/// Settings from the container environment. Secrets are never given defaults.
class BelongRuntimeConfig {
  const BelongRuntimeConfig({
    required this.dbHost,
    required this.dbPort,
    required this.dbName,
    required this.dbUser,
    required this.dbPassword,
    required this.serviceSecret,
    required this.apiToken,
    required this.backupToken,
    required this.fcmAccessToken,
  });

  factory BelongRuntimeConfig.fromEnv([Map<String, String>? env]) {
    final values = env ?? Platform.environment;
    return BelongRuntimeConfig(
      dbHost: values['SERVERPOD_DATABASE_HOST'] ?? 'postgres',
      dbPort: int.tryParse(values['SERVERPOD_DATABASE_PORT'] ?? '5432') ?? 5432,
      dbName: values['SERVERPOD_DATABASE_NAME'] ?? 'belong_preprod',
      dbUser: values['SERVERPOD_DATABASE_USER'] ?? 'belong_preprod_user',
      dbPassword: values['SERVERPOD_DATABASE_PASSWORD'] ?? '',
      serviceSecret: values['SERVERPOD_SERVICE_SECRET'] ?? '',
      apiToken: values['BELONG_PREPROD_API_TOKEN'] ?? '',
      backupToken: values['BELONG_PREPROD_BACKUP_TOKEN'] ?? '',
      fcmAccessToken: values['BELONG_PREPROD_FCM_ACCESS_TOKEN'] ?? '',
    );
  }

  final String dbHost;
  final int dbPort;
  final String dbName;
  final String dbUser;
  final String dbPassword;
  final String serviceSecret;
  final String apiToken;
  final String backupToken;
  final String fcmAccessToken;

  bool get canSendPush => fcmAccessToken.trim().isNotEmpty;

  pg.Pool<void> openPool() {
    return pg.Pool.withEndpoints([
      pg.Endpoint(
        host: dbHost,
        port: dbPort,
        database: dbName,
        username: dbUser,
        password: dbPassword,
      ),
    ], settings: const pg.PoolSettings(maxConnectionCount: 10, sslMode: pg.SslMode.disable));
  }
}

/// Serverpod reads `config/passwords.yaml` and will not start without it.
/// The file is gitignored. This writes it from the environment when missing.
void ensurePasswordsFile(BelongRuntimeConfig config, {Directory? directory}) {
  final dir = directory ?? Directory('config');
  final file = File('${dir.path}/passwords.yaml');
  if (file.existsSync()) return;
  final password = config.dbPassword;
  final secret = config.serviceSecret.trim();
  if (password.isEmpty || secret.length < 20) {
    throw const PasswordConfigException(
      'Set SERVERPOD_DATABASE_PASSWORD and SERVERPOD_SERVICE_SECRET '
      '(at least 20 characters) before starting.',
    );
  }
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final quotedPassword = _yamlQuote(password);
  final quotedSecret = _yamlQuote(secret);
  file.writeAsStringSync('''
development:
  database: $quotedPassword
  serviceSecret: $quotedSecret
production:
  database: $quotedPassword
  serviceSecret: $quotedSecret
''');
}

class PasswordConfigException implements Exception {
  const PasswordConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}

String _yamlQuote(String value) {
  final escaped = value.replaceAll("'", "''");
  return "'$escaped'";
}
