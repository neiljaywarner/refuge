import 'package:flutter_test/flutter_test.dart';

import '../../tool/run_parity_suite.dart';

void main() {
  test('renderParityMarkdown emits target, mode, counts, and flow rows', () {
    final md = renderParityMarkdown({
      'target': 'https://belongonthespectrum.web.app',
      'mode': 'v1_firebase',
      'generatedAt': '2026-12-30T00:00:00Z',
      'total': 2,
      'failed': 1,
      'results': [
        {'flow': 'bottom_nav_parity.yaml', 'status': 'PASS', 'exitCode': 0},
        {'flow': 'feature_voting_parity.yaml', 'status': 'FAIL', 'exitCode': 1},
      ],
    });

    expect(md, contains('v1_firebase'));
    expect(md, contains('https://belongonthespectrum.web.app'));
    expect(md, contains('2 (1 failed)'));
    expect(md, contains('`bottom_nav_parity.yaml` | **PASS** | 0 |'));
    expect(md, contains('`feature_voting_parity.yaml` | **FAIL** | 1 |'));
  });
}
