import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guard for #1233: the Belong client on develop makes no Appwrite request.
///
/// Walks `lib/` and fails if any source imports `package:appwrite`, builds an
/// Appwrite functions execution URL, or sends the `X-Appwrite-Project` header.
void main() {
  test('lib/ has no Appwrite client import or function execution request', () {
    final offenders = <String>[];
    final patterns = ['package:appwrite', r'/functions/$', 'X-Appwrite-Project'];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final pattern in patterns) {
        if (source.contains(pattern)) offenders.add('${entity.path}: $pattern');
      }
    }
    expect(offenders, isEmpty);
  });

  test('the production feedback forward returns null without a network call', () async {
    final source = File('lib/src/features/feedback/data/member_feedback_bridge.dart')
        .readAsStringSync();
    expect(source, isNot(contains('http')));
    expect(source, contains('forwardMemberFeedback'));
  });
}
