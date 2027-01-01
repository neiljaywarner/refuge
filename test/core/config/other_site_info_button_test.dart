import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/other_site_info_button.dart';

void main() {
  test('preview notice stays free of alternate domains', () {
    final notice = OtherSiteNotice.forFlavor(AppFlavor.dev);
    expect(notice.message, contains('preview of Belong'));
    expect(notice.message, isNot(contains('http')));
    expect(notice.message, isNot(contains('web.app')));
    expect(notice.message, isNot(contains('development site')));
  });

  test('public notice stays free of alternate domains', () {
    final notice = OtherSiteNotice.forFlavor(AppFlavor.prod);
    expect(notice.message, contains('public community site'));
    expect(notice.message, isNot(contains('http')));
    expect(notice.message, isNot(contains('web.app')));
  });

  testWidgets('info icon opens the site explanation without hostnames', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OtherSiteInfoButton(flavor: AppFlavor.prod)),
      ),
    );

    await tester.tap(find.byKey(const Key('other_site_info_button')));
    await tester.pumpAndSettle();

    expect(find.text('Which site is this?'), findsOneWidget);
    expect(find.textContaining('public community site'), findsOneWidget);
    expect(find.textContaining('web.app'), findsNothing);
  });
}
