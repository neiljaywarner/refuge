import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_call_token_provider.dart';

void main() {
  const endpoint = 'https://example.com/mintStreamUserToken';
  const minted = 'aaa.bbb.ccc';
  const leaked = 'unit-test-stream-secret';

  HttpStreamCallTokenProvider provider({
    required MockClient client,
    Future<String?> Function()? readIdToken,
    Uri? uri,
  }) {
    final tokenProvider = HttpStreamCallTokenProvider(
      endpoint: uri ?? Uri.parse(endpoint),
      httpClient: client,
      readIdToken: readIdToken ?? () async => 'firebase-id-token',
    );
    addTearDown(tokenProvider.close);
    return tokenProvider;
  }

  test('fetchToken posts a Firebase ID token and never sends STREAM_API_SECRET', () async {
    late http.Request captured;
    final tokenProvider = provider(
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'token': minted, 'expiresAt': 1_700_003_600}), 200);
      }),
    );

    final result = await tokenProvider.fetchToken();
    expect(result.token, minted);
    expect(result.expiresAt, 1_700_003_600);
    expect(result.toString(), isNot(contains(minted)));
    expect(captured.method, 'POST');
    expect(captured.url.toString(), endpoint);
    expect(captured.headers['Authorization'], 'Bearer firebase-id-token');
    expect(captured.headers['Authorization'], isNot(contains(leaked)));
    expect(captured.body, isNot(contains('STREAM_API_SECRET')));
    expect(captured.body, isNot(contains(leaked)));
    expect(jsonDecode(captured.body), isEmpty);
  });

  test('unsigned callers never hit the mint', () async {
    var called = false;
    final tokenProvider = provider(
      client: MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      }),
      readIdToken: () async => null,
    );
    await expectLater(
      tokenProvider.fetchToken(),
      throwsA(
        isA<StreamCallTokenException>().having(
          (error) => error.message,
          'message',
          streamCallTokenSignInRequiredMessage,
        ),
      ),
    );
    expect(called, isFalse);
  });

  test('401, 503, and other failures hide secret material', () async {
    Future<void> expectStatus(int status, String message) async {
      final tokenProvider = provider(
        client: MockClient(
          (request) async => http.Response('{"secret":"$leaked","apiSecret":"$leaked"}', status),
        ),
      );
      await expectLater(
        tokenProvider.fetchToken(),
        throwsA(
          isA<StreamCallTokenException>()
              .having((error) => error.message, 'message', message)
              .having((error) => error.message, 'message', isNot(contains(leaked)))
              .having((error) => error.toString(), 'toString', isNot(contains(leaked))),
        ),
      );
    }

    await expectStatus(401, streamCallTokenSignInRequiredMessage);
    await expectStatus(503, streamCallTokenUnconfiguredMessage);
    await expectStatus(500, streamCallTokenUnavailableMessage);
  });

  test('a success body that echoes a secret is refused', () {
    expect(
      () => parseStreamMintedCallToken(
        jsonEncode({'token': minted, 'expiresAt': 30, 'apiSecret': leaked}),
      ),
      throwsA(
        isA<StreamCallTokenException>().having(
          (error) => error.message,
          'message',
          isNot(contains(leaked)),
        ),
      ),
    );
  });

  test('malformed token payloads become a generic unavailable error', () {
    expect(() => parseStreamMintedCallToken('not-json'), throwsA(isA<StreamCallTokenException>()));
    expect(
      () => parseStreamMintedCallToken(jsonEncode({'token': 'nope', 'expiresAt': 30})),
      throwsA(isA<StreamCallTokenException>()),
    );
    expect(
      () => parseStreamMintedCallToken(jsonEncode({'token': minted, 'expiresAt': 'soon'})),
      throwsA(isA<StreamCallTokenException>()),
    );
  });

  test('cleartext non-loopback endpoints are refused before the request', () async {
    var called = false;
    final tokenProvider = provider(
      uri: Uri.parse('http://example.com/mintStreamUserToken'),
      client: MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );
    await expectLater(tokenProvider.fetchToken(), throwsA(isA<StreamCallTokenException>()));
    expect(called, isFalse);
  });
}
