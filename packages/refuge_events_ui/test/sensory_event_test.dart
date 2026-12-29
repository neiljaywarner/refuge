import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_events_ui/refuge_events_ui.dart';

void main() {
  test('sampleEvents keeps three Belong 1.0 seed gatherings', () {
    final events = SensoryEvent.sampleEvents();
    expect(events.length, 3);
    expect(events.map((event) => event.id).toList(), [
      'event-weekly-online',
      'event-board-games',
      'event-silent-cowork',
    ]);
    final boardGames = events.firstWhere((event) => event.id == 'event-board-games');
    expect(boardGames.quietRoomAvailable, isTrue);
    expect(boardGames.lightingLevel, contains('Soft warm lamps'));
    expect(boardGames.soundLevel, contains('Low ambient'));
    expect(boardGames.userRsvpd, isFalse);
  });

  test('copyWith updates RSVP and count without changing other fields', () {
    const event = SensoryEvent(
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
    );

    final rsvpd = event.copyWith(userRsvpd: true, rsvpCount: event.rsvpCount + 1);
    expect(rsvpd.userRsvpd, isTrue);
    expect(rsvpd.rsvpCount, 5);
    expect(rsvpd.id, event.id);
    expect(rsvpd.title, event.title);
    expect(rsvpd.location, event.location);
    expect(rsvpd.lightingLevel, event.lightingLevel);
  });

  test('EventsUiCopy defaults keep Belong 1.0 header and RSVP labels', () {
    const copy = EventsUiCopy();
    expect(copy.viewTitle, 'Actually Autistic Events');
    expect(copy.comingSoonTitle, 'Coming Soon');
    expect(copy.comingSoonSubtitle, 'Upcoming sensory-friendly meetups & gatherings');
    expect(copy.rsvpLabel, 'RSVP');
    expect(copy.cancelRsvpLabel, 'Cancel RSVP');
    expect(copy.backToEventsLabel, 'Back to events');
    expect(copy.quietRoomAvailable, 'Quiet room available');
  });
}
