import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_notification_prefs_ui/refuge_notification_prefs_ui.dart';

void main() {
  group('CalmNotificationPreferences', () {
    test('copyWith preserves fields and clears fcmToken when requested', () {
      const initial = CalmNotificationPreferences(
        enabled: true,
        schedule: CalmDigestSchedule.morningOnly,
        fcmToken: 'tok_1',
      );
      final updated = initial.copyWith(clearFcmToken: true, isWebPushUnavailable: true);

      expect(updated.enabled, isTrue);
      expect(updated.schedule, CalmDigestSchedule.morningOnly);
      expect(updated.fcmToken, isNull);
      expect(updated.isWebPushUnavailable, isTrue);
    });

    test('notificationSettingsHelp returns platform-specific guidance', () {
      expect(notificationSettingsHelp(TargetPlatform.android), contains('Android'));
      expect(notificationSettingsHelp(TargetPlatform.iOS), contains('iPhone'));
      expect(notificationSettingsHelp(TargetPlatform.macOS), contains('Mac'));
      expect(notificationSettingsHelp(TargetPlatform.linux), contains('browser'));
    });
  });

  group('RefugeNotificationPreferencesSheet', () {
    testWidgets('toggles alerts, changes schedule, and renders warning states', (tester) async {
      bool? enabledArg;
      CalmDigestSchedule? scheduleArg;
      var previewTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefugeNotificationPreferencesSheet(
              prefs: const CalmNotificationPreferences(
                enabled: false,
                schedule: CalmDigestSchedule.twiceDaily,
                isSystemPermissionDenied: true,
                isWebPushUnavailable: true,
                isIosWebWithoutPwa: true,
              ),
              onSetEnabled: (val) => enabledArg = val,
              onSetSchedule: (schedule) => scheduleArg = schedule,
              onPreviewDebugNotification: () => previewTapped = true,
              showDebugPreview: true,
            ),
          ),
        ),
      );

      expect(find.text('Calm Notification Ethics'), findsOneWidget);
      expect(find.textContaining('Android blocked alerts'), findsOneWidget);
      expect(find.textContaining('Web push alerts are unavailable'), findsOneWidget);
      expect(find.textContaining('Apple iOS Requirement'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('toggle-notifications-switch')));
      await tester.pump();
      expect(enabledArg, isTrue);

      await tester.ensureVisible(find.byKey(const ValueKey('schedule-radio-muted')));
      await tester.tap(find.byKey(const ValueKey('schedule-radio-muted')));
      await tester.pump();
      expect(scheduleArg, CalmDigestSchedule.muted);

      await tester.ensureVisible(
        find.byKey(const ValueKey('preview-calm-shade-notification-button')),
      );
      await tester.tap(find.byKey(const ValueKey('preview-calm-shade-notification-button')));
      await tester.pump();
      expect(previewTapped, isTrue);
    });
  });
}
