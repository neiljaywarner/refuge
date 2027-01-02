import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Compact non-production marker shown in the app bar (VGV-style visibility).
///
/// User-facing release builds hide this chip. Debug builds keep it so
/// developers can still tell flavors apart.
class FlavorEnvironmentChip extends StatelessWidget {
  const FlavorEnvironmentChip({super.key, required this.tag, this.debugMode = kDebugMode});

  final String tag;

  /// Defaults to [kDebugMode]. Pass false to assert the user-facing hide path.
  final bool debugMode;

  @override
  Widget build(BuildContext context) {
    if (!debugMode) return const SizedBox.shrink();
    return Semantics(
      label: '$tag environment',
      child: Container(
        key: Key('flavor_environment_chip_$tag'),
        padding: const .symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.amber.shade100,
          borderRadius: .circular(4),
          border: Border.all(color: Colors.amber.shade800, width: 0.75),
        ),
        child: Text(
          tag,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: Colors.amber.shade900,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}
