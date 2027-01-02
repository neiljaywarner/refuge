import 'package:flutter/material.dart';

/// The ordinary in-app banner for a new message. Used only while the app is
/// open; a closed app uses the system notification instead.
abstract final class RefugeMessageArrivalBanner {
  /// Messenger for the root [MaterialApp]. A banner needs this because an
  /// arrival listener is not under a particular screen's [BuildContext].
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Recent banner bodies, so a database snapshot and a foreground push for
  /// the same message do not stack two banners.
  static final Set<String> _shownBodies = <String>{};

  static void show(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty || !_shownBodies.add(trimmed)) return;
    final messenger = messengerKey.currentState;
    if (messenger == null) {
      _shownBodies.remove(trimmed);
      return;
    }
    messenger.clearMaterialBanners();
    messenger.showMaterialBanner(
      MaterialBanner(
        content: Text(trimmed),
        leading: const Icon(Icons.message_outlined),
        actions: [
          TextButton(onPressed: messenger.hideCurrentMaterialBanner, child: const Text('Dismiss')),
        ],
      ),
    );
  }
}
