import 'package:flutter/foundation.dart';

import '../../../core/config/app_flavor.dart';

/// Compile-time opt-in for the pre-prod demo button (`--dart-define=PREPROD_DEMO_ACCOUNT=true`).
const bool kPreProdDemoAccountOptIn = bool.fromEnvironment('PREPROD_DEMO_ACCOUNT');

/// Whether an auth-stream session ends an active pre-prod demo session.
///
/// A real signed-in member replaces the demo identity. A signed-out Firebase
/// session does not, because the demo runs without a Firebase account.
bool preProdDemoSessionEndsOnSignIn({
  required bool demoActive,
  required bool demoEnabled,
  required bool memberSignedIn,
}) => demoActive && demoEnabled && memberSignedIn;

/// Synthetic user id the pre-prod gateway mints demo tokens for.
const String kPreProdDemoUserId = 'demo-preprod-member';

/// Whether the 1-click pre-prod demo sign-in may be offered.
///
/// Production is always off, whatever the define says. Outside production the
/// build must opt in. No demo credential is compiled into the bundle: the
/// pre-prod gateway mints a short-lived token for [kPreProdDemoUserId].
bool preProdDemoAccountEnabled({required AppFlavor flavor, required bool optIn}) =>
    !flavor.isProduction && optIn;

/// Build-time demo account settings.
class PreProdDemoAccountConfig {
  const PreProdDemoAccountConfig({required this.optIn});

  final bool optIn;

  bool enabledFor(AppFlavor flavor) => preProdDemoAccountEnabled(flavor: flavor, optIn: optIn);
}

/// Settings compiled into this build.
const preProdDemoAccountConfig = PreProdDemoAccountConfig(optIn: kPreProdDemoAccountOptIn);

/// A demo session minted by `POST /api/auth/demo-token` on the pre-prod gateway.
@immutable
class PreProdDemoSession {
  const PreProdDemoSession({required this.token, this.expiresAt});

  /// Short-lived PowerSync + gateway JWT for [kPreProdDemoUserId].
  final String token;

  final DateTime? expiresAt;

  String get userId => kPreProdDemoUserId;
}

/// In-memory holder for the active demo session. Never persisted.
class PreProdDemoSessionStore extends ChangeNotifier {
  PreProdDemoSession? _session;
  int _generation = 0;

  PreProdDemoSession? get session => _session;

  /// Increments whenever a demo session starts or is cleared.
  ///
  /// A renewal captures this before its request and applies the result only if
  /// it is unchanged, so a late response cannot revive or overwrite a session.
  int get generation => _generation;

  bool get isActive => _session != null;

  void start(PreProdDemoSession session) {
    _generation++;
    _session = session;
    notifyListeners();
  }

  /// Replaces the token without notifying listeners.
  ///
  /// A renewal must not look like the demo session ended or restarted, or the
  /// PowerSync bootstrap would disconnect and reconnect mid-refresh.
  void replace(PreProdDemoSession session) {
    _session = session;
  }

  void clear() {
    if (_session == null) return;
    _generation++;
    _session = null;
    notifyListeners();
  }
}

/// Process-wide demo session state.
final preProdDemoSessionStore = PreProdDemoSessionStore();

/// True while a pre-prod demo session is active. Demo traffic must not open
/// Cloud Firestore: the session has no Firebase user, and rules deny it.
bool get preProdDemoSkipsFirestore => preProdDemoSessionStore.isActive;
