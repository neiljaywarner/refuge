import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/auth_session.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_card.dart';
import 'package:refuge4serverpod/src/home_screen.dart';

/// Steps for `space_reflections_counter.feature` (#1364).
Post _post(String id, String content, {bool isDemo = false, int minutesAgo = 5}) => Post(
  id: id,
  authorName: 'Member $id',
  spaceKey: 'study',
  toneTag: '[Question]',
  content: content,
  timestamp: DateTime.now().subtract(Duration(minutes: minutesAgo)),
  reactions: const {'peace': 1},
  isDemo: isDemo,
);

LocalPostRepository _studyRepository() => LocalPostRepository(
  initialPosts: [
    _post('member-1', 'A quiet thought on this week of study.', minutesAgo: 10),
    _post('member-2', 'Grateful for the gentle pace of this group.', minutesAgo: 20),
    _post('demo-1', 'Sample reflection from the demo set.', isDemo: true, minutesAgo: 30),
    _post('demo-2', 'Another sample reflection from the demo set.', isDemo: true, minutesAgo: 40),
    _post('junk-1', 'quick test', minutesAgo: 50),
  ],
);

AuthSession _signedInSession() => const AuthSession(
  userId: 'uid-counter',
  displayName: 'Fellow Member',
  email: 'member@example.com',
  bio: '',
  comfortBadges: [],
  isSignedIn: true,
  authMethod: 'in_memory_password',
  emailVerified: true,
);

class _SignedInProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile(
    displayName: 'Fellow Member',
    email: 'member@example.com',
    bio: '',
    comfortBadges: [],
    isSignedIn: true,
  );
}

Future<LocalPostRepository> _openWeeklyStudy(PatrolTester $, {required bool signedIn}) async {
  $.tester.view.devicePixelRatio = 1.0;
  $.tester.view.physicalSize = const Size(1080, 2400);
  addTearDown($.tester.view.resetPhysicalSize);
  addTearDown($.tester.view.resetDevicePixelRatio);
  final repo = _studyRepository();
  await $.pumpWidget(
    RefugeApp(
      repository: repo,
      enforceSignIn: true,
      overrides: [
        authRepositoryProvider.overrideWithValue(
          signedIn
              ? InMemoryAuthRepository(initialSession: _signedInSession())
              : InMemoryAuthRepository(),
        ),
        appFlavorProvider.overrideWithValue(AppFlavor.dev),
        if (signedIn) memberProfileProvider.overrideWith(_SignedInProfile.new),
      ],
      homeOverride: const RefugeHomeScreen(initialSpace: 'study'),
    ),
  );
  await $.pumpAndSettle();
  return repo;
}

void _expectFeedAndBanner(int count) {
  expect(find.byType(ReflectionCard), findsNWidgets(count));
  expect(
    find.textContaining('$count reflections shared'),
    findsOneWidget,
    reason: 'banner should count the $count reflections in the feed',
  );
}

void main() {
  patrolWidgetTest(
    'Scenario: A signed-in member sees a counter equal to the posts in Weekly Study',
    ($) async {
      await _openWeeklyStudy($, signedIn: true);
      _expectFeedAndBanner(2);
    },
  );

  patrolWidgetTest('Scenario: A guest sees a counter equal to the posts in Weekly Study', (
    $,
  ) async {
    await _openWeeklyStudy($, signedIn: false);
    _expectFeedAndBanner(4);
  });

  patrolWidgetTest('Scenario: A new reflection in the space updates the counter', ($) async {
    final repo = await _openWeeklyStudy($, signedIn: true);
    _expectFeedAndBanner(2);

    await repo.createPost(_post('member-3', 'One more gentle reflection for the week.'));
    await $.pumpAndSettle();

    _expectFeedAndBanner(3);
  });
}
