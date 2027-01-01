import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/'
    'preprod_sample_content_panel.dart';

void main() {
  const samples = [
    PreProdSampleReflection(
      id: 'belong-sample-reflection-05',
      spaceTitle: 'Study',
      authorName: 'Community member',
      body: 'Psalm 23 talks about quiet waters.',
      commentCount: 2,
    ),
  ];

  test('client schema includes the pre-prod sample tables', () {
    final names = refugeSyncSchemaFor().tables.map((t) => t.name).toSet();
    expect(names, containsAll(['sanctuary_spaces', 'sanctuary_reflections', 'sanctuary_comments']));
  });

  testWidgets('production never shows the sample panel', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.prod)],
        child: const MaterialApp(home: Scaffold(body: PreProdSampleContentPanel())),
      ),
    );
    expect(find.byKey(const Key('preprod_sample_content_panel')), findsNothing);
  });

  testWidgets('dev with no synced samples shows nothing', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.dev)],
        child: const MaterialApp(home: Scaffold(body: PreProdSampleContentPanel())),
      ),
    );
    expect(find.byKey(const Key('preprod_sample_content_panel')), findsNothing);
  });

  testWidgets('sample list shows space, neutral author, body, and comments', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PreProdSampleContentList(samples: samples)),
      ),
    );
    expect(find.text('Sample reflections'), findsOneWidget);
    expect(find.textContaining('pre-prod'), findsNothing);
    expect(find.text('Study • Community member'), findsOneWidget);
    expect(find.text('Psalm 23 talks about quiet waters.'), findsOneWidget);
    expect(find.text('2 comments'), findsOneWidget);
  });
}
