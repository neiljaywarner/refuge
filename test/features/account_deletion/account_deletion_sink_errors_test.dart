import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:refuge4serverpod/src/features/account_deletion/data/account_deletion_sinks.dart';
import 'package:refuge4serverpod/src/features/account_deletion/domain/account_deletion_exception.dart';
import 'package:refuge4serverpod/src/features/account_deletion/domain/account_deletion_record.dart';

class MockFirebaseFirestore extends Mock implements FirebaseFirestore {}

class MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

class MockDocument extends Mock implements DocumentReference<Map<String, dynamic>> {}

class MockSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

class _ThrowingSink implements AccountDeletionSink {
  _ThrowingSink(this.name);

  @override
  final String name;

  int calls = 0;

  @override
  Future<void> softDelete(AccountDeletionRecord record) async {
    calls += 1;
    throw Exception('$name unavailable');
  }

  @override
  Future<bool> isSoftDeleted({required String userId, required String flavor}) async => false;

  @override
  Future<void> restore({
    required String userId,
    required String flavor,
    required DateTime restoredAt,
  }) async {}
}

void main() {
  final deletedAt = DateTime.utc(2026, 10, 24, 18);
  final record = AccountDeletionRecord(
    userId: 'member-1',
    displayName: 'Fellow Member',
    email: 'tester@example.com',
    flavor: 'dev',
    deletedAt: deletedAt,
  );

  setUpAll(() {
    registerFallbackValue(record);
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(SetOptions(merge: true));
  });

  group('FirestoreAccountDeletionSink errors', () {
    test('reports a permission failure and does not claim success', () async {
      final firestore = MockFirebaseFirestore();
      final collection = MockCollection();
      final document = MockDocument();
      when(() => firestore.collection(any())).thenReturn(collection);
      when(() => collection.doc(any())).thenReturn(document);
      when(() => document.set(any(), any())).thenThrow(Exception('permission-denied'));

      final sink = FirestoreAccountDeletionSink(injectedFirestore: firestore);

      expect(() => sink.softDelete(record), throwsA(isA<AccountDeletionSinkException>()));
      verify(() => document.set(any(), any())).called(1);
    });

    test('reads a soft-deleted tombstone back from Firestore', () async {
      final firestore = MockFirebaseFirestore();
      final collection = MockCollection();
      final document = MockDocument();
      final snapshot = MockSnapshot();
      when(() => firestore.collection(any())).thenReturn(collection);
      when(() => collection.doc(any())).thenReturn(document);
      when(() => document.set(any(), any())).thenAnswer((_) async {});
      when(() => document.get()).thenAnswer((_) async => snapshot);
      when(() => snapshot.data())
          .thenReturn({'softDeleted': true, 'flavor': 'dev', 'deletionKind': 'soft'});

      final sink = FirestoreAccountDeletionSink(injectedFirestore: firestore);
      await sink.softDelete(record);

      expect(await sink.isSoftDeleted(userId: 'member-1', flavor: 'dev'), isTrue);
      verify(() => document.set(record.toMap(), any())).called(1);
      verify(() => document.set(record.profilePatch(), any())).called(1);
    });
  });

  test('a tombstone without the profile patch blocks sign-in and still allows a retry', () async {
    final firestore = MockFirebaseFirestore();
    final tombstones = MockCollection();
    final users = MockCollection();
    final tombstoneDoc = MockDocument();
    final userDoc = MockDocument();
    final tombstoneSnap = MockSnapshot();
    final userSnap = MockSnapshot();
    when(() => firestore.collection(FirestoreAccountDeletionSink.tombstoneCollection))
        .thenReturn(tombstones);
    when(() => firestore.collection(FirestoreAccountDeletionSink.usersCollection))
        .thenReturn(users);
    when(() => tombstones.doc(any())).thenReturn(tombstoneDoc);
    when(() => users.doc(any())).thenReturn(userDoc);
    when(() => tombstoneDoc.get()).thenAnswer((_) async => tombstoneSnap);
    when(() => userDoc.get()).thenAnswer((_) async => userSnap);
    when(() => tombstoneSnap.data()).thenReturn({'softDeleted': true, 'flavor': 'dev'});
    when(() => userSnap.data()).thenReturn({'softDeleted': false});

    final sink = FirestoreAccountDeletionSink(injectedFirestore: firestore);

    final repo = AccountDeletionRepository(sinks: [sink], flavor: 'dev');
    Future<AccountDeletionRecord> retryDelete() => repo.softDeleteSelf(
      userId: 'member-1',
      displayName: 'Fellow Member',
      email: 'tester@example.com',
      confirmed: true,
    );

    expect(await sink.isSoftDeleted(userId: 'member-1', flavor: 'dev'), isTrue);
    expect(await repo.isSignInBlocked('member-1'), isTrue);
    expect(await repo.isFullySoftDeleted('member-1'), isFalse);

    when(() => tombstoneDoc.set(any(), any())).thenAnswer((_) async {});
    when(() => userDoc.set(any(), any())).thenAnswer((_) async {});
    await retryDelete();
    verify(() => tombstoneDoc.set(any(), any())).called(1);
    verify(() => userDoc.set(any(), any())).called(1);

    when(() => userSnap.data()).thenReturn({'softDeleted': true, 'flavor': 'dev'});
    expect(await repo.isFullySoftDeleted('member-1'), isTrue);
    await expectLater(
      retryDelete(),
      throwsA(
        isA<AccountDeletionException>().having((error) => error.code, 'code', 'already-deleted'),
      ),
    );

    // Another flavor shares users/{userId}. Its state must not unblock this flavor.
    when(() => userSnap.data()).thenReturn({'softDeleted': true, 'flavor': 'prod'});
    expect(await repo.isSignInBlocked('member-1'), isTrue);
    expect(await repo.isFullySoftDeleted('member-1'), isFalse);

    when(() => userSnap.data()).thenReturn({'softDeleted': false});
    await repo.restoreSelf(userId: 'member-1', confirmed: true);
    verify(() => tombstoneDoc.set(any(), any())).called(1);
    verify(() => userDoc.set(any(), any())).called(1);

    when(() => tombstoneSnap.data()).thenReturn({'softDeleted': false, 'flavor': 'dev'});
    expect(await repo.isSignInBlocked('member-1'), isFalse);
  });

  group('AccountDeletionRepository with more than one sink', () {
    test('a later sink failure leaves the member able to retry', () async {
      final memory = InMemoryAccountDeletionSink();
      final later = _ThrowingSink('later');
      final repo = AccountDeletionRepository(
        sinks: [memory, later],
        flavor: 'dev',
        clock: () => deletedAt,
      );

      await expectLater(
        repo.softDeleteSelf(
          userId: 'member-1',
          displayName: 'Fellow Member',
          email: 'tester@example.com',
          confirmed: true,
        ),
        throwsA(
          isA<AccountDeletionException>()
              .having((error) => error.code, 'code', 'backend-failed')
              .having((error) => error.backend, 'backend', 'later'),
        ),
      );
      expect(memory.records.containsKey('dev_member-1'), isTrue);
      expect(await repo.isSignInBlocked('member-1'), isTrue);
      expect(await repo.isFullySoftDeleted('member-1'), isFalse);

      later.calls = 0;
      await expectLater(
        repo.softDeleteSelf(
          userId: 'member-1',
          displayName: 'Fellow Member',
          email: 'tester@example.com',
          confirmed: true,
        ),
        throwsA(isA<AccountDeletionException>()),
      );
      expect(later.calls, 1);
    });

    test('does not call later sinks when the primary write fails', () async {
      final primary = _ThrowingSink('firestore');
      final later = _ThrowingSink('later');
      final repo = AccountDeletionRepository(
        sinks: [primary, later],
        flavor: 'prod',
        clock: () => deletedAt,
      );

      await expectLater(
        repo.softDeleteSelf(
          userId: 'member-1',
          displayName: 'Fellow Member',
          email: 'tester@example.com',
          confirmed: true,
        ),
        throwsA(
          isA<AccountDeletionException>().having((error) => error.backend, 'backend', 'firestore'),
        ),
      );
      expect(primary.calls, 1);
      expect(later.calls, 0);
    });
  });
}
