import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_spaces_ui/refuge_spaces_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/firebase/organizer_remote_config_service.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../install/domain/phone_install_links.dart';
import '../../install/presentation/phone_install_guide_view.dart';
import '../../notifications/data/notification_permissions_service.dart';
import '../../notifications/presentation/calm_notification_preferences_sheet.dart';
import '../domain/fellowship_space.dart';

/// Circle.so-style structured Spaces directory & navigation drawer view for
/// **Belong on the Spectrum** (`Pinned`, `Welcome`, `Community`,
/// `Actually Autistic`, and `Links`).
class BelongSpacesDirectoryView extends HookConsumerWidget {
  const BelongSpacesDirectoryView({
    super.key,
    required this.selectedSpaceSlug,
    required this.onSelectSpaceItem,
  });

  final String selectedSpaceSlug;
  final ValueChanged<BelongSpaceItem> onSelectSpaceItem;

  Future<void> _handleExternalLink(
    BuildContext context,
    BelongSpaceItem item,
    OrganizerRemoteConfig remoteConfig,
  ) async {
    final urlString = item.slug == 'link_dfw_church'
        ? remoteConfig.dfwChurchUrl
        : item.externalUrl!;
    final uri = Uri.tryParse(urlString);
    if (uri != null) {
      try {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      } catch (_) {
        // Safe fallback in headless widget test environments.
      }
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Opening ${item.title} ($urlString)'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _handleInstallGuide(BuildContext context, BelongSpaceItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhoneInstallGuideView(focus: item.phoneInstallFocus!),
      ),
    );
  }

  /// Belong keeps each room's catalog title. BEMA uses [bemaSpaceTitle].
  String _spaceTitle(BelongSpaceItem item, {required bool bema}) {
    if (!bema) return item.title;
    return bemaSpaceTitle(item.slug);
  }

  /// Belong keeps each room's catalog subtitle. BEMA renames the three rooms
  /// it shows.
  String _spaceSubtitle(BelongSpaceItem item, {required bool bema}) {
    if (!bema) return item.subtitle;
    return switch (item.slug) {
      'resources_videos' => 'This week’s episode, discussion video, and transcript.',
      'prayer' => 'A quiet place to pray with the group.',
      'study' => 'This week’s episode and discussion questions.',
      _ => item.subtitle,
    };
  }

  SpaceItem _toSpaceItem(BelongSpaceItem item, {required bool bema, String? externalUrl}) =>
      SpaceItem(
        slug: item.slug,
        title: _spaceTitle(item, bema: bema),
        emoji: item.emoji,
        subtitle: _spaceSubtitle(item, bema: bema),
        isComingSoon: item.isComingSoon,
        isPending: item.isComingSoon && item.slug.startsWith('link_'),
        externalUrl: externalUrl ?? item.externalUrl,
        trackedIssueNumber: item.trackedIssueNumber,
        installFocus: switch (item.phoneInstallFocus) {
          PhoneInstallFocus.android => SpaceInstallFocus.android,
          PhoneInstallFocus.ios => SpaceInstallFocus.ios,
          null => null,
        },
      );

  BelongSpaceItem? _belongItemForSlug(String slug) {
    for (final section in kBelongSpaceSections) {
      for (final item in section.items) {
        if (item.slug == slug) return item;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remoteConfig = ref.watch(organizerRemoteConfigProvider);
    final notificationPrefs = ref.watch(calmNotificationPreferencesProvider);
    final brand = ref.watch(communityBrandConfigProvider);
    final isMutedInSettings = notificationPrefs.isSystemPermissionDenied;
    final sections = [
      for (final section in kBelongSpaceSections)
        if (brand.visibleSpaceSlugs == null)
          SpaceSection(
            heading: section.heading,
            items: [
              for (final item in section.items)
                _toSpaceItem(
                  item,
                  bema: brand.isBema,
                  externalUrl: item.slug == 'link_dfw_church' ? remoteConfig.dfwChurchUrl : null,
                ),
            ],
          )
        else
          SpaceSection(
            heading: section.heading,
            items: [
              for (final item in section.items)
                if (brand.visibleSpaceSlugs!.contains(item.slug))
                  _toSpaceItem(
                    item,
                    bema: brand.isBema,
                    externalUrl: item.slug == 'link_dfw_church' ? remoteConfig.dfwChurchUrl : null,
                  ),
            ],
          ),
    ];

    return SpacesDirectoryView(
      sections: sections,
      selectedSpaceSlug: selectedSpaceSlug,
      showMutedNotificationsTile: isMutedInSettings,
      onMutedNotificationsTap: () => CalmNotificationPreferencesSheet.show(context),
      onSelectSpaceItem: (item) {
        final belongItem = _belongItemForSlug(item.slug);
        if (belongItem != null) onSelectSpaceItem(belongItem);
      },
      onOpenInstallGuide: (item) {
        final belongItem = _belongItemForSlug(item.slug);
        if (belongItem != null) {
          _handleInstallGuide(context, belongItem);
        }
      },
      onOpenExternalLink: (item) {
        final belongItem = _belongItemForSlug(item.slug);
        if (belongItem != null) {
          _handleExternalLink(context, belongItem, remoteConfig);
        }
      },
    );
  }
}
