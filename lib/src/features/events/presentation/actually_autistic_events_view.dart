import 'package:flutter/material.dart';
import 'package:refuge_events_ui/refuge_events_ui.dart';

/// Actually Autistic Events: accessible sample cards with local RSVP only.
///
/// Live calendar sync is still tracked on Issue #28. RSVP stays on-device so
/// parity flows can open a card, toggle RSVP, and restore without writing
/// production event data.
class ActuallyAutisticEventsView extends StatelessWidget {
  const ActuallyAutisticEventsView({super.key, this.onBackToSpaces});

  final VoidCallback? onBackToSpaces;

  @override
  Widget build(BuildContext context) => CommunityEventsView(onBackToSpaces: onBackToSpaces);
}
