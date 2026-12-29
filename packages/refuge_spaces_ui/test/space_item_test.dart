import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_spaces_ui/refuge_spaces_ui.dart';

void main() {
  test('postable spaces exclude coming-soon, links, install guides, and members', () {
    const room = SpaceItem(
      slug: 'general',
      title: 'General Chat',
      emoji: '💬',
      subtitle: 'Everyday community conversation',
    );
    const comingSoon = SpaceItem(
      slug: 'events',
      title: 'Community Events',
      emoji: '🗓️',
      subtitle: 'Upcoming sensory-friendly meetups',
      isComingSoon: true,
    );
    const link = SpaceItem(
      slug: 'guidelines',
      title: 'Community Guidelines',
      emoji: '📜',
      subtitle: 'Shared kindness commitments',
      externalUrl: 'https://example.com/guidelines',
    );
    const install = SpaceItem(
      slug: 'android_app',
      title: 'Download the Android App',
      emoji: '🤖',
      subtitle: 'Install steps for this device',
      installFocus: SpaceInstallFocus.android,
    );
    const members = SpaceItem(
      slug: 'members_directory',
      title: 'Members Directory',
      emoji: '👥',
      subtitle: 'Community profiles',
    );

    expect(room.isPostableSpace, isTrue);
    expect(room.spaceSwitcherLabel, '💬 General Chat');
    expect(comingSoon.isPostableSpace, isFalse);
    expect(link.isPostableSpace, isFalse);
    expect(install.isPostableSpace, isFalse);
    expect(members.isPostableSpace, isFalse);
  });

  test('default copy keeps Belong 1.0 badge and muted-notification labels', () {
    const copy = SpacesUiCopy();
    expect(copy.directoryHeader, isEmpty);
    expect(copy.directorySubtitle, isEmpty);
    expect(copy.emptyStateTitle, isEmpty);
    expect(copy.emptyStateBody, isEmpty);
    expect(copy.comingSoonLabel, 'Coming Soon');
    expect(copy.pendingLabel, 'Pending');
    expect(copy.mutedNotificationsTitle, 'Notifications muted in system settings');
    expect(
      copy.mutedNotificationsSubtitle,
      'Tap to adjust calm digest schedules or re-enable later',
    );
  });
}
