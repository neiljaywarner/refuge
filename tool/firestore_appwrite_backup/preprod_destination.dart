import 'dart:convert';

import 'engine.dart';
import 'errors.dart';
import 'transport.dart';

/// `BACKUP_DESTINATION=preprod` sends backup rows to the preprod API.
/// The default stays Appwrite.
bool preprodBackupSelected(Map<String, String> env) =>
    (env['BACKUP_DESTINATION'] ?? '').trim() == 'preprod';

/// HTTPS origin plus `/api/v1/backup/rows`. Loopback http is allowed for a local API.
Uri? preprodBackupEndpoint(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  final loopback = uri.host == 'localhost' || uri.host == '127.0.0.1' || uri.host == '::1';
  final allowed = uri.scheme == 'https' || (uri.scheme == 'http' && loopback);
  if (!allowed) return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: '/api/v1/backup/rows',
  );
}

BackupRequest preprodBackupPut({
  required Uri endpoint,
  required String token,
  required MirrorRow row,
}) {
  return BackupRequest(
    method: 'PUT',
    url: endpoint,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
      'X-Belong-Preprod-Token': token,
    },
    body: jsonEncode({'tableId': row.tableId, 'rowId': row.rowId, 'data': row.data}),
    followRedirects: false,
  );
}

Future<void> writePreprodBackupRow({
  required BackupTransport transport,
  required Uri endpoint,
  required String token,
  required MirrorRow row,
}) async {
  final response = await transport.send(
    preprodBackupPut(endpoint: endpoint, token: token, row: row),
  );
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw BackupCliException('Preprod backup upsert failed (${response.statusCode}).', 70);
  }
}

Future<String> readPreprodBackup({
  required BackupTransport transport,
  required Uri endpoint,
  required String token,
  required String tableId,
}) async {
  final response = await transport.send(
    BackupRequest(
      method: 'GET',
      url: endpoint.replace(queryParameters: {'tableId': tableId}),
      headers: {'Accept': 'application/json', 'X-Belong-Preprod-Token': token},
      followRedirects: false,
    ),
  );
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw BackupCliException('Preprod backup read failed (${response.statusCode}).', 70);
  }
  return response.body;
}

Uri requirePreprodEndpoint(Map<String, String> env) {
  final endpoint = preprodBackupEndpoint(env['BELONG_PREPROD_API_URL'] ?? '');
  if (endpoint == null) {
    throw BackupCliException('BELONG_PREPROD_API_URL must be an https URL, or loopback http.', 78);
  }
  return endpoint;
}

String requirePreprodBackupToken(Map<String, String> env) {
  final token = (env['BELONG_PREPROD_BACKUP_TOKEN'] ?? '').trim();
  if (token.isEmpty) {
    throw BackupCliException(
      'BELONG_PREPROD_BACKUP_TOKEN is not set. Put it in the environment. Do not pass it as a flag.',
      78,
    );
  }
  return token;
}
