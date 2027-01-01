# refuge_welcome_ui

Unchanged Belong 1.0 first-visit welcome card and experimental preview dialog, extracted as a
standalone UI package.

This package depends only on Flutter and `flutter_hooks`, with no backend, auth, or state-management
dependencies.

## Exports

- `RefugeFirstVisitWelcomeCard` — calm, skippable post-sign-in display name and optional affiliation
  card.
- `ExperimentalPreviewDialog`, `ExperimentalPreviewEntry`, `experimentalPreviewEntries` — dialog
  explaining enabled preview features and where to find them.

## Example

Run the standalone example, which keeps its profile in memory, from this package directory:

    cd example
    flutter pub get
    flutter run -d chrome

To run its integration tests in headless Chrome, start a matching ChromeDriver on port 4444 and run
from the example directory:

    flutter drive --driver=test_driver/integration_test.dart --target=integration_test/welcome_flow_test.dart -d web-server --browser-name chrome --headless
