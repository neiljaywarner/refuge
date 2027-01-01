import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_example/src/accountability_app.dart';
import 'package:refuge_accountability_example/src/shared_calm_card.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

class _EmptyRepo implements AccountabilityRepository {
  @override
  Future<void> close() async {}
  @override
  Future<AccountabilityGoal> createGoal(AccountabilityGoal goal) => throw UnimplementedError();
  @override
  Future<List<PartnerSafeExport>> exportPartnerSafeSnapshots({DateTime? now}) async => const [];
  @override
  Future<bool> isModuleEnabled() async => false;
  @override
  Future<GoalLatestState?> readLatestState(String goalId, {DateTime? now}) async => null;
  @override
  Future<List<GoalLatestState>> readLatestStates({DateTime? now}) async => const [];
  @override
  Future<CalibrationEvent> saveCalibrationEvent(CalibrationEvent event) =>
      throw UnimplementedError();
  @override
  Future<CheckIn> saveCheckIn(CheckIn checkIn) => throw UnimplementedError();
  @override
  Future<void> setModuleEnabled({required bool enabled}) async {}
  @override
  Future<AccountabilityGoal> updateGoal(AccountabilityGoal goal) => throw UnimplementedError();
}

void main() {
  group('SharedCalmCardCodec', () {
    test('round-trips Unicode titles with allowlisted fields only', () {
      final goal = AccountabilityGoal.create(title: 'Morning café walk 🌿 朝の散歩');
      final checkIn = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.onTrack,
        privateNote: 'PRIVATE_NOTE_MUST_NOT_APPEAR',
      );
      final card = SharedCalmCard.fromGoalState(
        goal: goal,
        latestCheckIn: checkIn,
        settledRhythm: RhythmTier.steady,
      );

      final uri = SharedCalmCardCodec.buildShareUri(
        baseUri: Uri.parse('https://example.org/'),
        card: card,
      );
      final textMessage = card.toReadableText(shareUri: uri);
      expect(textMessage, isNot(contains('PRIVATE_NOTE_MUST_NOT_APPEAR')));
      expect(textMessage, isNot(contains(goal.id)));

      final decoded = SharedCalmCardCodec.decode(textMessage);
      expect(decoded, isA<SharedCalmCardOk>());
      final ok = decoded as SharedCalmCardOk;
      expect(ok.card, card);
    });

    test('rejects malformed, oversized, wrong-version, and extra-field links', () {
      expect(SharedCalmCardCodec.decode('not a link'), isA<SharedCalmCardError>());
      expect(
        SharedCalmCardCodec.decode('https://example.org/#/card?v=1&d=!!!bad!!!'),
        isA<SharedCalmCardError>(),
      );
      expect(
        SharedCalmCardCodec.decode('https://example.org/#/card?v=99&d=e30'),
        isA<SharedCalmCardError>(),
      );
      expect(
        SharedCalmCardCodec.decode('https://example.org/#/card?v=1&d=${'a' * 1200}'),
        isA<SharedCalmCardError>(),
      );

      // Extra private field injected into payload must be rejected.
      final sneaky = base64Url.encode(
        utf8.encode(
          jsonEncode({
            'v': 1,
            't': 'Walk',
            's': 'Checked In',
            'r': 'Gentle (1x/wk)',
            'privateNote': 'secret',
          }),
        ),
      );
      expect(
        SharedCalmCardCodec.decode('https://example.org/#/card?v=1&d=$sneaky'),
        isA<SharedCalmCardError>(),
      );
    });
  });

  group('SharedCalmCardScreen widget tests at 2.0x text scale', () {
    testWidgets('opens read-only card without opt-in and fits 320x640 at 2.0x text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const card = SharedCalmCard(
        goalTitle: 'Evening tea & stretch 🍵',
        statusLabel: 'Need Grace',
        rhythmLabel: 'Gentle (1x/wk)',
      );
      final uri = SharedCalmCardCodec.buildShareUri(
        baseUri: Uri.parse('https://example.org/'),
        card: card,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
          child: RefugeAccountabilityApp(
            repository: _EmptyRepo(),
            initialSharedCardInput: uri.toString(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shared Calm Card'), findsOneWidget);
      expect(find.text('Evening tea & stretch 🍵'), findsOneWidget);
      expect(find.text('Need Grace'), findsOneWidget);
      expect(find.text('Gentle (1x/wk)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows calm error for malformed link at 2.0x text scale', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
          child: RefugeAccountabilityApp(
            repository: _EmptyRepo(),
            initialSharedCardInput: 'https://example.org/#/card?v=1&d=broken',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not open calm card'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
