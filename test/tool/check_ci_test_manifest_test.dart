import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('belong_ci_manifest_');
    Directory('${temp.path}/test/features').createSync(recursive: true);
    Directory('${temp.path}/tool').createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  void writeTest(String relative) {
    File('${temp.path}/$relative').writeAsStringSync('void main() {}\n');
  }

  test('repo manifest and quarantine cover every test file', () {
    final result = Process.runSync('dart', ['run', 'tool/check_ci_test_manifest.dart']);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, contains('CI test manifest is complete'));
  });

  test('fails when a test file is in neither list', () {
    writeTest('test/features/listed_test.dart');
    writeTest('test/features/forgotten_test.dart');
    File('${temp.path}/tool/ci_widget_test_manifest.txt')
        .writeAsStringSync('test/features/listed_test.dart\n');
    File('${temp.path}/tool/ci_widget_test_quarantine.txt').writeAsStringSync('# empty\n');

    final result = Process.runSync('dart', [
      'run',
      'tool/check_ci_test_manifest.dart',
      '--root',
      temp.path,
    ]);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('test/features/forgotten_test.dart'));
  });

  test('passes when remaining files are quarantined with issue and reason', () {
    writeTest('test/features/listed_test.dart');
    writeTest('test/features/broken_test.dart');
    File('${temp.path}/tool/ci_widget_test_manifest.txt')
        .writeAsStringSync('test/features/listed_test.dart\n');
    File('${temp.path}/tool/ci_widget_test_quarantine.txt').writeAsStringSync(
      'test/features/broken_test.dart | #1165 | finder drifted after home copy change\n',
    );

    final result = Process.runSync('dart', [
      'run',
      'tool/check_ci_test_manifest.dart',
      '--root',
      temp.path,
    ]);

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, contains('1 quarantined'));
  });

  test('fails when a quarantine line has no issue or reason', () {
    writeTest('test/features/broken_test.dart');
    File('${temp.path}/tool/ci_widget_test_manifest.txt').writeAsStringSync('');
    File('${temp.path}/tool/ci_widget_test_quarantine.txt')
        .writeAsStringSync('test/features/broken_test.dart\n');

    final result = Process.runSync('dart', [
      'run',
      'tool/check_ci_test_manifest.dart',
      '--root',
      temp.path,
    ]);

    expect(result.exitCode, 1);
    expect(result.stderr, contains('path | #issue | reason'));
  });
}
