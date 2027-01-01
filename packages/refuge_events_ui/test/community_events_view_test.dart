import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_events_ui/refuge_events_ui.dart';

const _genericCopy = EventsUiCopy(
  viewTitle: 'Community Events',
  comingSoonSubtitle: 'Upcoming sensory-friendly meetups',
  emptyStateTitle: 'No gatherings listed yet',
  emptyStateBody: 'Check back later for sensory-friendly community events.',
  fallbackLocationLabel: 'Location shared with members',
);

const _genericEvents = [
  SensoryEvent(
    id: 'event-sample-online',
    title: 'Weekly Online Gathering',
    dateDescription: 'Every Tuesday',
    timeDescription: '7:00 PM – 8:00 PM',
    location: 'Online (link posted in the pinned space)',
    description: 'Cameras optional, chat-only welcome.',
    lightingLevel: 'User Controlled (Home)',
    soundLevel: 'Quiet / Turn down volume anytime',
    quietRoomAvailable: true,
    maskingPolicy: 'Come as you are',
    rsvpCount: 4,
  ),
  SensoryEvent(
    id: 'event-sample-quiet',
    title: 'Quiet Co-Working Hour',
    dateDescription: 'Saturday',
    timeDescription: '2:00 PM – 3:30 PM',
    location: '',
    description: 'Work in silent supportive company.',
    lightingLevel: 'User Controlled',
    soundLevel: 'Muted microphones / Text chat only',
    quietRoomAvailable: false,
    maskingPolicy: 'Zero conversation pressure',
    rsvpCount: 2,
    userRsvpd: true,
  ),
];

void main() {
  testWidgets('default copy renders Belong 1.0 header, banner, and sample cards', (tester) async {
    await _pumpView(tester);

    expect(find.text('Actually Autistic Events'), findsWidgets);
    expect(find.text('Coming Soon'), findsOneWidget);
    expect(find.text('Upcoming sensory-friendly meetups & gatherings'), findsOneWidget);
    expect(find.text('Actually Autistic Weekly Online Fellowship'), findsOneWidget);
    expect(find.byKey(const Key('rsvp-button-event-weekly-online')), findsOneWidget);
    expect(find.byKey(const Key('events_empty_state')), findsNothing);
  });

  testWidgets('custom copy and events replace tenant-specific labels', (tester) async {
    await _pumpView(tester, copy: _genericCopy, events: _genericEvents);

    expect(find.text('Community Events'), findsWidgets);
    expect(find.text('Upcoming sensory-friendly meetups'), findsOneWidget);
    expect(find.text('Weekly Online Gathering'), findsOneWidget);
    expect(find.text('Quiet Co-Working Hour'), findsOneWidget);
    expect(find.text('Actually Autistic Events'), findsNothing);
  });

  testWidgets('opening a card shows sensory details and local RSVP', (tester) async {
    await _pumpView(tester, copy: _genericCopy, events: _genericEvents);

    await tester.tap(find.bySemanticsIdentifier('event_open_event-sample-online'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('event_detail_event-sample-online'), findsOneWidget);
    expect(find.text('Quiet room available'), findsOneWidget);
    expect(find.text('Lighting: User Controlled (Home)'), findsOneWidget);
    expect(find.text('4 going'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('event_rsvp_event-sample-online'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel RSVP'), findsWidgets);
    expect(find.text('5 going'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('event_rsvp_event-sample-online'));
    await tester.pumpAndSettle();
    expect(find.text('RSVP'), findsWidgets);
    expect(find.text('4 going'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('event_detail_back_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('event_card_event-sample-online'), findsOneWidget);
  });

  testWidgets('empty location uses the fallback link label on the detail view', (tester) async {
    await _pumpView(tester, copy: _genericCopy, events: _genericEvents);

    await tester.tap(find.bySemanticsIdentifier('event_open_event-sample-quiet'));
    await tester.pumpAndSettle();

    expect(find.text('Location shared with members'), findsOneWidget);
    expect(find.text('No quiet room listed'), findsOneWidget);
    expect(find.text('Cancel RSVP'), findsWidgets);
  });

  testWidgets('empty events list shows parameterized empty-state copy', (tester) async {
    await _pumpView(tester, copy: _genericCopy, events: const []);

    expect(find.byKey(const Key('events_empty_state')), findsOneWidget);
    expect(find.text('No gatherings listed yet'), findsOneWidget);
    expect(find.text('Check back later for sensory-friendly community events.'), findsOneWidget);
    expect(find.byKey(const Key('event_card_event-sample-online')), findsNothing);
  });

  testWidgets('back-to-spaces controls appear when a callback is provided', (tester) async {
    var backCount = 0;
    await _pumpView(
      tester,
      copy: _genericCopy,
      events: _genericEvents,
      onBackToSpaces: () => backCount++,
    );

    expect(find.byKey(const Key('events-back-button')), findsOneWidget);
    expect(find.byKey(const Key('events_back_to_spaces_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('events-back-button')));
    await tester.tap(find.byKey(const Key('events_back_to_spaces_button')));
    expect(backCount, 2);
  });

  testWidgets('parent rebuild with a new events list keeps local RSVP toggles', (tester) async {
    var events = List<SensoryEvent>.of(_genericEvents);
    await tester.pumpWidget(
      MaterialApp(
        home: CommunityEventsView(copy: _genericCopy, events: events),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('event_rsvp_event-sample-online'));
    await tester.pumpAndSettle();
    expect(_rsvpLabel(tester, 'event-sample-online'), 'Cancel RSVP');

    events = [_genericEvents[0].copyWith(title: 'Updated Online Gathering'), _genericEvents[1]];
    await tester.pumpWidget(
      MaterialApp(
        home: CommunityEventsView(copy: _genericCopy, events: events),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Updated Online Gathering'), findsOneWidget);
    expect(_rsvpLabel(tester, 'event-sample-online'), 'Cancel RSVP');

    await tester.tap(find.bySemanticsIdentifier('event_open_event-sample-online'));
    await tester.pumpAndSettle();
    expect(find.text('Updated Online Gathering'), findsWidgets);
    expect(find.text('5 going'), findsOneWidget);
  });

  testWidgets('clearing host events falls back to sample cards and closes stale detail', (
    tester,
  ) async {
    await _pumpView(tester, copy: _genericCopy, events: _genericEvents);

    await tester.tap(find.bySemanticsIdentifier('event_open_event-sample-online'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('event_detail_event-sample-online'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: CommunityEventsView(copy: _genericCopy)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('events_list')), findsOneWidget);
    expect(find.text('Weekly Online Gathering'), findsNothing);
    expect(find.text('Actually Autistic Weekly Online Fellowship'), findsOneWidget);
    expect(find.bySemanticsIdentifier('event_detail_event-sample-online'), findsNothing);
  });

  testWidgets('list and card semantics identifiers stay stable', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpView(tester, copy: _genericCopy, events: _genericEvents);

    expect(find.bySemanticsIdentifier('actually_autistic_events_view'), findsOneWidget);
    expect(find.bySemanticsIdentifier('events_coming_soon_banner'), findsOneWidget);
    expect(find.bySemanticsIdentifier('event_card_event-sample-online'), findsOneWidget);
    expect(find.bySemanticsIdentifier('event_rsvp_event-sample-online'), findsOneWidget);
    expect(find.byTooltip('RSVP on this device'), findsWidgets);
    handle.dispose();
  });
}

String _rsvpLabel(WidgetTester tester, String eventId) {
  final button = tester.widget<FilledButton>(find.byKey(Key('rsvp-button-$eventId')));
  return (button.child! as Text).data!;
}

Future<void> _pumpView(
  WidgetTester tester, {
  EventsUiCopy copy = const EventsUiCopy(),
  List<SensoryEvent>? events,
  VoidCallback? onBackToSpaces,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: CommunityEventsView(copy: copy, events: events, onBackToSpaces: onBackToSpaces),
    ),
  );
  await tester.pumpAndSettle();
}
