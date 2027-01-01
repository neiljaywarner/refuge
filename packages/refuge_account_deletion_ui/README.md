# refuge_account_deletion_ui

Unchanged Belong 1.0 self-service account deletion and return UI widgets, extracted as a
standalone UI package.

This package depends only on Flutter and `flutter_hooks`, with no backend, auth, or state-management
dependencies.

## Exports

- `RefugeDeleteMyAccountDialog` — confirmation dialog requiring the member to type `DELETE` and
  invoking a host-provided `onConfirmDelete` callback.
- `ReturnAfterDeletePanel` — self-service restore panel requiring the member to type `RESTORE`.
- `SoftDeleteSignInNotice` — calm error notice shown when a deleted account attempts sign-in.
- `AccountDeletionMessages`, `AccountDeletionException`, `AccountDeletionSinkException` — shared
  calm copy and exception types.
