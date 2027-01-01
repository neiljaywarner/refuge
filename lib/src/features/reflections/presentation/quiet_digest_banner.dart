import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../fellowship_spaces/domain/fellowship_space.dart';
import 'reflections_providers.dart';

/// Banner rendering the server-computed QuietDigest aggregate for the active space.
class QuietDigestBanner extends ConsumerWidget {
  final Color primaryColor;
  final bool isContrast;
  final String? legacyMessage;

  const QuietDigestBanner({
    super.key,
    required this.primaryColor,
    required this.isContrast,
    this.legacyMessage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The home screen already resolved the digest from the active repository.
    // Watching quietDigestProvider here reads a root provider whose
    // postRepository dependency may be overridden in a nested scope, which
    // Riverpod rejects.
    final String? message;
    if (legacyMessage != null && legacyMessage!.isNotEmpty) {
      message = legacyMessage;
    } else {
      final activeSpace = ref.watch(activeSpaceKeyProvider);
      final digestAsync = ref.watch(quietDigestProvider(activeSpace));
      message = digestAsync.valueOrNull;
    }
    if (message == null || message.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Semantics(
      identifier: 'quiet_digest_banner',
      container: true,
      label: message,
      child: Container(
        margin: const .fromLTRB(12, 4, 12, 6),
        padding: const .symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isContrast
              ? Colors.yellow.withValues(alpha: 0.1)
              : primaryColor.withValues(alpha: 0.08),
          borderRadius: .circular(8),
          border: Border.all(
            color: isContrast ? Colors.yellow : primaryColor.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.wb_twilight,
                size: 16,
                color: isContrast ? Colors.yellow : primaryColor,
              ),
            ),
            const Gap(8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  fontStyle: FontStyle.italic,
                  color: isContrast
                      ? Colors.yellow
                      : theme.colorScheme.onSurface.withValues(alpha: 0.88),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
