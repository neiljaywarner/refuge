import 'package:flutter/foundation.dart';

/// Which install-guide surface a directory row opens.
enum SpaceInstallFocus { android, ios }

/// One space, pending link, or install-guide row in a community directory.
@immutable
class const SpaceItem({
  required final String slug,
  required final String title,
  required final String emoji,
  required final String subtitle,
  final bool isComingSoon = false,
  final bool isPending = false,
  final String? externalUrl,
  final int? trackedIssueNumber,
  final SpaceInstallFocus? installFocus,
}) {
  /// Whether this row is a fellowship space with its own post feed.
  ///
  /// Coming-soon cards, external links, install guides, and the members
  /// directory stay in the Spaces directory. They are not switcher rows.
  bool get isPostableSpace =>
      !isComingSoon && externalUrl == null && installFocus == null && slug != 'members_directory';

  /// Emoji and title for a space switcher. No channel hash.
  String get spaceSwitcherLabel => '$emoji $title';
}

/// A grouped section in the community Spaces directory.
@immutable
class const SpaceSection({required final String heading, required final List<SpaceItem> items});
