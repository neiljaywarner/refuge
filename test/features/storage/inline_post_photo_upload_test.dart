import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_composer.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_session_token.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_storage_repository.dart';
import 'package:refuge4serverpod/src/features/storage/data/inline_post_photo_upload.dart';
import 'package:refuge4serverpod/src/features/storage/data/storage_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';

const _gateway = 'https://belong-dev.refugesite.com';
const _pngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const _dataUrl = 'data:image/png;base64,$_pngB64';
const _hosted = '$_gateway/api/media/file/member-1/spaces/general_chat/photo.png';

String _syncJwt() {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final exp = DateTime.now().toUtc().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'member-1', 'aud': 'powersync', 'exp': exp})}.sig';
}

void main() {
  group('uploadInlinePostPhoto', () {
    test('leaves hosted URLs and null unchanged without calling storage', () async {
      final storage = InMemoryStorageRepository();
      expect(
        await uploadInlinePostPhoto(
          storage: storage,
          imageUrl: 'https://example.com/a.png',
          spaceSlug: 'general_chat',
        ),
        'https://example.com/a.png',
      );
      expect(await uploadInlinePostPhoto(storage: storage, imageUrl: null, spaceSlug: 'x'), isNull);
      expect(storage.retainedPaths, isEmpty);
    });

    test('uploads inline bytes through the real in-memory storage and returns its URL', () async {
      final storage = InMemoryStorageRepository();
      final url = await uploadInlinePostPhoto(
        storage: storage,
        imageUrl: _dataUrl,
        spaceSlug: 'general chat!',
        clock: () => DateTime.utc(2027),
      );
      expect(
        url,
        startsWith('https://storage.belongonthespectrum.com/spaces/general-chat-/photo-'),
      );
      expect(url, isNot(startsWith('data:')));
      expect(storage.retainedPaths.single, endsWith('.png'));
    });

    test('picks the extension from the data URL type and falls back to a general space', () async {
      final storage = InMemoryStorageRepository();
      for (final mime in ['jpeg', 'webp', 'gif']) {
        await uploadInlinePostPhoto(
          storage: storage,
          imageUrl: 'data:image/$mime;base64,$_pngB64',
          spaceSlug: '***',
        );
      }
      final paths = storage.retainedPaths.toList();
      expect(paths.every((p) => p.startsWith('spaces/---/')), isTrue);
      expect(paths, hasLength(3));
      expect(paths.any((p) => p.endsWith('.jpg')), isTrue);
      expect(paths.any((p) => p.endsWith('.webp')), isTrue);
      expect(paths.any((p) => p.endsWith('.gif')), isTrue);
    });

    test('unreadable base64 throws a readable error', () async {
      await expectLater(
        uploadInlinePostPhoto(
          storage: InMemoryStorageRepository(),
          imageUrl: 'data:image/png;base64,%%%%',
          spaceSlug: 'general',
        ),
        throwsA(isA<InlinePostPhotoUploadException>()),
      );
    });

    test('storage failures become a friendly message that keeps the draft', () async {
      final repo = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: () async => null,
      );
      await expectLater(
        uploadInlinePostPhoto(storage: repo, imageUrl: _dataUrl, spaceSlug: 'general'),
        throwsA(
          isA<InlinePostPhotoUploadException>().having(
            (e) => e.message,
            'message',
            contains('sign in again'),
          ),
        ),
      );
      final failing = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: () async => _syncJwt(),
        httpClient: MockClient((_) async => http.Response('{}', 500)),
      );
      await expectLater(
        uploadInlinePostPhoto(storage: failing, imageUrl: _dataUrl, spaceSlug: 'general'),
        throwsA(
          isA<InlinePostPhotoUploadException>().having(
            (e) => e.message,
            'message',
            contains('draft is still here'),
          ),
        ),
      );
      expect(const InlinePostPhotoUploadException('x').toString(), contains('x'));
    });
  });

  group('ReflectionComposer photo publish', () {
    late List<String?> published;

    Future<void> pumpComposer(
      WidgetTester tester,
      StorageRepository storage, {
      VoidCallback? onPublished,
    }) async {
      published = [];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [storageRepositoryProvider.overrideWithValue(storage)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReflectionComposer(
                  selectedSpace: 'general_chat',
                  primaryColor: Colors.teal,
                  isContrast: false,
                  isModal: false,
                  isImagePost: true,
                  onSubmit:
                      ({
                        required String content,
                        required String toneTag,
                        String? specialInterestTag,
                        String? imageUrl,
                      }) async {
                        published.add(imageUrl);
                        onPublished?.call();
                        return PostPublishStatus.confirmed;
                      },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reflection_composer_input')).first, 'A photo');
      await tester.enterText(find.byKey(const Key('image_post_url_input')), _dataUrl);
      await tester.pumpAndSettle();
    }

    Future<void> publish(WidgetTester tester) async {
      final button = find.byKey(const Key('publish_reflection_button'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('gateway builds upload the photo and publish the returned URL', (tester) async {
      final paths = <String>[];
      final jwt = _syncJwt();
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': jwt}), 200);
        }
        expect(request.headers['Authorization'] ?? request.headers['authorization'], 'Bearer $jwt');
        final body = jsonDecode(request.body) as Map<String, Object?>;
        expect(body['category'], 'post_media');
        expect(body['contentBase64'], _pngB64);
        return http.Response(jsonEncode({'url': _hosted}), 200);
      });
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: _gateway,
        getIdToken: () async => 'firebase-id-token',
        currentMemberSession: () => 'member-1',
        demoSessions: PreProdDemoSessionStore(),
        httpClient: client,
      );
      final storage = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: source.call,
        httpClient: client,
      );
      await pumpComposer(tester, storage);
      await publish(tester);
      expect(paths, ['/api/auth/token', '/api/media/upload']);
      expect(published, [_hosted]);
    });

    testWidgets('a failed upload shows an error, keeps the draft, and publishes nothing', (
      tester,
    ) async {
      final jwt = _syncJwt();
      final storage = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: () async => jwt,
        httpClient: MockClient((_) async => http.Response('{}', 503)),
      );
      await pumpComposer(tester, storage);
      await publish(tester);
      expect(published, isEmpty);
      expect(find.byKey(const Key('reflection_photo_upload_failed_snackbar')), findsOneWidget);
      expect(find.text('A photo'), findsOneWidget);
      final field = tester.widget<TextField>(find.byKey(const Key('image_post_url_input')));
      expect(field.controller?.text, _dataUrl);
    });

    testWidgets('non-gateway storage keeps the existing inline photo behavior', (tester) async {
      await pumpComposer(tester, InMemoryStorageRepository());
      await publish(tester);
      expect(published, [_dataUrl]);
    });

    testWidgets('demo sessions publish the photo locally without uploading it', (tester) async {
      preProdDemoSessionStore.start(PreProdDemoSession(token: _syncJwt()));
      addTearDown(preProdDemoSessionStore.clear);
      var requests = 0;
      final storage = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: () async => _syncJwt(),
        httpClient: MockClient((_) async {
          requests++;
          return http.Response(jsonEncode({'url': _hosted}), 200);
        }),
      );
      await pumpComposer(tester, storage);
      await publish(tester);
      expect(requests, 0);
      expect(published, [_dataUrl]);
    });

    testWidgets('publishes an uploaded photo with its original destination space', (tester) async {
      final destinations = <String?>[];
      final storage = GatewayStorageRepository(
        gatewayBaseUrl: _gateway,
        getAuthToken: () async => _syncJwt(),
        httpClient: MockClient((_) async => http.Response(jsonEncode({'url': _hosted}), 200)),
      );
      await pumpComposer(
        tester,
        storage,
        onPublished: () => destinations.add(uploadedPhotoDestination),
      );
      await publish(tester);
      expect(published, [_hosted]);
      expect(destinations, ['general_chat']);
      expect(uploadedPhotoDestination, isNull);
    });
  });
}
