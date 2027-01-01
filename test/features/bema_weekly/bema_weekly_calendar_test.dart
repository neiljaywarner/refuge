import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_calendar.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';

void main() {
  const study = bemaEpisode184;
  const appLink = 'https://bemademo.web.app/#bema-week-184';

  group('next Sunday 7:30 PM America/Chicago', () {
    test('before Sunday evening uses this Sunday', () {
      final window = bemaNextGatheringChicagoWindow(DateTime.utc(2026, 11, 28, 19, 19));
      expect(window.start.year, 2026);
      expect(window.start.month, 11);
      expect(window.start.day, 29);
      expect(window.start.hour, 19);
      expect(window.start.minute, 30);
    });

    test('after Sunday 7:30 PM CT rolls to the following Sunday', () {
      final window = bemaNextGatheringChicagoWindow(DateTime.utc(2026, 11, 30, 1, 31));
      expect(window.start.month, 12);
      expect(window.start.day, 6);
      expect(window.start.hour, 19);
      expect(window.start.minute, 30);
    });

    test('spring-forward Sunday still meets at 7:30 PM local', () {
      final window = bemaNextGatheringChicagoWindow(DateTime.utc(2026, 3, 6, 12));
      expect(window.start.month, 3);
      expect(window.start.day, 8);
      expect(window.start.hour, 19);
      expect(window.start.minute, 30);
      final utc = bemaNextGatheringStartUtc(DateTime.utc(2026, 3, 6, 12));
      expect(utc, DateTime.utc(2026, 3, 9, 0, 30));
    });

    test('fall-back Sunday still meets at 7:30 PM local', () {
      final window = bemaNextGatheringChicagoWindow(DateTime.utc(2026, 10, 30, 12));
      expect(window.start.month, 11);
      expect(window.start.day, 1);
      expect(window.start.hour, 19);
      expect(window.start.minute, 30);
      final utc = bemaNextGatheringStartUtc(DateTime.utc(2026, 10, 30, 12));
      expect(utc, DateTime.utc(2026, 11, 2, 1, 30));
    });
  });

  group('RFC 5545 escaping and structure', () {
    test('escapeIcsText handles special characters', () {
      expect(escapeIcsText(r'a\b'), r'a\\b');
      expect(escapeIcsText('a,b;c'), r'a\,b\;c');
      expect(escapeIcsText('line1\nline2'), r'line1\nline2');
    });

    test('buildBemaGatheringIcs emits valid VCALENDAR and VEVENT', () {
      final ics = buildBemaGatheringIcs(
        study: study,
        appLink: appLink,
        now: DateTime.utc(2026, 11, 28, 19, 19),
        stampUtc: DateTime.utc(2026, 11, 28, 20),
      );
      expect(ics, startsWith('BEGIN:VCALENDAR'));
      expect(ics, contains('VERSION:2.0'));
      expect(ics, contains('BEGIN:VTIMEZONE'));
      expect(ics, contains('TZID:America/Chicago'));
      expect(ics, isNot(contains('METHOD:PUBLISH')));
      expect(ics, contains('BEGIN:VEVENT'));
      expect(ics, contains('END:VEVENT'));
      expect(ics, endsWith('END:VCALENDAR\r\n'));
      expect(ics, contains('DTSTART;TZID=America/Chicago:20261129T193000'));
      expect(ics, contains('DTEND;TZID=America/Chicago:20261129T203000'));
      expect(ics, contains('SUMMARY:BEMA 184 discussion: Revelation — Let the Games Begin'));
      expect(ics, contains('URL:$appLink'));
      expect(ics, isNot(contains('ATTENDEE')));
    });
  });

  group('Google Calendar template URL', () {
    test('encodes query parameters and sets ctz', () {
      final uri = buildBemaGoogleCalendarUrl(
        study: study,
        appLink: appLink,
        now: DateTime.utc(2026, 11, 28, 19, 19),
      );
      expect(uri.host, 'calendar.google.com');
      expect(uri.path, '/calendar/render');
      expect(uri.queryParameters['action'], 'TEMPLATE');
      expect(uri.queryParameters['ctz'], 'America/Chicago');
      expect(uri.queryParameters['dates'], '20261129T193000/20261129T203000');
      expect(uri.queryParameters['text'], 'BEMA 184 discussion: Revelation — Let the Games Begin');
      expect(uri.queryParameters['details'], contains(appLink));
      expect(uri.query, isNot(contains(' ')));
    });
  });
}
