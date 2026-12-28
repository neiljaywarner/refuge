import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/preprod_demo_account.dart';

/// Turns the Firestore network off while the public pre-prod demo account is
/// signed in, so the demo session reads no member reflections, comments,
/// profiles, or messages from the shared Firebase project.
///
/// This limits what the app itself loads. It is not a server-side rule.
class PreProdDemoFirestoreIsolation {
  PreProdDemoFirestoreIsolation({
    required this.flavor,
    this.config = preProdDemoAccountConfig,
    required this._signedInEmails,
    required this._disableNetwork,
    required this._enableNetwork,
  });

  final AppFlavor flavor;
  final PreProdDemoAccountConfig config;
  final Stream<String?> _signedInEmails;
  final Future<void> Function() _disableNetwork;
  final Future<void> Function() _enableNetwork;
  StreamSubscription<String?>? _subscription;
  bool _offline = false;

  /// Whether Firestore is currently held offline for the demo account.
  bool get isOfflineForDemo => _offline;

  void start() =>
      _subscription ??= _signedInEmails.listen((email) => _apply(email));

  Future<void> _apply(String? email) async {
    final demo = isPreProdDemoIdentity(
      flavor: flavor,
      optIn: config.optIn,
      demoEmail: config.email,
      signedInEmail: email,
    );
    if (demo == _offline) return;
    try {
      if (demo) {
        await _disableNetwork();
      } else {
        await _enableNetwork();
      }
      _offline = demo;
    } on Exception catch (error, stack) {
      AppLogger.warning(
        'Pre-prod demo Firestore isolation not applied: $error',
        error,
        stack,
      );
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

/// Starts demo Firestore isolation for opted-in non-production builds.
void startPreProdDemoFirestoreIsolation({required AppFlavor flavor}) {
  if (!preProdDemoAccountConfig.enabledFor(flavor) || Firebase.apps.isEmpty) {
    return;
  }
  PreProdDemoFirestoreIsolation(
    flavor: flavor,
    signedInEmails: FirebaseAuth.instance.authStateChanges().map(
      (user) => user?.email,
    ),
    disableNetwork: FirebaseFirestore.instance.disableNetwork,
    enableNetwork: FirebaseFirestore.instance.enableNetwork,
  ).start();
}
