import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/quiet_digest_banner.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/tone_filter_row.dart';

void main() {
  testWidgets('ToneFilterRow chips meet 36dp min height, 12px text, and expose filter hint', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {

    String? selected;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ToneFilterRow(
              activeFilter: 'All',
              onSelectFilter: (value) => selected = value,
            ),
          ),
        ),
      ),
    );

    final chipFinder = find.byKey(const Key('tone_filter_chip_all'));
    expect(tester.getSize(chipFinder).height, greaterThanOrEqualTo(36));
    final labelText = tester.widget<Text>(find.text('All'));
    expect(labelText.style?.fontSize, 12);

    final chipSemantics = tester.getSemantics(
      find.bySemanticsIdentifier('tone_filter_chip_all'),
    );
    expect(chipSemantics.hint, contains('Filters reflections by All'));

    await tester.tap(find.byKey(const Key('tone_filter_chip_prayer_request')));
    await tester.pumpAndSettle();
    expect(selected, '[Prayer Request]');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('QuietDigestBanner exposes quiet_digest_banner semantics and readable theme ink', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QuietDigestBanner(
              primaryColor: const Color(0xFF0F766E),
              isContrast: false,
              legacyMessage: 'Three quiet notes shared today.',
            ),
          ),
        ),
      ),
    );

    expect(find.bySemanticsIdentifier('quiet_digest_banner'), findsOneWidget);
    final text = tester.widget<Text>(find.text('Three quiet notes shared today.'));
    expect(text.style?.fontSize, 12.5);
    expect(text.style?.color, isNotNull);
  });
}
