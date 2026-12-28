import 'package:flutter/material.dart';

import 'events_ui_copy.dart';
import 'sensory_event.dart';

/// Community events: accessible sample cards with local RSVP only.
///
/// Live calendar sync is still tracked on Issue #28. RSVP stays on-device so
/// parity flows can open a card, toggle RSVP, and restore without writing
/// production event data.
class CommunityEventsView extends StatefulWidget {
  const CommunityEventsView({
    super.key,
    this.onBackToSpaces,
    this.events,
    this.copy = const EventsUiCopy(),
  });

  final VoidCallback? onBackToSpaces;
  final List<SensoryEvent>? events;
  final EventsUiCopy copy;

  @override
  State<CommunityEventsView> createState() => _CommunityEventsViewState();
}

class _CommunityEventsViewState extends State<CommunityEventsView> {
  late List<SensoryEvent> _events = widget.events ?? SensoryEvent.sampleEvents();
  final Set<String> _toggledEventIds = <String>{};
  SensoryEvent? _detail;

  @override
  void didUpdateWidget(covariant CommunityEventsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.events == oldWidget.events) return;
    _events = _mergeHostEvents(widget.events ?? SensoryEvent.sampleEvents());
    _syncDetail();
  }

  List<SensoryEvent> _mergeHostEvents(List<SensoryEvent> incoming) {
    final previousById = {for (final event in _events) event.id: event};
    return [
      for (final event in incoming)
        if (_toggledEventIds.contains(event.id) && previousById[event.id] != null)
          event.copyWith(
            userRsvpd: previousById[event.id]!.userRsvpd,
            rsvpCount: previousById[event.id]!.rsvpCount,
          )
        else
          event,
    ];
  }

  void _syncDetail() {
    final detailId = _detail?.id;
    if (detailId == null) return;
    SensoryEvent? match;
    for (final event in _events) {
      if (event.id == detailId) {
        match = event;
        break;
      }
    }
    _detail = match;
  }

  void _toggleRsvp(SensoryEvent event) {
    setState(() {
      _toggledEventIds.add(event.id);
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

  String _locationOf(SensoryEvent event) =>
      event.location.isEmpty ? widget.copy.fallbackLocationLabel : event.location;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = _detail;
    final copy = widget.copy;
    return Semantics(
      identifier: 'actually_autistic_events_view',
      label: copy.viewTitle,
      hint: copy.viewSemanticsHint,
      child: Scaffold(
        appBar: AppBar(
          title: Text(copy.viewTitle),
          leading: widget.onBackToSpaces != null
              ? Semantics(
                  identifier: 'events_back_button',
                  button: true,
                  label: copy.backToSpacesSemanticsLabel,
                  hint: copy.backToSpacesHint,
                  child: IconButton(
                    key: const Key('events-back-button'),
                    tooltip: copy.backToSpacesTooltip,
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

  Widget _buildList(ThemeData theme) {
    final copy = widget.copy;
    return ListView(
      key: const Key('events_list'),
      padding: const .fromLTRB(16, 12, 16, 24),
      children: [
        Semantics(
          identifier: 'events_coming_soon_banner',
          label: copy.comingSoonTitle,
          hint: copy.comingSoonSemanticsHint,
          child: Card(
            key: const Key('events_coming_soon_banner'),
            elevation: 0,
            child: Padding(
              padding: const .all(16),
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    copy.comingSoonTitle,
                    style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(copy.comingSoonSubtitle, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(copy.comingSoonBody, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_events.isEmpty) ...[
          Semantics(
            identifier: 'events_empty_state',
            label: copy.emptyStateTitle,
            hint: copy.emptyStateBody,
            child: Card(
              key: const Key('events_empty_state'),
              elevation: 0,
              child: Padding(
                padding: const .all(16),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      copy.emptyStateTitle,
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(copy.emptyStateBody, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final event in _events) ...[
          _EventCard(
            event: event,
            copy: copy,
            onOpen: () => setState(() => _detail = event),
            onToggleRsvp: () => _toggleRsvp(event),
          ),
          const SizedBox(height: 10),
        ],
        if (widget.onBackToSpaces != null)
          Semantics(
            identifier: 'events_back_to_spaces_button',
            button: true,
            label: copy.backToSpacesButtonLabel,
            hint: copy.backToSpacesHint,
            child: Tooltip(
              message: copy.backToSpacesButtonTooltip,
              child: OutlinedButton.icon(
                key: const Key('events_back_to_spaces_button'),
                onPressed: widget.onBackToSpaces,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: Text(copy.backToSpacesButtonLabel),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDetail(ThemeData theme, SensoryEvent event) {
    final copy = widget.copy;
    final location = _locationOf(event);
    return ListView(
      key: Key('event_detail_${event.id}'),
      padding: const .fromLTRB(16, 12, 16, 24),
      children: [
        Semantics(
          identifier: 'event_detail_${event.id}',
          label: event.title,
          hint: '${event.dateDescription}. ${event.timeDescription}. $location',
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Text(event.title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('${event.dateDescription} · ${event.timeDescription}'),
              Text(location),
              const SizedBox(height: 12),
              Text(event.description),
              const SizedBox(height: 12),
              Text('${copy.lightingPrefix}${event.lightingLevel}'),
              Text('${copy.soundPrefix}${event.soundLevel}'),
              Text(event.quietRoomAvailable ? copy.quietRoomAvailable : copy.quietRoomUnavailable),
              Text(event.maskingPolicy),
              const SizedBox(height: 8),
              Text('${event.rsvpCount}${copy.goingSuffix}'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _RsvpButton(event: event, copy: copy, onPressed: () => _toggleRsvp(event)),
        const SizedBox(height: 8),
        Semantics(
          identifier: 'event_detail_back_button',
          button: true,
          label: copy.backToEventsLabel,
          hint: copy.backToEventsHint,
          child: Tooltip(
            message: copy.backToEventsLabel,
            child: OutlinedButton(
              key: const Key('event_detail_back_button'),
              onPressed: () => setState(() => _detail = null),
              child: Text(copy.backToEventsLabel),
            ),
          ),
        ),
      ],
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.copy,
    required this.onOpen,
    required this.onToggleRsvp,
  });

  final SensoryEvent event;
  final EventsUiCopy copy;
  final VoidCallback onOpen;
  final VoidCallback onToggleRsvp;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'event_card_${event.id}',
    label: event.title,
    hint: copy.eventCardHint,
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
              hint: copy.openEventHint,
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
              child: _RsvpButton(event: event, copy: copy, onPressed: onToggleRsvp),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RsvpButton extends StatelessWidget {
  const _RsvpButton({required this.event, required this.copy, required this.onPressed});

  final SensoryEvent event;
  final EventsUiCopy copy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = event.userRsvpd ? copy.cancelRsvpLabel : copy.rsvpLabel;
    return Semantics(
      identifier: 'event_rsvp_${event.id}',
      button: true,
      label: '$label for ${event.title}',
      hint: copy.rsvpSemanticsHint,
      child: Tooltip(
        message: event.userRsvpd ? copy.cancelRsvpTooltip : copy.rsvpTooltip,
        child: FilledButton.tonal(
          key: Key('rsvp-button-${event.id}'),
          onPressed: onPressed,
          child: Text(label),
        ),
      ),
    );
  }
}
