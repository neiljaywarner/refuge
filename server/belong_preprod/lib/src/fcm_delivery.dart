import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'http_limits.dart';

class PushHttpRequest {
  const PushHttpRequest(this.method, this.uri, {this.headers = const {}, this.body = ''});

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String body;
}

class PushHttpResponse {
  const PushHttpResponse(this.status, this.body);

  final int status;
  final String body;
}

typedef PushHttpTransport = Future<PushHttpResponse> Function(PushHttpRequest request);

/// Bounded HTTP call. Does not follow redirects, so credentials stay with
/// the intended Google endpoint.
Future<PushHttpResponse> sendPushHttp(PushHttpRequest request) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    return await (() async {
      final req = await client.openUrl(request.method, request.uri);
      req.followRedirects = false;
      request.headers.forEach(req.headers.set);
      if (request.body.isNotEmpty) req.add(utf8.encode(request.body));
      final response = await req.close();
      final body = await readUtf8BodyBounded(response);
      return PushHttpResponse(response.statusCode, body);
    }()).timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

/// FCM HTTP v1 authenticated with a server-only Google service account.
class FcmServiceAccountDelivery {
  FcmServiceAccountDelivery._({
    required this.projectId,
    required this._email,
    required this._key,
    required this._transport,
    required this._clock,
  });

  /// Returns null when the credential is absent or invalid. Never logs it.
  static FcmServiceAccountDelivery? fromJson(
    String? raw, {
    PushHttpTransport transport = sendPushHttp,
    DateTime Function()? clock,
  }) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final data = jsonDecode(raw) as Map<String, Object?>;
      final project = data['project_id'];
      final email = data['client_email'];
      final pem = data['private_key'];
      if (project is! String ||
          !RegExp(r'^[a-z][a-z0-9-]{0,62}$').hasMatch(project) ||
          email is! String ||
          email.isEmpty ||
          pem is! String) {
        return null;
      }
      return FcmServiceAccountDelivery._(
        projectId: project,
        email: email,
        key: _parsePrivateKey(pem),
        transport: transport,
        clock: clock ?? DateTime.now,
      );
    } catch (_) {
      return null;
    }
  }

  static const _oauth = 'https://oauth2.googleapis.com/token';

  final String projectId;
  final String _email;
  final RSAPrivateKey _key;
  final PushHttpTransport _transport;
  final DateTime Function() _clock;
  String? _accessToken;
  DateTime? _expiresAt;
  Future<String>? _refreshing;

  Future<bool> send(Map<String, Object?> payload) async {
    try {
      final access = await _token();
      final response = await _transport(
        PushHttpRequest(
          'POST',
          Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send'),
          headers: {'authorization': 'Bearer $access', 'content-type': 'application/json'},
          body: jsonEncode(payload),
        ),
      );
      if (response.status == 401) {
        _accessToken = null;
        _expiresAt = null;
      }
      return response.status >= 200 && response.status < 300;
    } catch (_) {
      return false;
    }
  }

  Future<String> _token() async {
    final cached = _accessToken;
    final expires = _expiresAt;
    if (cached != null && expires != null && _clock().isBefore(expires)) return cached;
    final pending = _refreshing;
    if (pending != null) return pending;
    final future = _refresh();
    _refreshing = future;
    try {
      return await future;
    } finally {
      _refreshing = null;
    }
  }

  Future<String> _refresh() async {
    final now = _clock().toUtc();
    final iat = now.millisecondsSinceEpoch ~/ 1000;
    final header = _b64(utf8.encode(jsonEncode({'alg': 'RS256', 'typ': 'JWT'})));
    final claims = _b64(
      utf8.encode(
        jsonEncode({
          'iss': _email,
          'scope': 'https://www.googleapis.com/auth/firebase-messaging',
          'aud': _oauth,
          'iat': iat,
          'exp': iat + 3600,
        }),
      ),
    );
    final input = '$header.$claims';
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(_key));
    final signature = signer.generateSignature(Uint8List.fromList(utf8.encode(input)));
    final assertion = '$input.${_b64(signature.bytes)}';
    final response = await _transport(
      PushHttpRequest(
        'POST',
        Uri.parse(_oauth),
        headers: {'content-type': 'application/x-www-form-urlencoded'},
        body: Uri(
          queryParameters: {
            'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
            'assertion': assertion,
          },
        ).query,
      ),
    );
    if (response.status != 200) {
      throw const HttpException('FCM authentication failed');
    }
    final data = jsonDecode(response.body) as Map<String, Object?>;
    final token = data['access_token'];
    final seconds = data['expires_in'];
    if (token is! String || token.isEmpty || seconds is! num || seconds <= 0) {
      throw const HttpException('FCM authentication failed');
    }
    _accessToken = token;
    final lifetime = seconds.toInt();
    _expiresAt = now.add(Duration(seconds: lifetime > 60 ? lifetime - 60 : lifetime));
    return token;
  }
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

RSAPrivateKey _parsePrivateKey(String pem) {
  final normalized = pem.replaceAll(r'\n', '\n').trim();
  final lines = normalized.split(RegExp(r'\r?\n'));
  if (lines.length < 3) throw const FormatException('invalid key');
  final der = base64.decode(lines.sublist(1, lines.length - 1).join());
  var root = _Der(der).read(0x30);
  if (lines.first.contains('BEGIN RSA PRIVATE KEY')) {
    // PKCS#1.
  } else if (lines.first.contains('BEGIN PRIVATE KEY')) {
    final wrapper = _Der(root);
    wrapper.read(0x02);
    wrapper.read(0x30);
    root = wrapper.read(0x04);
  } else {
    throw const FormatException('invalid key');
  }
  if (lines.first.contains('BEGIN PRIVATE KEY')) {
    root = _Der(root).read(0x30);
  }
  final rsa = _Der(root);
  final values = [for (var i = 0; i < 6; i++) _integer(rsa.read(0x02))];
  return RSAPrivateKey(values[1], values[3], values[4], values[5]);
}

BigInt _integer(Uint8List bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}

class _Der {
  _Der(this.bytes);

  final Uint8List bytes;
  var _offset = 0;

  Uint8List read(int tag) {
    if (_offset + 2 > bytes.length || bytes[_offset++] != tag) {
      throw const FormatException('invalid key');
    }
    var length = bytes[_offset++];
    if ((length & 0x80) != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || _offset + count > bytes.length) {
        throw const FormatException('invalid key');
      }
      length = 0;
      for (var i = 0; i < count; i++) {
        length = (length << 8) | bytes[_offset++];
      }
    }
    if (_offset + length > bytes.length) throw const FormatException('invalid key');
    final result = Uint8List.sublistView(bytes, _offset, _offset + length);
    _offset += length;
    return result;
  }
}
