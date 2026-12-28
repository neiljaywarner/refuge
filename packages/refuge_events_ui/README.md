# refuge_events_ui

Reusable community events UI extracted from Belong 1.0. The package renders sensory-friendly gathering cards, a detail view, and on-device RSVP. It has no Firebase, Appwrite, Serverpod, or PowerSync coupling.

Default copy and sample cards match the original Belong 1.0 events screen so a thin app wrapper can keep the same layout, typography, spacing, and behavior.

## Install

Add a path dependency from the host app:

```yaml
dependencies:
  refuge_events_ui:
    path: packages/refuge_events_ui
```

## Usage

```dart
import 'package:refuge_events_ui/refuge_events_ui.dart';

CommunityEventsView(
  onBackToSpaces: () {},
  copy: const EventsUiCopy(
    viewTitle: 'Community Events',
    comingSoonSubtitle: 'Upcoming sensory-friendly meetups',
  ),
  events: const [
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
    ),
  ],
);
```

Override `EventsUiCopy` for tenant-specific header, empty-state, RSVP, and fallback link labels. Pass `events` to replace the built-in sample cards.

## Tests

```bash
flutter test
```
