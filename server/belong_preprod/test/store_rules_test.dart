import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:test/test.dart';

void main() {
  test('revision maps round-trip and ignore a non-object payload', () {
    final encoded = encodeRevisionMap({'member-a': 2, 'member-b': 1});
    expect(decodeRevisionMap(encoded), {'member-a': 2, 'member-b': 1});
    expect(decodeRevisionMap(''), isEmpty);
    expect(decodeRevisionMap('[]'), isEmpty);
  });

  test('a second member at the same revision is applied', () {
    final first = planVote(
      featureId: 'quiet-hours',
      existing: null,
      memberRevisions: const {},
      memberId: 'member-a',
      userVoted: true,
      absoluteVotes: null,
      revision: 1,
    );
    final second = planVote(
      featureId: 'quiet-hours',
      existing: first.vote,
      memberRevisions: first.memberRevisions,
      memberId: 'member-b',
      userVoted: true,
      absoluteVotes: null,
      revision: 1,
    );
    expect(second.applied, isTrue);
    expect(second.vote.votes, 2);
    expect(second.vote.voterIds, ['member-a', 'member-b']);
    expect(second.memberRevisions, {'member-a': 1, 'member-b': 1});
  });

  test('a stale revision from the same member is not applied', () {
    final current = planVote(
      featureId: 'quiet-hours',
      existing: null,
      memberRevisions: const {},
      memberId: 'member-a',
      userVoted: false,
      absoluteVotes: null,
      revision: 2,
    );
    final stale = planVote(
      featureId: 'quiet-hours',
      existing: current.vote,
      memberRevisions: current.memberRevisions,
      memberId: 'member-a',
      userVoted: true,
      absoluteVotes: null,
      revision: 1,
    );
    expect(stale.applied, isFalse);
    expect(stale.vote.votes, 0);
    expect(stale.vote.revision, 2);
  });
}
