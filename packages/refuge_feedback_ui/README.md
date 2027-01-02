# refuge_feedback_ui

Reusable Refuge private member feedback sheet and form UI.

## What this package owns

- `RefugeFeedbackSheet` — modal bottom sheet shell with safe-area bottom inset (`RefugeFeedbackBottomInset`), large-text header scrolling, unsaved-draft protection (`confirmDiscardDraft`), and optional leading tab slot.
- `RefugeFeedbackForm` — `HookWidget` feedback form with 1–5 literal star ratings, 3-intent sentiment cards, message & optional contact validation (`RefugeFeedbackContactValidator`), scribble screenshot attachment via `refuge_drawing_canvas_ui`, submission sink I/O boundary (`RefugeFeedbackSubmissionSink`), and local submission receipts (`RefugeFeedbackReceiptStore`).
- `RefugeFeedbackCopy` — tenant-overridable strings for the sheet, form, and drawing canvas.

## Commands

```bash
flutter pub get
flutter analyze --fatal-infos .
flutter test
```

## Example app & integration tests

```bash
cd example
flutter pub get
flutter test integration_test/feedback_ui_integration_test.dart
```
