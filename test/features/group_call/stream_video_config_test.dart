import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_video_config.dart';

void main() {
  const dummyKey = 'test-key';
  const dummySecret = 'test-secret';
  const dummyAppId = 'test-app';

  test('fromDefines stays unconfigured without dart-defines', () {
    final config = StreamVideoConfig.fromDefines();
    expect(config.isConfigured, isFalse);
    expect(config.isServerConfigured, isFalse);
    expect(config.apiKey, isEmpty);
    expect(config.apiSecret, isEmpty);
  });

  test('fromMap populates trimmed dummy values', () {
    final config = StreamVideoConfig.fromMap({
      StreamVideoConfig.apiKeyName: '  $dummyKey  ',
      StreamVideoConfig.apiSecretName: '  $dummySecret  ',
      StreamVideoConfig.appIdName: '  $dummyAppId  ',
    });
    expect(config.isConfigured, isTrue);
    expect(config.isServerConfigured, isTrue);
    expect(config.hasAppId, isTrue);
    expect(config.apiKey, dummyKey);
    expect(config.apiSecret, dummySecret);
    expect(config.appId, dummyAppId);
  });

  test('missing names disable calls without throwing', () {
    final config = StreamVideoConfig.fromMap(const {});
    expect(config.isConfigured, isFalse);
    expect(config.isServerConfigured, isFalse);
    expect(config.hasAppId, isFalse);
    expect(config.apiKey, isEmpty);
    expect(config.apiSecret, isEmpty);
    expect(config.appId, isEmpty);
  });

  test('empty and whitespace values disable calls', () {
    for (final blank in ['', ' ', '\t', '\n', '  \t  ']) {
      final config = StreamVideoConfig.fromMap({
        StreamVideoConfig.apiKeyName: blank,
        StreamVideoConfig.apiSecretName: blank,
        StreamVideoConfig.appIdName: blank,
      });
      expect(config.isConfigured, isFalse, reason: 'blank=${blank.runes.toList()}');
      expect(config.isServerConfigured, isFalse);
      expect(config.hasAppId, isFalse);
    }
  });

  test('a key without a secret configures the client only', () {
    final config = StreamVideoConfig.fromMap({StreamVideoConfig.apiKeyName: dummyKey});
    expect(config.isConfigured, isTrue);
    expect(config.isServerConfigured, isFalse);
  });

  test('a secret without a key leaves calls disabled', () {
    final config = StreamVideoConfig.fromMap({StreamVideoConfig.apiSecretName: dummySecret});
    expect(config.isConfigured, isFalse);
    expect(config.isServerConfigured, isFalse);
  });

  test('toString reports presence and never leaks credential material', () {
    final configured = StreamVideoConfig.fromMap({
      StreamVideoConfig.apiKeyName: dummyKey,
      StreamVideoConfig.apiSecretName: dummySecret,
      StreamVideoConfig.appIdName: dummyAppId,
    });
    final text = configured.toString();
    expect(text, contains('isConfigured: true'));
    expect(text, contains('isServerConfigured: true'));
    expect(text, isNot(contains(dummyKey)));
    expect(text, isNot(contains(dummySecret)));
    expect(text, isNot(contains(dummyAppId)));
    expect(text, isNot(contains(StreamVideoConfig.apiKeyName)));
    expect(text, isNot(contains(StreamVideoConfig.apiSecretName)));

    final emptyText = StreamVideoConfig.empty.toString();
    expect(emptyText, contains('isConfigured: false'));
    expect(emptyText, isNot(contains(dummyKey)));
    expect(emptyText, isNot(contains(dummySecret)));
  });

  test('env example lists empty Stream names and gitignore hides real env files', () {
    final example = File('.env.example').readAsStringSync();
    expect(example, contains('${StreamVideoConfig.apiKeyName}='));
    expect(example, contains('${StreamVideoConfig.apiSecretName}='));
    expect(example, contains('${StreamVideoConfig.appIdName}='));
    for (final name in [
      StreamVideoConfig.apiKeyName,
      StreamVideoConfig.apiSecretName,
      StreamVideoConfig.appIdName,
    ]) {
      final matches = RegExp('^$name=(.*)\$', multiLine: true).allMatches(example);
      expect(matches, isNotEmpty, reason: name);
      for (final match in matches) {
        expect(match.group(1)!.trim(), isEmpty, reason: name);
      }
    }

    final gitignore = File('.gitignore').readAsStringSync();
    expect(gitignore, contains('**/.env'));
    expect(gitignore, contains('!.env.example'));
  });

  test('tracked files do not assign a non-empty Stream secret', () {
    final listed = Process.runSync('git', ['ls-files']);
    expect(listed.exitCode, 0);
    final assignment = RegExp(
      r'''^[ \t]*(?:export[ \t]+)?STREAM_API_SECRET[ \t]*=[ \t]*['"]?([^\s'"`,]+)''',
      multiLine: true,
    );
    for (final path in (listed.stdout as String).split('\n')) {
      if (path.isEmpty) continue;
      final file = File(path);
      if (!file.existsSync() || file.lengthSync() > 2 * 1024 * 1024) continue;
      final String text;
      try {
        text = file.readAsStringSync();
      } on FileSystemException {
        continue;
      }
      expect(assignment.hasMatch(text), isFalse, reason: path);
    }
  });
}
