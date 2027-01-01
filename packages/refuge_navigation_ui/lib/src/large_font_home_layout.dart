import 'package:flutter/material.dart';

/// Text scale above which the home feed drops its pinned chrome (#951).
///
/// 1.3 keeps the scrolling header from #932. Above that, a Pixel-sized phone
/// cannot show the welcome card, room controls, and composer and still leave
/// the feed the screen's main job.
const double kLargeFontHomeLayoutThreshold = 1.3;

/// True when [textScale] should use the drawer and full-screen composer.
bool useLargeFontHomeLayout(double textScale) => textScale > kLargeFontHomeLayoutThreshold;

/// Posts of the space that is open.
///
/// That list is one space. The old word "Feed" sounded like every space at
/// once, which is what made Feed and Spaces hard to tell apart (#1003).
String thisSpaceSectionLabel(String spaceTitle) {
  final title = spaceTitle.trim();
  if (title.isEmpty) return 'This space';
  return 'This space · $title';
}

/// The directory of spaces, as opposed to the posts of the one that is open.
///
/// Capital S matches the wide-layout "All Spaces" control and the device
/// flows that look for the word Spaces.
const String allSpacesSectionLabel = 'All Spaces';

/// Home controls that would otherwise sit above the first reflection.
///
/// The bottom navigation bar stays the top-level switch (Home, Notifications,
/// Messages, Search). This drawer holds the secondary home chrome: the open
/// space, all spaces, Vote & Feedback, the room and its filters, the gathering
/// summary, and the welcome note.
class LargeFontHomeDrawer extends StatelessWidget {
  const LargeFontHomeDrawer({
    super.key,
    required this.spaceTitle,
    required this.feedSelected,
    required this.spacesSelected,
    required this.isContrast,
    required this.primaryColor,
    required this.showWelcome,
    required this.welcomeTitle,
    required this.welcomeMessage,
    required this.gatheringSummary,
    required this.onSelectFeed,
    required this.onSelectSpaces,
    required this.onOpenVote,
    required this.onOpenAbout,
    this.spaceNavigation,
    this.showVote = true,
    this.feedLabel,
    this.spacesLabel = allSpacesSectionLabel,
    this.voteLabel = 'Vote & Feedback',
    this.aboutLabel = 'About',
    this.menuSemanticLabel = 'Home menu',
  });

  final String spaceTitle;
  final bool feedSelected;
  final bool spacesSelected;
  final bool isContrast;
  final Color primaryColor;
  final bool showWelcome;
  final String welcomeTitle;
  final String welcomeMessage;
  final String? gatheringSummary;
  final VoidCallback onSelectFeed;
  final VoidCallback onSelectSpaces;
  final VoidCallback onOpenVote;
  final VoidCallback onOpenAbout;

  /// Room, filter, and sort controls supplied by the host app.
  final Widget? spaceNavigation;

  /// False when the tenant has no Vote & Feedback entry.
  final bool showVote;

  /// Defaults to [thisSpaceSectionLabel] for [spaceTitle].
  final String? feedLabel;
  final String spacesLabel;
  final String voteLabel;
  final String aboutLabel;
  final String menuSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final titleColor = isContrast ? Colors.yellow : primaryColor;
    return Drawer(
      key: const Key('large_font_home_drawer'),
      semanticLabel: menuSemanticLabel,
      child: SafeArea(
        child: ListView(
          padding: const .only(bottom: 24),
          children: [
            Padding(
              padding: const .fromLTRB(16, 16, 16, 4),
              child: Text(
                spaceTitle,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: titleColor),
              ),
            ),
            _DestinationTile(
              tileKey: const Key('subnav_feed_tab'),
              identifier: 'feed_tab',
              label: feedLabel ?? thisSpaceSectionLabel(spaceTitle),
              icon: Icons.dynamic_feed_outlined,
              selected: feedSelected,
              onTap: () {
                Navigator.of(context).pop();
                onSelectFeed();
              },
            ),
            _DestinationTile(
              tileKey: const Key('subnav_spaces_tab'),
              identifier: 'spaces_tab',
              label: spacesLabel,
              icon: Icons.grid_view_rounded,
              selected: spacesSelected,
              onTap: () {
                Navigator.of(context).pop();
                onSelectSpaces();
              },
            ),
            if (showVote)
              _DestinationTile(
                tileKey: const Key('open_feedback_and_voting_button'),
                identifier: 'vote_feedback_button',
                label: voteLabel,
                icon: Icons.how_to_vote_outlined,
                onTap: () {
                  Navigator.of(context).pop();
                  onOpenVote();
                },
              ),
            _DestinationTile(
              tileKey: const Key('large_font_drawer_about_button'),
              identifier: 'banner_learn_more_button',
              label: aboutLabel,
              icon: Icons.info_outline_rounded,
              onTap: () {
                Navigator.of(context).pop();
                onOpenAbout();
              },
            ),
            const Divider(),
            ?spaceNavigation,
            if (gatheringSummary != null && gatheringSummary!.isNotEmpty)
              Padding(
                padding: const .fromLTRB(16, 12, 16, 8),
                child: Text(
                  gatheringSummary!,
                  key: const Key('large_font_gathering_summary'),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontStyle: FontStyle.italic,
                    color: isContrast ? Colors.yellow : null,
                  ),
                ),
              ),
            if (showWelcome)
              Padding(
                padding: const .fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      welcomeTitle,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(welcomeMessage, style: const TextStyle(fontSize: 14, height: 1.35)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.tileKey,
    required this.identifier,
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
  });

  final Key tileKey;
  final String identifier;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: identifier,
    label: label,
    button: true,
    selected: selected,
    container: true,
    excludeSemantics: true,
    onTap: onTap,
    child: ListTile(
      key: tileKey,
      selected: selected,
      minTileHeight: 48,
      leading: Icon(icon),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    ),
  );
}

/// Full-screen composer so posting, not the surrounding chrome, fills the phone.
Future<void> showLargeFontComposer({
  required BuildContext context,
  required Widget composer,
  bool isImagePost = false,
  String? title,
  String closeTooltip = 'Close composer',
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (routeContext) => Scaffold(
      key: const Key('large_font_composer_screen'),
      appBar: AppBar(
        title: Text(
          title ?? (isImagePost ? 'Share an image' : 'Share a thought'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        leading: IconButton(
          tooltip: closeTooltip,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.of(routeContext).maybePop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            key: const Key('large_font_composer_surface'),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: composer,
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Compact post action. It floats over the feed instead of pushing the first
/// reflection down the page.
class LargeFontShareThoughtButton extends StatelessWidget {
  const LargeFontShareThoughtButton({
    super.key,
    required this.onPressed,
    this.label = 'Share a thought',
    this.tooltip = 'Share a thought',
  });

  final VoidCallback onPressed;
  final String label;
  final String tooltip;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    key: const Key('large_font_share_thought_button'),
    heroTag: 'large_font_share_thought',
    tooltip: tooltip,
    onPressed: onPressed,
    icon: const Icon(Icons.edit_note_rounded),
    label: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 180),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}
