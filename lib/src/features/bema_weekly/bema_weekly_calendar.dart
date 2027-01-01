import 'bema_weekly_study.dart';

/// IANA timezone for the recurring BEMA gathering.
const String kBemaGatheringTimeZone = 'America/Chicago';

const Duration kBemaGatheringDuration = Duration(hours: 1);

/// App URL that opens this week's discussion in the BEMA web app.
String bemaWeeklyDiscussionAppLink({required String websiteUrl, required BemaWeeklyStudy study}) {
  final base = websiteUrl.endsWith('/') ? websiteUrl : '$websiteUrl/';
  return '${base}#${study.discussionPostId}';
}

/// Calendar title for the weekly gathering.
String bemaGatheringCalendarTitle(BemaWeeklyStudy study) =>
    'BEMA ${study.episodeNumber} discussion: ${study.title}';

/// Plain-text description for calendar exports (no personal data).
String bemaGatheringCalendarDescription({required BemaWeeklyStudy study, required String appLink}) {
  return [
    '${study.subtitle}.',
    'Join the BEMA Discussion Group for this week\'s questions and conversation.',
    appLink,
  ].join('\n');
}

/// Escapes text for RFC 5545 `TEXT` values in `.ics` files.
String escapeIcsText(String input) {
  return input
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\r\n', r'\n')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\n');
}

/// Formats a Chicago wall time for `DTSTART;TZID=America/Chicago` (`YYYYMMDDTHHMMSS`).
String formatIcsChicagoDateTime(DateTime chicagoWallFields) {
  final y = chicagoWallFields.year.toString().padLeft(4, '0');
  final mo = chicagoWallFields.month.toString().padLeft(2, '0');
  final d = chicagoWallFields.day.toString().padLeft(2, '0');
  final h = chicagoWallFields.hour.toString().padLeft(2, '0');
  final mi = chicagoWallFields.minute.toString().padLeft(2, '0');
  final s = chicagoWallFields.second.toString().padLeft(2, '0');
  return '$y$mo${d}T$h$mi$s';
}

/// Minimal `VTIMEZONE` for [kBemaGatheringTimeZone] (US rules, second Sun Mar / first Sun Nov).
final String kBemaChicagoIcsVtimezone = [
  'BEGIN:VTIMEZONE',
  'TZID:America/Chicago',
  'BEGIN:DAYLIGHT',
  'TZOFFSETFROM:-0600',
  'TZOFFSETTO:-0500',
  'TZNAME:CDT',
  'DTSTART:19700308T020000',
  'RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=2SU',
  'END:DAYLIGHT',
  'BEGIN:STANDARD',
  'TZOFFSETFROM:-0500',
  'TZOFFSETTO:-0600',
  'TZNAME:CST',
  'DTSTART:19701101T020000',
  'RRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU',
  'END:STANDARD',
  'END:VTIMEZONE',
].join('\r\n');

/// Chicago wall start/end for the next gathering from [now].
({DateTime start, DateTime end}) bemaNextGatheringChicagoWindow(DateTime now) {
  final start = bemaNextGatheringChicagoWallClock(now);
  final end = start.add(kBemaGatheringDuration);
  return (start: start, end: end);
}

/// Builds a minimal RFC 5545 calendar invite for the next BEMA gathering.
String buildBemaGatheringIcs({
  required BemaWeeklyStudy study,
  required String appLink,
  required DateTime now,
  DateTime? stampUtc,
}) {
  final window = bemaNextGatheringChicagoWindow(now);
  final stamp = stampUtc ?? DateTime.now().toUtc();
  final uid =
      'bema-week-${study.episodeNumber}-${window.start.year}'
      '${window.start.month.toString().padLeft(2, '0')}'
      '${window.start.day.toString().padLeft(2, '0')}@bemadiscipleship.com';
  final summary = escapeIcsText(bemaGatheringCalendarTitle(study));
  final description = escapeIcsText(
    bemaGatheringCalendarDescription(study: study, appLink: appLink),
  );
  final url = escapeIcsText(appLink);
  final dtStart = formatIcsChicagoDateTime(window.start);
  final dtEnd = formatIcsChicagoDateTime(window.end);
  final dtStamp = formatIcsUtcDateTime(stamp);
  final body = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//BEMA Discussion Group//EN',
    'CALSCALE:GREGORIAN',
    kBemaChicagoIcsVtimezone,
    'BEGIN:VEVENT',
    'UID:$uid',
    'DTSTAMP:$dtStamp',
    'DTSTART;TZID=$kBemaGatheringTimeZone:$dtStart',
    'DTEND;TZID=$kBemaGatheringTimeZone:$dtEnd',
    'SUMMARY:$summary',
    'DESCRIPTION:$description',
    'URL:$url',
    'END:VEVENT',
    'END:VCALENDAR',
  ].join('\r\n');
  return '$body\r\n';
}

String formatIcsUtcDateTime(DateTime utc) {
  final y = utc.year.toString().padLeft(4, '0');
  final mo = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final h = utc.hour.toString().padLeft(2, '0');
  final mi = utc.minute.toString().padLeft(2, '0');
  final s = utc.second.toString().padLeft(2, '0');
  return '${y}${mo}${d}T${h}${mi}${s}Z';
}

/// Google Calendar template URL for the next BEMA gathering.
Uri buildBemaGoogleCalendarUrl({
  required BemaWeeklyStudy study,
  required String appLink,
  required DateTime now,
}) {
  final window = bemaNextGatheringChicagoWindow(now);
  final start = formatIcsChicagoDateTime(window.start);
  final end = formatIcsChicagoDateTime(window.end);
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': bemaGatheringCalendarTitle(study),
    'dates': '$start/$end',
    'details': bemaGatheringCalendarDescription(study: study, appLink: appLink),
    'ctz': kBemaGatheringTimeZone,
  });
}
