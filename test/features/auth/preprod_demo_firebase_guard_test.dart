import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/reflections_post_repository.dart';

void main() {
  tearDown(preProdDemoSessionStore.clear);

  test('demo session keeps reflection and comment stores off Firestore', () {
    final posts = ReflectionsPostRepository(customFirestore: FakeFirebaseFirestore());
    final comments = LocalCommentRepository(customFirestore: FakeFirebaseFirestore());
    expect(posts.firestore, isNotNull);
    expect(comments.firestore, isNotNull);

    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    expect(posts.firestore, isNull);
    expect(comments.firestore, isNull);

    preProdDemoSessionStore.clear();
    expect(posts.firestore, isNotNull);
    expect(comments.firestore, isNotNull);
  });
}
