import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const String _defaultBaseUrl = 'https://belong-dev.refugesite.com';
const Duration _requestTimeout = Duration(seconds: 10);

/// Result of one pre-production health smoke check.
final class HealthCheckResult {
  const HealthCheckResult({
    required this.name,
    required this.ok,
    required this.statusCode,
    required this.detail,
  });

  final String name;
  final bool ok;
  final int? statusCode;
  final String detail;
}

/// Runs the 4 pre-prod gateway smoke checks against [baseUrl].
///
/// Never includes bearer tokens, cookies, or raw response bodies in results.
Future<List<HealthCheckResult>> verifyPreprodHealth({
  required Uri baseUrl,
  required http.Client client,
}) async => [
  await _checkHealthz(baseUrl, client),
  await _checkUnauthorized(
    name: 'POST /sync/stream (no auth)',
    request: () => client.post(baseUrl.resolve('/sync/stream')).timeout(_requestTimeout),
  ),
  await _checkUnauthorized(
    name: 'POST /batch (no auth)',
    request: () => client
        .post(baseUrl.resolve('/batch'), headers: {'content-type': 'application/json'}, body: '{}')
        .timeout(_requestTimeout),
  ),
  await _checkDemoToken(baseUrl, client),
];

Future<HealthCheckResult> _checkHealthz(Uri baseUrl, http.Client client) async {
  try {
    final response = await client.get(baseUrl.resolve('/healthz')).timeout(_requestTimeout);
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (contentType.contains('text/html')) {
      return HealthCheckResult(
        name: 'GET /healthz',
        ok: false,
        statusCode: response.statusCode,
        detail: 'SPA fallback shadowing (got text/html)',
      );
    }
    if (response.statusCode != 200) {
      return HealthCheckResult(
        name: 'GET /healthz',
        ok: false,
        statusCode: response.statusCode,
        detail: 'expected HTTP 200',
      );
    }
    if (!contentType.contains('application/json')) {
      return HealthCheckResult(
        name: 'GET /healthz',
        ok: false,
        statusCode: response.statusCode,
        detail: 'expected application/json content-type',
      );
    }
    final decoded = _tryDecodeMap(response.body);
    final ok = decoded?['status'] == 'ok';
    return HealthCheckResult(
      name: 'GET /healthz',
      ok: ok,
      statusCode: response.statusCode,
      detail: ok ? 'status=ok' : 'JSON status != ok',
    );
  } on Object catch (error) {
    return HealthCheckResult(
      name: 'GET /healthz',
      ok: false,
      statusCode: null,
      detail: error.runtimeType.toString(),
    );
  }
}

Future<HealthCheckResult> _checkUnauthorized({
  required String name,
  required Future<http.Response> Function() request,
}) async {
  try {
    final response = await request();
    final ok = response.statusCode == 401;
    return HealthCheckResult(
      name: name,
      ok: ok,
      statusCode: response.statusCode,
      detail: ok ? 'gated (401)' : 'expected HTTP 401',
    );
  } on Object catch (error) {
    return HealthCheckResult(
      name: name,
      ok: false,
      statusCode: null,
      detail: error.runtimeType.toString(),
    );
  }
}

Future<HealthCheckResult> _checkDemoToken(Uri baseUrl, http.Client client) async {
  const name = 'POST /api/auth/demo-token';
  try {
    final response = await client
        .post(
          baseUrl.resolve('/api/auth/demo-token'),
          headers: {'content-type': 'application/json'},
          body: '{}',
        )
        .timeout(_requestTimeout);
    if (response.statusCode != 200) {
      return HealthCheckResult(
        name: name,
        ok: false,
        statusCode: response.statusCode,
        detail: 'expected HTTP 200',
      );
    }
    final decoded = _tryDecodeMap(response.body);
    final token = decoded?['token'];
    if (token is! String || token.trim().isEmpty) {
      return HealthCheckResult(
        name: name,
        ok: false,
        statusCode: response.statusCode,
        detail: 'missing or empty token field',
      );
    }
    return HealthCheckResult(
      name: name,
      ok: true,
      statusCode: response.statusCode,
      detail: 'present (length=${token.length})',
    );
  } on Object catch (error) {
    return HealthCheckResult(
      name: name,
      ok: false,
      statusCode: null,
      detail: error.runtimeType.toString(),
    );
  }
}

Map<String, Object?>? _tryDecodeMap(String body) {
  try {
    final parsed = jsonDecode(body);
    return parsed is Map<String, Object?> ? parsed : null;
  } on FormatException {
    return null;
  }
}

Uri _parseBaseUrl(List<String> args) {
  for (final arg in args) {
    if (arg.startsWith('--base-url=')) {
      return Uri.parse(arg.substring('--base-url='.length));
    }
  }
  return Uri.parse(_defaultBaseUrl);
}

Future<void> main(List<String> args) async {
  final baseUrl = _parseBaseUrl(args);
  final client = http.Client();
  try {
    final results = await verifyPreprodHealth(baseUrl: baseUrl, client: client);
    stdout.writeln('| Check | Status | HTTP | Detail |');
    stdout.writeln('| :--- | :---: | :---: | :--- |');
    for (final r in results) {
      final status = r.ok ? 'PASS' : 'FAIL';
      final code = r.statusCode?.toString() ?? '-';
      stdout.writeln('| `${r.name}` | $status | $code | ${r.detail} |');
    }
    exitCode = results.every((r) => r.ok) ? 0 : 1;
  } finally {
    client.close();
  }
}
