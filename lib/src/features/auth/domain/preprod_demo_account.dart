import '../../../core/config/app_flavor.dart';

/// Compile-time opt-in for the pre-prod demo button (`--dart-define=PREPROD_DEMO_ACCOUNT=true`).
const bool kPreProdDemoAccountOptIn = bool.fromEnvironment(
  'PREPROD_DEMO_ACCOUNT',
);

/// Demo account email, supplied only to the pre-prod build (`--dart-define=PREPROD_DEMO_EMAIL=`).
const String kPreProdDemoEmail = String.fromEnvironment('PREPROD_DEMO_EMAIL');

/// Demo account password, supplied only to the pre-prod build.
const String kPreProdDemoPassword = String.fromEnvironment(
  'PREPROD_DEMO_PASSWORD',
);

/// Whether the 1-click pre-prod demo sign-in may be offered.
///
/// Production is always off, whatever the defines say. Outside production the
/// build must opt in and carry both demo credentials.
bool preProdDemoAccountEnabled({
  required AppFlavor flavor,
  required bool optIn,
  required String email,
  required String password,
}) =>
    !flavor.isProduction &&
    optIn &&
    email.trim().isNotEmpty &&
    password.trim().isNotEmpty;

/// Build-time demo account settings.
class PreProdDemoAccountConfig {
  const PreProdDemoAccountConfig({
    required this.optIn,
    required this.email,
    required this.password,
  });

  final bool optIn;
  final String email;
  final String password;

  bool enabledFor(AppFlavor flavor) => preProdDemoAccountEnabled(
    flavor: flavor,
    optIn: optIn,
    email: email,
    password: password,
  );
}

/// Settings compiled into this build.
const preProdDemoAccountConfig = PreProdDemoAccountConfig(
  optIn: kPreProdDemoAccountOptIn,
  email: kPreProdDemoEmail,
  password: kPreProdDemoPassword,
);
