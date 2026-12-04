import 'package:belong_powersync_skeleton/belong_powersync_skeleton.dart';
import 'package:test/test.dart';

void main() {
  group('Belong sync boundaries (SKELETON)', () {
    test('registry matches planned module count', () {
      expect(belongQaSyncBoundaries, hasLength(12));
    });

    test('each boundary constructs and names its Postgres table', () {
      final expected = <String, String>{
        'auth': 'belong_auth_profiles',
        'reflections': 'belong_reflection_posts',
        'fellowship_spaces': 'belong_fellowship_spaces',
        'messages': 'belong_direct_messages',
        'feedback': 'belong_member_feedback',
        'profile': 'belong_member_profiles',
        'notifications': 'belong_notification_preferences',
        'admin': 'belong_admin_moderation',
        'events': 'belong_events',
        'storage': 'belong_media_assets',
        'account_deletion': 'belong_account_deletion_requests',
        'search': 'belong_search_documents',
      };

      for (final boundary in belongQaSyncBoundaries) {
        expect(
          expected,
          containsPair(boundary.moduleName, boundary.postgresTable),
        );
      }
    });

    test('typed constructors match registry entries', () {
      const typed = <BelongSyncBoundary>[
        AuthSyncBoundary(),
        ReflectionsSyncBoundary(),
        FellowshipSpacesSyncBoundary(),
        MessagesSyncBoundary(),
        FeedbackSyncBoundary(),
        ProfileSyncBoundary(),
        NotificationsSyncBoundary(),
        AdminSyncBoundary(),
        EventsSyncBoundary(),
        StorageSyncBoundary(),
        AccountDeletionSyncBoundary(),
        SearchSyncBoundary(),
      ];

      for (var i = 0; i < typed.length; i++) {
        expect(typed[i].moduleName, belongQaSyncBoundaries[i].moduleName);
        expect(typed[i].postgresTable, belongQaSyncBoundaries[i].postgresTable);
      }
    });
  });
}
