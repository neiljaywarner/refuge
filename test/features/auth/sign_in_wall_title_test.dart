import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';

void main() {
  test('register wall title names the community and does not say sign in', () {
    expect(signInWallTitle(), 'Sign in to Belong on the Spectrum');
    expect(signInWallTitle(registering: true), 'Belong on the Spectrum');
  });
}
