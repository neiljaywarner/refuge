import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/reflections/data/appwrite_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository_factory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    pathProvider,
    (call) async => '.',
  );

  test('the default reflections backend is the Firestore repository', () {
    expect(configuredBackendMode, BackendMode.appwrite);
    expect(PostRepositoryFactory.create(), isA<AppwritePostRepository>());
  });

  test('the Appwrite client factory is gone from develop', () {
    expect(File('lib/src/core/appwrite/appwrite_client_factory.dart').existsSync(), isFalse);
  });
}
