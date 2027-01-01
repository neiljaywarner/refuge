// ignore: avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:html' as html;

import 'bema_calendar_download_stub.dart';

/// Triggers a browser download for an `.ics` calendar file on Flutter web.
Future<bool> downloadBemaCalendarIcs({
  required String filename,
  required String icsContents,
}) async {
  final bytes = utf8.encode(icsContents);
  final blob = html.Blob(<dynamic>[bytes], 'text/calendar;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..download = filename.endsWith('.ics') ? filename : '$filename.ics'
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
  return true;
}
