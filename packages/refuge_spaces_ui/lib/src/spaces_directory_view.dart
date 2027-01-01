import 'package:flutter/material.dart';

import 'space_item.dart';
import 'spaces_ui_copy.dart';

/// Circle.so-style structured Spaces directory and navigation drawer view.
///
/// Belong 1.0 groups rows under headings such as `PINNED`, `WELCOME`,
/// `COMMUNITY`, and `LINKS`. Host apps pass already-filtered [sections] and
/// handle install-guide, external-link, and room-selection side effects.
class SpacesDirectoryView extends StatelessWidget {
  const SpacesDirectoryView({
    super.key,
    required this.sections,
    required this.selectedSpaceSlug,
    required this.onSelectSpaceItem,
    this.onOpenExternalLink,
    this.onOpenInstallGuide,
    this.showMutedNotificationsTile = false,
    this.onMutedNotificationsTap,
    this.copy = const SpacesUiCopy(),
    this.unselectedHeadings = const {'PINNED'},
    this.listKey = const Key('belong_spaces_directory_list'),
  });

  final List<SpaceSection> sections;
  final String selectedSpaceSlug;
  final ValueChanged<SpaceItem> onSelectSpaceItem;
  final ValueChanged<SpaceItem>? onOpenExternalLink;
  final ValueChanged<SpaceItem>? onOpenInstallGuide;
  final bool showMutedNotificationsTile;
  final VoidCallback? onMutedNotificationsTap;
  final SpacesUiCopy copy;

  /// Headings whose rows never show the selected treatment.
  ///
  /// Belong 1.0 keeps `PINNED` unselected even when the slug matches.
  final Set<String> unselectedHeadings;
  final Key listKey;

  void _handleTap(SpaceItem item) {
    if (item.installFocus != null) {
      (onOpenInstallGuide ?? onSelectSpaceItem)(item);
      return;
    }
    if (item.externalUrl != null) {
      (onOpenExternalLink ?? onSelectSpaceItem)(item);
      return;
    }
    onSelectSpaceItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final visibleSections = [
      for (final section in sections)
        if (section.items.isNotEmpty) section,
    ];
    final showEmptyState =
        visibleSections.isEmpty &&
        (copy.emptyStateTitle.isNotEmpty || copy.emptyStateBody.isNotEmpty);

    return ListView(
      key: listKey,
      padding: const .symmetric(horizontal: 12, vertical: 8),
      children: [
        if (copy.directoryHeader.isNotEmpty || copy.directorySubtitle.isNotEmpty)
          Padding(
            padding: const .only(left: 8, right: 8, bottom: 12),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                if (copy.directoryHeader.isNotEmpty)
                  Text(
                    copy.directoryHeader,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: primary),
                  ),
                if (copy.directorySubtitle.isNotEmpty) ...[
                  if (copy.directoryHeader.isNotEmpty) const SizedBox(height: 4),
                  Text(copy.directorySubtitle, style: const TextStyle(fontSize: 12.5)),
                ],
              ],
            ),
          ),
        if (showEmptyState)
          Padding(
            padding: const .only(bottom: 12),
            child: Card(
              key: const Key('spaces_directory_empty_state'),
              elevation: 0,
              margin: .zero,
              shape: RoundedRectangleBorder(
                borderRadius: .circular(12),
                side: BorderSide(color: primary.withValues(alpha: 0.18)),
              ),
              child: Padding(
                padding: const .all(16),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    if (copy.emptyStateTitle.isNotEmpty)
                      Text(
                        copy.emptyStateTitle,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    if (copy.emptyStateBody.isNotEmpty) ...[
                      if (copy.emptyStateTitle.isNotEmpty) const SizedBox(height: 4),
                      Text(copy.emptyStateBody, style: const TextStyle(fontSize: 11.5)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        for (final section in visibleSections)
          Padding(
            padding: const .only(bottom: 12),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Padding(
                  padding: const .symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    section.heading,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: primary.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                Card(
                  elevation: 0,
                  margin: .zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: .circular(12),
                    side: BorderSide(color: primary.withValues(alpha: 0.18)),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < section.items.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: primary.withValues(alpha: 0.1)),
                        _SpaceRowTile(
                          key: Key('space_tile_${section.items[i].slug}'),
                          item: section.items[i],
                          copy: copy,
                          isSelected:
                              selectedSpaceSlug == section.items[i].slug &&
                              !unselectedHeadings.contains(section.heading),
                          onTap: () => _handleTap(section.items[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (showMutedNotificationsTile)
          Padding(
            padding: const .only(top: 4, bottom: 24),
            child: Card(
              key: const Key('notifications_muted_spaces_tile'),
              elevation: 0,
              color: primary.withValues(alpha: 0.05),
              shape: RoundedRectangleBorder(
                borderRadius: .circular(12),
                side: BorderSide(color: primary.withValues(alpha: 0.2)),
              ),
              child: ListTile(
                dense: true,
                leading: const Text('🔕', style: TextStyle(fontSize: 18)),
                title: Text(
                  copy.mutedNotificationsTitle,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  copy.mutedNotificationsSubtitle,
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: const Icon(Icons.tune_rounded, size: 18),
                onTap: onMutedNotificationsTap,
              ),
            ),
          ),
      ],
    );
  }
}

class _SpaceRowTile extends StatelessWidget {
  const _SpaceRowTile({
    super.key,
    required this.item,
    required this.copy,
    required this.isSelected,
    required this.onTap,
  });

  final SpaceItem item;
  final SpacesUiCopy copy;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final opensLink = item.externalUrl != null;
    final trailing = opensLink
        ? Icon(Icons.open_in_new_rounded, size: 16, color: primary)
        : item.installFocus != null
        ? Icon(Icons.menu_book_outlined, size: 18, color: primary)
        : item.isComingSoon
        ? Container(
            padding: const .symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: .circular(999),
            ),
            child: Text(
              item.isPending ? copy.pendingLabel : copy.comingSoonLabel,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: primary),
            ),
          )
        : const Icon(Icons.chevron_right_rounded, size: 18);
    return Semantics(
      identifier: 'space_tile_${item.slug}',
      button: true,
      selected: isSelected,
      label: opensLink ? '${copy.openLinkPrefix}${item.title}' : item.title,
      hint: item.isComingSoon
          ? '${item.isPending ? copy.pendingHintPrefix : copy.comingSoonHintPrefix}${item.title}${copy.comingSoonHintSuffix}'
          : '${copy.openSpaceHintPrefix}${item.title}',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const .symmetric(horizontal: 12, vertical: 8),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                ExcludeSemantics(child: Text(item.emoji, style: const TextStyle(fontSize: 18))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                        ),
                      ),
                      Text(item.subtitle, style: const TextStyle(fontSize: 11.5)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.34),
                  child: trailing,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
