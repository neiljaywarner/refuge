import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart' as sync_mode;
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/profile/data/profile_storage_service.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/saved_posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BackendParityTarget {
  const _BackendParityTarget({required this.label, required this.mode});

  final String label;
  final sync_mode.BackendMode mode;
}

const _targets = [
  _BackendParityTarget(label: 'firestore', mode: .firestore),
  _BackendParityTarget(label: 'powersync', mode: .powersync),
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    VoteStorageService.instance.clear();
    ProfileStorageService.instance.clear();
    resetSavedPostsRepositorySelection();
  });

  tearDown(() async {
    VoteStorageService.instance.clear();
    ProfileStorageService.instance.clear();
    resetSavedPostsRepositorySelection();
  });

  Future<void> pumpParityApp(
    PatrolTester $, {
    required _BackendParityTarget target,
    required SavedPostsRepository savedPostsRepo,
  }) async {
    $.tester.view.physicalSize = const Size(430, 1600);
    $.tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      $.tester.view.resetPhysicalSize();
      $.tester.view.resetDevicePixelRatio();
    });

    await $.pumpWidgetAndSettle(
      RefugeApp(
        repository: LocalPostRepository(isDevMode: true),
        enforceSignIn: false,
        overrides: [
          backendModeProvider.overrideWithValue(target.mode),
          savedPostsBackendModeProvider.overrideWithValue(target.mode),
          savedPostsRepositoryProvider.overrideWithValue(savedPostsRepo),
        ],
      ),
    );
  }

  for (final target in _targets) {
    group('Dual-backend dark-box parity [${target.label}]', () {
      patrolWidgetTest('spaces, reflection publishing, and care reactions match', ($) async {
        final savedRepo = InMemorySavedPostsRepository();
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo);

        expect($('Refuge'), findsOneWidget);
        expect($('David M. (UK)'), findsOneWidget);

        await $(const Key('space_switcher_popup_button')).tap();
        await $('📖 Weekly Study').tap();
        expect($('Pastor Thomas (Melbourne)'), findsOneWidget);
        expect($('David M. (UK)'), findsNothing);

        await $(const Key('space_switcher_popup_button')).tap();
        await $('🙏 Prayer Sanctuary').tap();
        expect($('David M. (UK)'), findsOneWidget);

        const reflection = 'Dark-box parity reflection verified end to end.';
        await $(const Key('reflection_composer_input')).tap();
        await $.pumpAndSettle();
        await $(const Key('reflection_composer_input')).enterText(reflection);
        await $('Publish Reflection').tap();
        await $.pumpAndSettle();

        expect($(reflection), findsOneWidget);

        await $('6 Praying').tap();
        await $.pumpAndSettle();
        expect($('7 Praying'), findsOneWidget);
        expect($('6 Praying'), findsNothing);
      });

      patrolWidgetTest('Vote & Feedback sheet renders roadmap and records a vote', ($) async {
        final savedRepo = InMemorySavedPostsRepository();
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo);

        await $('Vote & Feedback').tap();
        await $.pumpAndSettle();

        expect($('Belong Roadmap & Feedback'), findsOneWidget);
        expect($('Actually Autistic Events Calendar'), findsOneWidget);
        expect($('Google Sign-In (Good Auth)'), findsOneWidget);

        await $.tester.dragUntilVisible(
          find.byKey(const Key('vote_button_planned-native-store-apps')),
          find.byType(ListView).first,
          const Offset(0, -120),
        );
        await $.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('vote_button_planned-native-store-apps')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );

        await $(const Key('vote_button_planned-native-store-apps')).tap();
        await $.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('vote_button_planned-native-store-apps')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
      });
    });
  }
}
