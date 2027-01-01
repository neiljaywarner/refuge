import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_moderation_ui/refuge_moderation_ui.dart';
import 'package:refuge_moderation_ui_example/main.dart';

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('non-admin guard hides the badge and ban action', (tester) async {
    final repo = ExampleModerationRepository();
    await tester.pumpWidget(ModerationExampleApp(repository: repo, initiallyAdmin: false));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin_mode_badge')), findsNothing);
    expect(find.byKey(const Key('admin_ban_member_button')), findsNothing);

    await _tap(tester, 'example_admin_switch');
    expect(find.byKey(const Key('admin_mode_badge')), findsOneWidget);
    expect(find.byKey(const Key('admin_ban_member_button')), findsOneWidget);
  });

  testWidgets('ban confirmation cancel writes nothing, confirm pauses the member', (tester) async {
    final repo = ExampleModerationRepository();
    await tester.pumpWidget(ModerationExampleApp(repository: repo));
    await tester.pumpAndSettle();

    await _tap(tester, 'admin_ban_member_button');
    expect(find.textContaining('Ban Sample Member?'), findsOneWidget);
    await _tap(tester, 'cancel_ban_button');
    expect(repo.banCalls, 0);
    expect(repo.isBanned('Sample Member'), isFalse);

    await _tap(tester, 'admin_ban_member_button');
    await _tap(tester, 'confirm_ban_button');
    expect(repo.isBanned('Sample Member'), isTrue);
    expect(find.byKey(const Key('banned_member_banner')), findsOneWidget);
    expect(find.byKey(const Key('example_no_posts')), findsOneWidget);

    await _tap(tester, 'example_view_paused_button');
    expect(find.byKey(const Key('account_paused_lockout')), findsOneWidget);
    expect(find.text(refugePausedAccountMessage), findsOneWidget);
  });

  testWidgets('ban and pause screens fit at 2.0x text scale', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = ExampleModerationRepository();
    await tester.pumpWidget(ModerationExampleApp(repository: repo, textScale: 2));
    await tester.pumpAndSettle();

    await _tap(tester, 'admin_ban_member_button');
    expect(find.byKey(const Key('confirm_ban_button')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, 'confirm_ban_button');
    expect(find.byKey(const Key('banned_member_banner')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tap(tester, 'example_view_paused_button');
    expect(find.byKey(const Key('account_paused_lockout')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
