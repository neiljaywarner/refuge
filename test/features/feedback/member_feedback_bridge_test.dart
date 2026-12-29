import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/member_feedback_bridge.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feedback_and_voting_models.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feedback_source_stamp.dart';

void main() {
  const preview = FeedbackSourceStamp(
    sourceEnvironment: 'preview',
    sourceHost: 'belongonthespectrum--feedback-659-abc.web.app',
    sourceUrl: 'https://belongonthespectrum--feedback-659-abc.web.app',
  );

  test('the production forward files no issue and returns null', () async {
    expect(await forwardMemberFeedback('fb-1'), isNull);
    expect(await forwardMemberFeedback(''), isNull);
  });

  test('readCurrentMemberId is null when Firebase is not running', () {
    expect(readCurrentMemberId(), isNull);
  });

  group('FirebaseFeatureVotingRepository forward', () {
    late Map<String, dynamic> stored;

    setUp(() {
      stored = {};
    });

    FirebaseFeatureVotingRepository repo({
      required FeedbackSourceStamp stamp,
      required MemberFeedbackForward? forward,
    }) => FirebaseFeatureVotingRepository(
      sourceStamp: stamp,
      memberId: () => 'member-1',
      feedbackForward: forward,
      persistFeedbackDocument: (data) async {
        stored = data;
        return 'fb-1';
      },
    );

    test('private triage writes the preview stamp and invokes the forward hook', () async {
      String? forwardedId;
      final repoUnderTest = repo(
        stamp: preview,
        forward: (id) async {
          forwardedId = id;
          return (
            number: 15,
            htmlUrl: 'https://github.com/neiljaywarner/belong_feedback/issues/15',
          );
        },
      );

      final result = await repoUnderTest.submitFeedback(
        sentiment: FeedbackSentiment.sad,
        message: 'The banner overflows.',
        rating: 1,
      );

      expect(forwardedId, 'fb-1');
      expect(result.githubIssueNumber, 15);
      expect(result.githubIssueUrl, 'https://github.com/neiljaywarner/belong_feedback/issues/15');
      expect(stored['sourceEnvironment'], 'preview');
      expect(stored['sourceHost'], preview.sourceHost);
      expect(stored['sourceUrl'], preview.sourceUrl);
      expect(stored['submittedAt'], isA<String>());
      expect(stored['userId'], 'member-1');
      expect(stored['authorId'], 'member-1');
      expect(stored['githubIssueCreated'], isFalse);
      expect(repoUnderTest.submittedFeedbackLog.single['githubIssueNumber'], '15');
      expect(repoUnderTest.submittedFeedbackLog.single['sourceEnvironment'], 'preview');
    });

    test('public praise is stored with the stamp and does not call the forward hook', () async {
      var calls = 0;
      final repoUnderTest = repo(
        stamp: preview,
        forward: (id) async {
          calls += 1;
          return (number: 1, htmlUrl: 'https://github.com/neiljaywarner/belong_feedback/issues/1');
        },
      );

      final result = await repoUnderTest.submitFeedback(
        sentiment: FeedbackSentiment.happy,
        message: 'The sage theme feels calm.',
        rating: 5,
      );

      expect(calls, 0);
      expect(result.githubIssueNumber, isNull);
      expect(stored['sourceEnvironment'], 'preview');
      expect(stored['isPrivateTriage'], isFalse);
    });

    test('a forward failure keeps the saved-for-organizers result', () async {
      final repoUnderTest = repo(
        stamp: FeedbackSourceStamp.production,
        forward: (id) async => null,
      );

      final result = await repoUnderTest.submitFeedback(
        sentiment: FeedbackSentiment.neutral,
        message: 'Please keep the digest quiet.',
      );

      expect(result.githubIssueNumber, isNull);
      expect(result.savedLocally, isTrue);
      expect(stored['sourceEnvironment'], 'production');
      expect(repoUnderTest.submittedFeedbackLog.single['githubIssueCreated'], 'false');
    });

    test('the default forward keeps the saved-for-organizers result', () async {
      final repoUnderTest = repo(stamp: FeedbackSourceStamp.production, forward: null);

      final result = await repoUnderTest.submitFeedback(
        sentiment: FeedbackSentiment.sad,
        message: 'Private note for organizers.',
      );

      expect(result.githubIssueNumber, isNull);
      expect(result.savedLocally, isTrue);
    });
  });
}
