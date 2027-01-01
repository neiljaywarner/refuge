import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/demo_read_only_notice.dart';

void main() {
  tearDown(preProdDemoSessionStore.clear);

  test('notice is limited to an opted-in active demo session', () {
    expect(demoReadOnlyNoticeVisible(optIn: true, demoActive: true), isTrue);
    expect(demoReadOnlyNoticeVisible(optIn: true, demoActive: false), isFalse);
    expect(demoReadOnlyNoticeVisible(optIn: false, demoActive: true), isFalse);
  });

  testWidgets('demo session shows the read-only notice', (tester) async {
    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDemoReadOnlyNotice(context, optIn: true),
              child: const Text('publish'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('publish'));
    await tester.pump();
    expect(find.byKey(const Key('demo_read_only_snackbar')), findsOneWidget);
    expect(find.text(kDemoReadOnlyNotice), findsOneWidget);
  });

  testWidgets('non-demo session does not show the read-only notice', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDemoReadOnlyNotice(context, optIn: true),
              child: const Text('publish'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('publish'));
    await tester.pump();
    expect(find.byKey(const Key('demo_read_only_snackbar')), findsNothing);
  });
}
