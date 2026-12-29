# Feature tests

Gherkin widget tests use [`bdd_widget_test`](https://pub.dev/packages/bdd_widget_test) (#926).

`build.yaml` generates only the opted-in files under `test/features/**/*.feature`.
This first slice opts in `feedback/feedback_sheet_safe_area.feature`.

Regenerate:

```
dart run build_runner build
dart format -l 100 test/features/feedback/feedback_sheet_safe_area_test.dart
```

Commit the generated `*_test.dart`. Do not edit generated tests by hand.
Implement steps under `test/features/step/`. The Vote on Features scenarios
use the in-memory Feature Votes backend, so they stay offline.
