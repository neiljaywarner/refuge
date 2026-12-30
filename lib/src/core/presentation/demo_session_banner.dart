import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../features/auth/domain/preprod_demo_account.dart';

/// Friendly copy for the demo path. Kept free of environment jargon.
const demoSessionBannerMessage =
    'You are exploring a demo. Look around freely. Posts and saves stay on this device.';

/// Dismissible note that the demo is local to this device.
///
/// [forceVisible] is for the sign-in path, before a session starts. Otherwise
/// the banner follows [preProdDemoSessionStore] and stays hidden outside demo.
class DemoSessionBanner extends HookWidget {
  const DemoSessionBanner({super.key, this.forceVisible = false});

  /// When true, show the banner even if no demo session is active yet.
  final bool forceVisible;

  @override
  Widget build(BuildContext context) {
    final dismissed = useState(false);
    useListenable(preProdDemoSessionStore);
    final visible = forceVisible || preProdDemoSessionStore.isActive;
    if (!visible || dismissed.value) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Material(
      key: const Key('demo_session_banner'),
      color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const .fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                demoSessionBannerMessage,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
              ),
            ),
            IconButton(
              key: const Key('demo_session_banner_dismiss'),
              tooltip: 'Dismiss demo note',
              visualDensity: VisualDensity.compact,
              onPressed: () => dismissed.value = true,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
