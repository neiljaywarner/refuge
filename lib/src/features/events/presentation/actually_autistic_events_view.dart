import 'package:flutter/material.dart';

import '../domain/sensory_event.dart';

/// Actually Autistic Events: accessible sample cards with local RSVP only.
///
/// Live calendar sync is still tracked on Issue #28. RSVP stays on-device so
/// parity flows can open a card, toggle RSVP, and restore without writing
/// production event data.
class ActuallyAutisticEventsView extends StatefulWidget {
  const ActuallyAutisticEventsView({super.key, this.onBackToSpaces});

  final VoidCallback? onBackToSpaces;

  @override
  State<ActuallyAutisticEventsView> createState() => _ActuallyAutisticEventsViewState();
}

class _ActuallyAutisticEventsViewState extends State<ActuallyAutisticEventsView> {
  late List<SensoryEvent> _events = SensoryEvent.sampleEvents();
  SensoryEvent? _detail;

  void _toggleRsvp(SensoryEvent event) {
    setState(() {
      _events = [
        for (final item in _events)
          if (item.id == event.id)
            item.copyWith(
              userRsvpd: !item.userRsvpd,
              rsvpCount: item.userRsvpd ? item.rsvpCount - 1 : item.rsvpCount + 1,
            )
          else
            item,
      ];
      if (_detail?.id == event.id) {
        _detail = _events.firstWhere((item) => item.id == event.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = _detail;
    return Semantics(
      identifier: 'actually_autistic_events_view',
      label: 'Actually Autistic Events',
      hint: 'Sensory-friendly community gatherings. RSVP stays on this device.',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Actually Autistic Events'),
          leading: widget.onBackToSpaces != null
              ? Semantics(
                  identifier: 'events_back_button',
                  button: true,
                  label: 'Back to Spaces',
                  hint: 'Returns to the Spaces directory',
                  child: IconButton(
                    key: const Key('events-back-button'),
                    tooltip: 'Back to Spaces',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: widget.onBackToSpaces,
                  ),
                )
              : null,
        ),
        body: detail == null ? _buildList(theme) : _buildDetail(theme, detail),
      ),
    );
  }

  Widget _buildList(ThemeData theme) => ListView(
    key: const Key('events_list'),
    padding: const .fromLTRB(16, 12, 16, 24),
    children: [
      Semantics(
        identifier: 'events_coming_soon_banner',
        label: 'Coming Soon',
        hint: 'Live calendar sync is not on yet. Sample gatherings stay on this device.',
        child: Card(
          key: const Key('events_coming_soon_banner'),
          elevation: 0,
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  'Coming Soon',
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Upcoming sensory-friendly meetups & gatherings',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Sample cards below stay on this device. RSVP does not send a live signup.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      for (final event in _events) ...[
        _EventCard(
          event: event,
          onOpen: () => setState(() => _detail = event),
          onToggleRsvp: () => _toggleRsvp(event),
        ),
        const SizedBox(height: 10),
      ],
      if (widget.onBackToSpaces != null)
        Semantics(
          identifier: 'events_back_to_spaces_button',
          button: true,
          label: 'Back to spaces',
          hint: 'Returns to the Spaces directory',
          child: Tooltip(
            message: 'Back to spaces',
            child: OutlinedButton.icon(
              key: const Key('events_back_to_spaces_button'),
              onPressed: widget.onBackToSpaces,
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('Back to spaces'),
            ),
          ),
        ),
    ],
  );

  Widget _buildDetail(ThemeData theme, SensoryEvent event) => ListView(
    key: Key('event_detail_${event.id}'),
    padding: const .fromLTRB(16, 12, 16, 24),
    children: [
      Semantics(
        identifier: 'event_detail_${event.id}',
        label: event.title,
        hint: '${event.dateDescription}. ${event.timeDescription}. ${event.location}',
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(event.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('${event.dateDescription} · ${event.timeDescription}'),
            Text(event.location),
            const SizedBox(height: 12),
            Text(event.description),
            const SizedBox(height: 12),
            Text('Lighting: ${event.lightingLevel}'),
            Text('Sound: ${event.soundLevel}'),
            Text(event.quietRoomAvailable ? 'Quiet room available' : 'No quiet room listed'),
            Text(event.maskingPolicy),
            const SizedBox(height: 8),
            Text('${event.rsvpCount} going'),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _RsvpButton(event: event, onPressed: () => _toggleRsvp(event)),
      const SizedBox(height: 8),
      Semantics(
        identifier: 'event_detail_back_button',
        button: true,
        label: 'Back to events',
        hint: 'Returns to the events list',
        child: Tooltip(
          message: 'Back to events',
          child: OutlinedButton(
            key: const Key('event_detail_back_button'),
            onPressed: () => setState(() => _detail = null),
            child: const Text('Back to events'),
          ),
        ),
      ),
    ],
  );
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.onOpen, required this.onToggleRsvp});

  final SensoryEvent event;
  final VoidCallback onOpen;
  final VoidCallback onToggleRsvp;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'event_card_${event.id}',
    label: event.title,
    hint: 'Sensory gathering card with local RSVP',
    child: Card(
      key: Key('event_card_${event.id}'),
      elevation: 0,
      child: Padding(
        padding: const .all(12),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              identifier: 'event_open_${event.id}',
              button: true,
              label: event.title,
              hint: 'Opens sensory details for this gathering',
              child: Tooltip(
                message: 'Open ${event.title}',
                child: ListTile(
                  contentPadding: .zero,
                  title: Text(event.title),
                  subtitle: Text('${event.dateDescription} · ${event.timeDescription}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onOpen,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: _RsvpButton(event: event, onPressed: onToggleRsvp),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RsvpButton extends StatelessWidget {
  const _RsvpButton({required this.event, required this.onPressed});

  final SensoryEvent event;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = event.userRsvpd ? 'Cancel RSVP' : 'RSVP';
    return Semantics(
      identifier: 'event_rsvp_${event.id}',
      button: true,
      label: '$label for ${event.title}',
      hint: 'Keeps RSVP on this device only',
      child: Tooltip(
        message: event.userRsvpd ? 'Cancel local RSVP' : 'RSVP on this device',
        child: FilledButton.tonal(
          key: Key('rsvp-button-${event.id}'),
          onPressed: onPressed,
          child: Text(label),
        ),
      ),
    );
  }
}
