import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_install_ui/refuge_install_ui.dart';

void main() {
  test('PhoneInstallLinks keep Belong 1.0 public install URLs', () {
    expect(PhoneInstallLinks.belongWeb, 'https://belongonthespectrum.web.app');
    expect(
      PhoneInstallLinks.androidBeta,
      'https://appdistribution.firebase.google.com/testerapps/'
      '1:207506875171:android:e578634c4bc21da2b96296',
    );
    expect(
      PhoneInstallLinks.androidBetaSignup,
      'https://appdistribution.firebase.google.com/i/be440f5ac9684d13',
    );
    expect(
      PhoneInstallLinks.firebaseTesterHelp,
      'https://firebase.google.com/docs/app-distribution/get-set-up-as-a-tester?platform=android',
    );
    expect(
      PhoneInstallLinks.firebaseUnknownApps,
      'https://firebase.google.com/docs/app-distribution/troubleshooting?platform=android',
    );
    expect(
      PhoneInstallLinks.googleInstallUnknownApps,
      'https://support.google.com/pixelphone/answer/7391672?hl=en',
    );
    expect(
      PhoneInstallLinks.playProtect,
      'https://support.google.com/android/answer/2812853?hl=en',
    );
    expect(
      PhoneInstallLinks.chromeWebApp,
      'https://support.google.com/chrome/answer/9658361?co=GENIE.Platform%3DAndroid',
    );
    expect(
      PhoneInstallLinks.appleWebApp,
      'https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/ios',
    );
    expect(PhoneInstallLinks.appleTestFlight, 'https://developer.apple.com/testflight/');
  });

  test('PhoneInstallLinkSet defaults match Belong 1.0 links', () {
    const links = PhoneInstallLinkSet();
    expect(links.webApp, PhoneInstallLinks.belongWeb);
    expect(links.androidBeta, PhoneInstallLinks.androidBeta);
    expect(links.androidBetaSignup, PhoneInstallLinks.androidBetaSignup);
    expect(links.firebaseTesterHelp, PhoneInstallLinks.firebaseTesterHelp);
    expect(links.firebaseUnknownApps, PhoneInstallLinks.firebaseUnknownApps);
    expect(links.googleInstallUnknownApps, PhoneInstallLinks.googleInstallUnknownApps);
    expect(links.playProtect, PhoneInstallLinks.playProtect);
    expect(links.chromeWebApp, PhoneInstallLinks.chromeWebApp);
    expect(links.appleWebApp, PhoneInstallLinks.appleWebApp);
    expect(links.appleTestFlight, PhoneInstallLinks.appleTestFlight);
  });

  test('PhoneInstallCopy defaults keep Belong 1.0 header and step labels', () {
    const copy = PhoneInstallCopy();
    expect(copy.appBarTitle, 'Get Belong on your phone');
    expect(copy.summaryTitle, 'A short version');
    expect(copy.openAndroidBeta, 'Open the Android beta');
    expect(copy.androidBetaSignup, 'First time? Sign up with Google');
    expect(copy.pendingStatus, 'Pending');
    expect(copy.iosWebStatus, 'Ready');
    expect(copy.androidWebStatus, 'For testing');
    expect(copy.hideDetails, 'Hide the details');
    expect(copy.moreAboutThis, 'More about this');
  });

  test('PhoneInstallFocus keeps android and ios values', () {
    expect(PhoneInstallFocus.values, [PhoneInstallFocus.android, PhoneInstallFocus.ios]);
  });

  test('openPhoneInstallLink ignores an unparsable URL', () async {
    await openPhoneInstallLink('::not a url::');
  });
}
