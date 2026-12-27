import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web/PWA smoke host guard refuses production and allows loopback', () async {
    final node = await Process.run('node', ['--version']);
    expect(node.exitCode, 0, reason: 'Node is required for the web/PWA smoke guard check');

    final result = await Process.run('bash', ['tool/run_web_pwa_smoke.sh', '--self-test']);
    expect(
      result.exitCode,
      0,
      reason: 'self-test stdout:\n${result.stdout}\nstderr:\n${result.stderr}',
    );
    expect(result.stdout.toString(), contains('Self-test passed'));
  });
}
