import 'package:flutter/material.dart';
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart' as navigation_ui;

import '../../reflections/domain/feed_sort_option.dart';
import '../../reflections/domain/post.dart';
import '../../reflections/presentation/reflection_composer.dart';
import '../../reflections/presentation/space_navigation_bar.dart';

export 'package:refuge_navigation_ui/refuge_navigation_ui.dart'
    show
        LargeFontShareThoughtButton,
        allSpacesSectionLabel,
        kLargeFontHomeLayoutThreshold,
        thisSpaceSectionLabel,
        useLargeFontHomeLayout;

/// Belong 1.0 large-text home menu. Room filters stay in the app wrapper.
class LargeFontHomeDrawer extends StatelessWidget {
  const LargeFontHomeDrawer({
    super.key,
    required this.spaceTitle,
    required this.selectedSpace,
    required this.feedSelected,
    required this.spacesSelected,
    required this.activeFilter,
    required this.activeSort,
    required this.isContrast,
    required this.primaryColor,
    required this.showWelcome,
    required this.welcomeTitle,
    required this.welcomeMessage,
    required this.gatheringSummary,
    required this.onSelectFeed,
    required this.onSelectSpaces,
    required this.onSelectSpace,
    required this.onSelectFilter,
    required this.onSelectSort,
    required this.onOpenVote,
    required this.onOpenAbout,
    this.onBackToSpaces,
    this.showVote = true,
  });

  final String spaceTitle;
  final String selectedSpace;
  final bool feedSelected;
  final bool spacesSelected;
  final String activeFilter;
  final FeedSortOption activeSort;
  final bool isContrast;
  final Color primaryColor;
  final bool showWelcome;
  final String welcomeTitle;
  final String welcomeMessage;
  final String? gatheringSummary;
  final VoidCallback onSelectFeed;
  final VoidCallback onSelectSpaces;
  final ValueChanged<String> onSelectSpace;
  final ValueChanged<String> onSelectFilter;
  final ValueChanged<FeedSortOption> onSelectSort;
  final VoidCallback onOpenVote;
  final VoidCallback onOpenAbout;
  final VoidCallback? onBackToSpaces;

  /// False on the BEMA brand, which has no Vote & Feedback entry.
  final bool showVote;

  @override
  Widget build(BuildContext context) => navigation_ui.LargeFontHomeDrawer(
    spaceTitle: spaceTitle,
    feedSelected: feedSelected,
    spacesSelected: spacesSelected,
    isContrast: isContrast,
    primaryColor: primaryColor,
    showWelcome: showWelcome,
    welcomeTitle: welcomeTitle,
    welcomeMessage: welcomeMessage,
    gatheringSummary: gatheringSummary,
    onSelectFeed: onSelectFeed,
    onSelectSpaces: onSelectSpaces,
    onOpenVote: onOpenVote,
    onOpenAbout: onOpenAbout,
    showVote: showVote,
    spaceNavigation: SpaceNavigationBar(
      selectedSpace: selectedSpace,
      onSelectSpace: onSelectSpace,
      onBackToSpaces: onBackToSpaces,
      activeFilter: activeFilter,
      onSelectFilter: onSelectFilter,
      activeSort: activeSort,
      onSelectSort: onSelectSort,
      isContrast: isContrast,
      minControlHeight: 48,
    ),
  );
}

/// Full-screen composer so posting, not the surrounding chrome, fills the phone.
Future<void> showLargeFontComposer({
  required BuildContext context,
  required String selectedSpace,
  required Color primaryColor,
  required bool isContrast,
  bool isImagePost = false,
  required Future<PostPublishStatus> Function({
    required String content,
    required String toneTag,
    String? specialInterestTag,
    String? imageUrl,
  })
  onSubmit,
}) => navigation_ui.showLargeFontComposer(
  context: context,
  isImagePost: isImagePost,
  composer: ReflectionComposer(
    selectedSpace: selectedSpace,
    primaryColor: primaryColor,
    isContrast: isContrast,
    isImagePost: isImagePost,
    isModal: true,
    onSubmit: onSubmit,
  ),
);
