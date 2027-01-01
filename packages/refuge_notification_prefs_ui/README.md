# refuge_notification_prefs_ui

Unchanged Belong 1.0 calm notification preferences models, platform settings help text, and
preferences sheet UI, extracted as a standalone UI package.

This package depends only on Flutter and `equatable`, with no backend, push SDK, or state-management
dependencies.

## Exports

- `CalmDigestSchedule` and `CalmNotificationPreferences` — schedule enum and immutable preferences
  model.
- `notificationSettingsHelp` — platform-specific guidance pointing members to system notification
  settings.
- `RefugeNotificationPreferencesSheet` — pure preferences sheet accepting current state and host
  callbacks (`onSetEnabled`, `onSetSchedule`, optional `onPreviewDebugNotification`).
