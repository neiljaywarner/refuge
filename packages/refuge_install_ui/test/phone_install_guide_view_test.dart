import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_install_ui/refuge_install_ui.dart';

const _genericCopy = PhoneInstallCopy(
  appBarTitle: 'Get the community app on your phone',
  summaryTitle: 'A short version',
  summaryBody: 'The community already works in the browser.',
  summaryNote: 'A home-screen website looks like an app, but it is still the website.',
  androidBetaBlurb: 'This Android open beta is for everyday use until the Play Store opens.',
  playStoreBlurb: 'Searching the Play Store will not find the community app yet.',
  appStoreBlurb: 'Searching the App Store will not find the community app yet.',
  testFlightBlurb: 'Apple’s try-it-early app is not open yet.',
  iosWebBlurb: 'This is how you use the community on an iPhone today.',
  iosWebStep1: '1. Open Safari and go to community.example.',
  androidWebStep1: '1. Open Chrome and go to community.example.',
  openWebAppLabel: 'Open the website',
);

const _genericLinks = PhoneInstallLinkSet(
  webApp: 'https://community.example',
  androidBeta: 'https://example.com/android-beta',
  androidBetaSignup: 'https://example.com/android-beta-signup',
);

void main() {
  testWidgets('default copy renders Belong 1.0 header, summary, and Android beta', (tester) async {
    await _pumpGuide(tester);

    expect(find.text('Get Belong on your phone'), findsOneWidget);
    expect(find.byKey(const ValueKey('phone_install_summary')), findsOneWidget);
    expect(find.textContaining('Firebase is just the Google page'), findsOneWidget);
    expect(find.text('Pending'), findsNWidgets(3));
    expect(find.text('Android open beta'), findsWidgets);
    expect(find.text('Open the Android beta'), findsOneWidget);
    expect(find.byKey(const ValueKey('phone_install_open_beta_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone_install_beta_info')), findsOneWidget);
    expect(find.text('First time? Sign up with Google'), findsOneWidget);
    expect(find.textContaining('not a waitlist'), findsOneWidget);
    expect(
      find.textContaining('You only need this if you are testing the website'),
      findsOneWidget,
    );
    expect(find.textContaining('Open as Web App'), findsNothing);
  });

  testWidgets('custom copy and links replace tenant-specific labels', (tester) async {
    await _pumpGuide(tester, copy: _genericCopy, links: _genericLinks);

    expect(find.text('Get the community app on your phone'), findsOneWidget);
    expect(find.text('The community already works in the browser.'), findsOneWidget);
    expect(find.text('Get Belong on your phone'), findsNothing);
    expect(find.textContaining('Firebase is just the Google page'), findsNothing);
  });

  testWidgets('info button reveals the Google email explanation', (tester) async {
    await _pumpGuide(tester);

    expect(find.textContaining('share your email address with the developer'), findsOneWidget);
    await tester.tap(find.text('Hide the details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('share your email address with the developer'), findsNothing);
    expect(find.textContaining('Allow from this source'), findsNothing);
    expect(find.textContaining('If the warning says the app is harmful, stop'), findsNothing);

    final infoButton = find.byKey(const ValueKey('phone_install_beta_info'));
    await tester.ensureVisible(infoButton);
    await tester.pumpAndSettle();
    await tester.tap(infoButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('share your email address with the developer'), findsOneWidget);
    expect(find.textContaining('Allow from this source'), findsWidgets);
    expect(find.textContaining('If the warning says the app is harmful, stop'), findsOneWidget);
  });

  testWidgets('iPhone website jump opens the home-screen steps', (tester) async {
    await _pumpGuide(tester);

    final iosJump = find.byKey(const ValueKey('phone_install_jump_ios_web'));
    await tester.ensureVisible(iosJump);
    await tester.pumpAndSettle();
    await tester.tap(iosJump);
    await tester.pumpAndSettle();
    expect(find.textContaining('Add to Home Screen'), findsOneWidget);
    expect(find.textContaining('Open as Web App'), findsOneWidget);
  });

  testWidgets('iOS focus opens the website section first', (tester) async {
    await _pumpGuide(tester, focus: PhoneInstallFocus.ios);

    expect(find.textContaining('Add to Home Screen'), findsOneWidget);
    expect(find.textContaining('Open as Web App'), findsOneWidget);
    expect(find.textContaining('share your email address with the developer'), findsNothing);
  });

  testWidgets('custom copy is used in the iPhone website steps', (tester) async {
    await _pumpGuide(
      tester,
      focus: PhoneInstallFocus.ios,
      copy: _genericCopy,
      links: _genericLinks,
    );

    expect(find.text('1. Open Safari and go to community.example.'), findsOneWidget);
    expect(find.text('Open the website'), findsOneWidget);
    expect(find.textContaining('belongonthespectrum.web.app'), findsNothing);
  });

  testWidgets('section toggle hides and shows the details', (tester) async {
    await _pumpGuide(tester);

    expect(find.text('Hide the details'), findsOneWidget);
    await tester.tap(find.text('Hide the details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('share your email address with the developer'), findsNothing);

    await tester.tap(find.text('More about this').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('share your email address with the developer'), findsOneWidget);
  });

  testWidgets('pending store jumps expand Play Store, App Store, and TestFlight', (tester) async {
    await _pumpGuide(tester);

    final playJump = find.byKey(const ValueKey('phone_install_jump_play'));
    await tester.ensureVisible(playJump);
    await tester.pumpAndSettle();
    await tester.tap(playJump);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'When the Play Store listing is ready, this row will open it. Until then, the Android beta above is the real app.',
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const ValueKey('phone_install_jump_app_store')));
    await tester.tap(find.byKey(const ValueKey('phone_install_jump_app_store')));
    await tester.pumpAndSettle();
    expect(find.textContaining('There is no iPhone app to download today'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('phone_install_jump_testflight')));
    await tester.tap(find.byKey(const ValueKey('phone_install_jump_testflight')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belong does not have a TestFlight link yet'), findsOneWidget);
  });
}

Future<void> _pumpGuide(
  WidgetTester tester, {
  PhoneInstallFocus focus = PhoneInstallFocus.android,
  PhoneInstallCopy copy = const PhoneInstallCopy(),
  PhoneInstallLinkSet links = const PhoneInstallLinkSet(),
}) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: PhoneInstallGuideView(focus: focus, copy: copy, links: links),
    ),
  );
  await tester.pumpAndSettle();
}
