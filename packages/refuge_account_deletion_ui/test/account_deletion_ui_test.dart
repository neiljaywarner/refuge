import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_account_deletion_ui/refuge_account_deletion_ui.dart';

void main() {
  group('RefugeDeleteMyAccountDialog', () {
    testWidgets('requires DELETE confirmation before invoking callback', (tester) async {
      var called = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefugeDeleteMyAccountDialog(
              onConfirmDelete: () async {
                called = true;
              },
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('delete_my_account_submit_button')));
      await tester.pumpAndSettle();

      expect(called, isFalse);
      expect(find.byKey(const Key('delete_my_account_error_text')), findsOneWidget);
      expect(find.text(AccountDeletionMessages.confirmationRequired), findsOneWidget);

      await tester.enterText(find.byKey(const Key('delete_my_account_confirm_field')), 'DELETE');
      await tester.tap(find.byKey(const Key('delete_my_account_submit_button')));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('surfaces AccountDeletionException message on failure', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefugeDeleteMyAccountDialog(
              onConfirmDelete: () async {
                throw const AccountDeletionException(
                  code: 'test',
                  message: 'Custom backend failure.',
                );
              },
            ),
          ),
        ),
      );

      await tester.enterText(find.byKey(const Key('delete_my_account_confirm_field')), 'DELETE');
      await tester.tap(find.byKey(const Key('delete_my_account_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Custom backend failure.'), findsOneWidget);
    });
  });

  group('ReturnAfterDeletePanel', () {
    testWidgets('requires RESTORE confirmation before invoking onRestore', (tester) async {
      var restored = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReturnAfterDeletePanel(
              onRestore: () async => restored = true,
              onStayDeleted: () async {},
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('return_after_delete_submit_button')));
      await tester.pumpAndSettle();
      expect(restored, isFalse);
      expect(find.text(AccountDeletionMessages.restoreConfirmationRequired), findsOneWidget);

      await tester.enterText(find.byKey(const Key('return_after_delete_field')), 'RESTORE');
      await tester.tap(find.byKey(const Key('return_after_delete_submit_button')));
      await tester.pumpAndSettle();
      expect(restored, isTrue);
    });

    testWidgets('invokes onStayDeleted when member chooses to stay deleted', (tester) async {
      var stayedDeleted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReturnAfterDeletePanel(
              onRestore: () async {},
              onStayDeleted: () async => stayedDeleted = true,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('return_after_delete_stay_deleted_button')));
      await tester.pumpAndSettle();
      expect(stayedDeleted, isTrue);
    });
  });

  group('SoftDeleteSignInNotice', () {
    testWidgets('hides when null or empty and renders error text when present', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SoftDeleteSignInNotice(message: null))),
      );
      expect(find.byKey(const Key('soft_delete_sign_in_blocked')), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SoftDeleteSignInNotice(message: AccountDeletionMessages.signInBlocked),
          ),
        ),
      );
      expect(find.byKey(const Key('soft_delete_sign_in_blocked')), findsOneWidget);
      expect(find.text(AccountDeletionMessages.signInBlocked), findsOneWidget);
    });
  });
}
