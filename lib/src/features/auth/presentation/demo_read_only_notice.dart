import 'package:flutter/material.dart';

import '../domain/preprod_demo_account.dart';

/// Shown when a pre-prod demo session keeps a change only on this device.
const String kDemoReadOnlyNotice = "Demo mode is read-only, changes aren't saved";

/// True only for an opted-in demo build while a demo session is active.
bool demoReadOnlyNoticeVisible({bool optIn = kPreProdDemoAccountOptIn, bool? demoActive}) =>
    optIn && (demoActive ?? preProdDemoSessionStore.isActive);

/// Shows the demo read-only notice. Does nothing outside a demo session.
void showDemoReadOnlyNotice(BuildContext context, {bool optIn = kPreProdDemoAccountOptIn}) {
  if (!demoReadOnlyNoticeVisible(optIn: optIn)) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    const SnackBar(
      key: Key('demo_read_only_snackbar'),
      content: Text(kDemoReadOnlyNotice),
      duration: Duration(seconds: 4),
    ),
  );
}
