# refuge_search_ui

Reusable community search UI extracted from Belong 1.0. The package renders the keyword field, empty-state copy, matched-tag chips, and a host-provided result list. It stays UI-only, with no backend client coupling.

Default copy matches the original Belong 1.0 search tab so a thin app wrapper can keep the same layout, typography, spacing, icons, and behavior.

## Install

Add a path dependency from the host app:

```yaml
dependencies:
  refuge_search_ui:
    path: packages/refuge_search_ui
```

## Usage

```dart
import 'package:flutter/material.dart';
import 'package:refuge_search_ui/refuge_search_ui.dart';

CommunitySearchView<CommunitySearchItem>(
  items: const [
    CommunitySearchItem(
      id: 'post-sample-prayer',
      authorName: 'Fellow Member',
      toneTag: '[Prayer Request]',
      content: 'Please pray for peace of mind this week.',
    ),
  ],
  itemId: (item) => item.id,
  matchesQuery: (item, query) => communitySearchItemMatches(item: item, query: query),
  matchedTagLabel: (item, query) => communitySearchMatchedTagLabel(item: item, query: query),
  itemBuilder: (context, item) => ListTile(title: Text(item.content)),
);
```

Override `SearchUiCopy` for tenant-specific title, hint text, and empty-state copy. Pass `itemBuilder` so the host can render its own result cards.

## Tests

```bash
flutter test
```
