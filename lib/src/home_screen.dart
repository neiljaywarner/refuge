import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'core/config/app_flavor.dart';
import 'core/firebase/community_analytics_service.dart';
import 'core/config/preview_mode_provider.dart';
import 'core/presentation/flavor_environment_chip.dart';
import 'core/theme/belong_text_styles.dart';
import 'core/firebase/organizer_remote_config_service.dart';
import 'core/presentation/coming_soon_view.dart';
import 'core/presentation/system_insets.dart';
import 'features/admin/data/admin_banning_repository.dart';
import 'features/admin/domain/ban_standing.dart';
import 'features/admin/presentation/account_paused_banner.dart';
import 'features/about/presentation/about_refuge_dialog.dart';
import 'features/auth/presentation/simple_auth.dart';
import 'features/bema_weekly/bema_this_week_card.dart';
import 'features/bema_weekly/bema_weekly_study.dart';
import 'features/group_call/presentation/group_call_flow.dart';
import 'features/auth/presentation/unverified_email_banner.dart';
import 'features/branding/domain/community_brand_config.dart';
import 'features/branding/presentation/brand_config_provider.dart';
import 'features/feedback/presentation/belong_feedback_and_voting_sheet.dart';
import 'features/feedback/presentation/feedback_drawing_canvas.dart';
import 'features/group_call/data/belong_qa_stream_environment.dart';
import 'features/group_call/data/stream_video_config.dart';
import 'features/group_call/data/stream_video_preview_config.dart';
import 'features/group_call/domain/group_call_room.dart';
import 'features/group_call/domain/preview_join_call.dart';
import 'features/group_call/presentation/group_call_preview_banner.dart';
import 'features/group_call/presentation/preview_join_call_entry.dart';
import 'features/fellowship_spaces/domain/fellowship_space.dart';
import 'features/fellowship_spaces/presentation/belong_spaces_directory_view.dart';
import 'features/messages/presentation/belong_messages_view.dart';
import 'features/messages/presentation/calm_notifications_view.dart';
import 'features/navigation/presentation/belong_bottom_nav_bar.dart';
import 'features/navigation/presentation/large_font_home_layout.dart';
import 'features/notifications/presentation/notifications_controller.dart';
import 'features/notifications/data/member_notification_store.dart';
import 'features/observability/presentation/observability_easter_egg_dialog.dart';
import 'features/profile/data/member_directory_store.dart';
import 'features/profile/domain/member_profile.dart';
import 'features/profile/presentation/belong_members_directory_view.dart';
import 'features/profile/presentation/member_profile_sheet.dart';
import 'features/reflections/data/appwrite_post_repository.dart';
import 'features/reflections/data/post_repository.dart';
import 'features/reflections/domain/feed_sort_option.dart';
import 'features/reflections/domain/feed_sort_service.dart';
import 'features/reflections/domain/post.dart';
import 'features/reflections/presentation/community_anchor_banner.dart';
import 'features/reflections/presentation/quiet_digest_banner.dart';
import 'features/reflections/presentation/reflection_card.dart';
import 'features/reflections/presentation/reflection_composer.dart';
import 'features/reflections/presentation/reflections_providers.dart';
import 'features/reflections/presentation/space_navigation_bar.dart';
import 'features/reflections/presentation/threaded_discussion_sheet.dart';
import 'features/search/presentation/community_search_view.dart';
import 'features/sensory_themes/domain/sensory_font_scale.dart';
import 'features/sensory_themes/domain/sensory_mode.dart';
import 'features/sensory_themes/presentation/sensory_theme_controller.dart';

/// Room name in the home chrome.
///
/// Belong keeps the catalog title. BEMA uses the shorter room names, so the
/// subheader and the space header both say Prayer.
String homeSpaceTitle(CommunityBrandConfig brand, String slug) =>
    brand.isBema ? bemaSpaceTitle(slug) : getBelongSpaceInfo(slug).title;

/// First room shown on launch, and the room Back returns to.
String defaultHomeSpace(CommunityBrandConfig brand) =>
    brand.isBema ? 'study' : 'prayer';

/// Public BEMA rooms hide older or off-brand rows. Saved for Later keeps
/// every private bookmark, including posts from other rooms or earlier dates.
List<Post> visibleHomeFeedPosts({
  required CommunityBrandConfig brand,
  required String selectedSpace,
  required List<Post> queried,
}) {
  if (brand.isBema && selectedSpace != 'saved_for_later') {
    return queried.where(bemaKeepsFeedPost).toList();
  }
  return queried;
}

/// Opens the current weekly thread and clears a leftover tone filter so
/// [FeedQuery.apply] can still show the Question-tagged study post.
void openBemaWeeklyDiscussion({
  required ValueNotifier<String> activeFilter,
  required void Function(String spaceKey) selectSpace,
  required ValueNotifier<String?> highlightedPostId,
  required BemaWeeklyStudy study,
}) {
  activeFilter.value = 'All';
  selectSpace(study.spaceKey);
  highlightedPostId.value = study.discussionPostId;
}

/// Sub-navigation mode below the Belong logo inside the `Home` bottom tab.
enum BelongHomeSubView { feed, spaces, comingSoonItem, membersDirectory }

/// Main screen of **Belong on the Spectrum** (powered by Refuge),
/// built as a [HookConsumerWidget] following CodeWithAndrea's feature-first
/// architecture (#18, #22, #23, #26, #35).
class RefugeHomeScreen extends HookConsumerWidget {
  final PostRepository? repository;
  final ThemeNotifier? themeNotifier;

  /// Feed room shown on the first frame.
  ///
  /// Null opens Prayer Sanctuary, or Weekly Study on the BEMA brand.
  final String? initialSpace;

  const RefugeHomeScreen({
    super.key,
    this.repository,
    this.themeNotifier,
    this.initialSpace,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (themeNotifier != null) {
      useListenable(themeNotifier!);
    }
    final brand = ref.watch(communityBrandConfigProvider);
    final flavor = ref.watch(appFlavorProvider);
    final profile = ref.watch(memberProfileProvider);
    final remoteConfig = ref.watch(organizerRemoteConfigProvider);
    final analytics = ref.watch(communityAnalyticsServiceProvider);

    final selectedSpace = useState<String>(
      initialSpace ?? defaultHomeSpace(brand),
    );
    final activeFilter = useState<String>('All');
    final activeSort = useState<FeedSortOption>(FeedSortOption.latest);
    final activityTimestampsAsync = ref.watch(postActivityTimestampsProvider);
    final commentCountsAsync = ref.watch(allCommentCountsProvider);
    final activeBottomTab = useState<BelongBottomTab>(BelongBottomTab.home);
    final homeSubView = useState<BelongHomeSubView>(BelongHomeSubView.feed);
    final activeComingSoonItem = useState<BelongSpaceItem?>(null);
    final activeDirectMessageThreadId = useState<String?>(null);
    final highlightedPostId = useState<String?>(null);
    final easterEggTapCount = useState<int>(0);
    final easterEggLastTap = useState<DateTime?>(null);
    final scaffoldKey = useMemoized(GlobalKey<ScaffoldState>.new);

    // Deep-link navigation handler for in-app or push notifications (#330)
    ref.listen<NotificationNavigationTarget?>(
      notificationNavigationTargetProvider,
      (_, target) {
        if (target != null) {
          activeBottomTab.value = target.tab;
          if (target.spaceKey != null) {
            selectedSpace.value = target.spaceKey!;
            homeSubView.value = BelongHomeSubView.feed;
          }
          if (target.conversationId != null) {
            activeDirectMessageThreadId.value = target.conversationId;
          }
          if (target.postId != null) {
            highlightedPostId.value = target.postId;
          }
          ref.read(notificationNavigationTargetProvider.notifier).state = null;
        }
      },
    );

    final PostRepository activeRepository =
        repository ?? ref.watch(postRepositoryProvider);

    final postStream = useMemoized(
      () => selectedSpace.value == 'saved_for_later'
          ? activeRepository.watchSavedPosts().asBroadcastStream()
          : activeRepository
                .watchPosts(spaceKey: selectedSpace.value)
                .asBroadcastStream(),
      [activeRepository, selectedSpace.value],
    );
    // Subscribe at the screen level (not inside the feed sub-view) so the
    // subscription and its latest snapshot survive switching to Spaces /
    // other bottom tabs and back. A broadcast stream does not replay its last
    // event to a fresh listener, so re-subscribing via a StreamBuilder that
    // was unmounted left the feed stuck on a spinner / grey screen (#402).
    final postsSnapshot = useStream(postStream, preserveState: false);
    final quietDigestFuture = useMemoized(
      () => activeRepository.getQuietDigest(spaceKey: selectedSpace.value),
      [activeRepository, selectedSpace.value],
    );
    final quietDigestSnapshot = useFuture(quietDigestFuture);
    // BEMA counts the same rows the feed paints. The repository digest still
    // includes shared-room rows the feed hides (before 21 Nov, other brands).
    final bemaRoomCountLine =
        brand.isBema &&
            selectedSpace.value != 'saved_for_later' &&
            postsSnapshot.hasData
        ? bemaVisibleRoomCountLine(
            FeedQuery.apply(
              posts: postsSnapshot.data!,
              toneFilter: activeFilter.value,
              sort: activeSort.value,
              signedIn: profile.isSignedIn,
              latestActivityByPost: activityTimestampsAsync.valueOrNull,
              commentCounts: commentCountsAsync.valueOrNull,
              userInterests: FeedQuery.interestsFrom(
                comfortBadges: profile.comfortBadges,
                bio: profile.bio,
                tagline: profile.tagline,
              ),
            ),
          )
        : null;

    final SensoryMode currentMode =
        themeNotifier?.mode ?? ref.watch(sensoryThemeModeProvider);
    final isContrast = currentMode == SensoryMode.contrast;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final isLiveFeed = switch (activeRepository) {
      AppwritePostRepository(:final isLiveConnected) => isLiveConnected,
      _ => false,
    };

    void setSensoryMode(SensoryMode mode) {
      if (themeNotifier != null) {
        themeNotifier!.setMode(mode);
      } else {
        ref.read(sensoryThemeModeProvider.notifier).setMode(mode);
      }
      analytics.logSensoryModeChanged(mode.name);
    }

    void selectSpace(String spaceKey) {
      selectedSpace.value = spaceKey;
      homeSubView.value = BelongHomeSubView.feed;
      activeComingSoonItem.value = null;
      analytics.logSpaceViewed(spaceKey);
      scaffoldKey.currentState?.closeDrawer();
    }

    void selectFilter(String tone) {
      activeFilter.value = tone;
      scaffoldKey.currentState?.closeDrawer();
    }

    void selectSort(FeedSortOption sort) {
      activeSort.value = sort;
      scaffoldKey.currentState?.closeDrawer();
    }

    Future<void> openVoteAndFeedback() async {
      final bytes = await captureRepaintBoundary(
        rootFeedbackRepaintBoundaryKey,
      );
      if (context.mounted) {
        BelongFeedbackAndVotingSheet.show(context, screenshotBytes: bytes);
      }
    }

    void setSensoryFontScale(SensoryFontScale scale) {
      themeNotifier?.setFontScale(scale);
      ref.read(sensoryFontScaleProvider.notifier).setScale(scale);
    }

    void openAbout() {
      showAboutRefugeDialog(
        context,
        primaryColor: primaryColor,
        isContrast: isContrast,
        currentMode: currentMode,
        onSelectMode: setSensoryMode,
        currentFontScale:
            themeNotifier?.fontScale ?? ref.read(sensoryFontScaleProvider),
        onSelectFontScale: setSensoryFontScale,
        onOpenFeedback: openVoteAndFeedback,
      );
    }

    Future<PostPublishStatus> submitPost({
      required String content,
      required String toneTag,
      String? specialInterestTag,
      String? imageUrl,
    }) async {
      if (selectedSpace.value == 'saved_for_later') {
        // Saved for later is a private bookmarks sanctuary; public reflections cannot be posted here.
        return PostPublishStatus.failed;
      }
      final targetSpace = selectedSpace.value;
      Post? published;
      final created = await createContributionUnlessBanned(
        isBanned: ref.read(isCurrentMemberBannedProvider),
        create: () async {
          published = await activeRepository.createPost(
            Post(
              id: 'post-${DateTime.now().millisecondsSinceEpoch}',
              authorName: profile.displayName,
              authorId: profile.userId == 'guest' ? null : profile.userId,
              content: content,
              timestamp: DateTime.now(),
              spaceKey: targetSpace,
              reactions: {},
              toneTag: toneTag,
              specialInterestTag: specialInterestTag,
              imageUrl: imageUrl,
            ),
          );
        },
      );
      final status = published?.publishStatus ?? PostPublishStatus.failed;
      if (!created || status != PostPublishStatus.confirmed) return status;
      final lengthBucket = content.length <= 140
          ? 1
          : content.length <= 280
          ? 2
          : 3;
      analytics.logReflectionPublished(
        tag: toneTag,
        lengthBucket: lengthBucket,
      );
      try {
        await ref
            .read(memberNotificationStoreProvider)
            .notifyMentionsInContent(
              content: content,
              authorUid: profile.userId,
              authorName: publicDisplayName(
                displayName: profile.displayName,
                email: profile.email,
              ),
              spaceKey: targetSpace,
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {}
      return status;
    }

    Widget buildHomeBody() {
      if (homeSubView.value == BelongHomeSubView.membersDirectory) {
        return BelongMembersDirectoryView(
          onBackToSpaces: () => homeSubView.value = BelongHomeSubView.spaces,
        );
      }

      if (homeSubView.value == BelongHomeSubView.spaces) {
        return BelongSpacesDirectoryView(
          selectedSpaceSlug: selectedSpace.value,
          onSelectSpaceItem: (item) {
            if (item.isComingSoon) {
              activeComingSoonItem.value = item;
              homeSubView.value = BelongHomeSubView.comingSoonItem;
              return;
            }
            if (item.slug == 'members_directory') {
              homeSubView.value = BelongHomeSubView.membersDirectory;
              return;
            }
            selectSpace(item.slug);
          },
        );
      }

      if (homeSubView.value == BelongHomeSubView.comingSoonItem &&
          activeComingSoonItem.value != null) {
        final item = activeComingSoonItem.value!;
        return ComingSoonView(
          title: item.title,
          emoji: item.emoji,
          description: item.subtitle,
          trackedIssueNumber: item.trackedIssueNumber,
          onBackToSpaces: () => homeSubView.value = BelongHomeSubView.spaces,
        );
      }

      // Default: Feed View
      return LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 768;

          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final largeFont = useLargeFontHomeLayout(textScale);
          final spaceNav = SpaceNavigationBar(
            selectedSpace: selectedSpace.value,
            onSelectSpace: selectSpace,
            onBackToSpaces: () => homeSubView.value = BelongHomeSubView.spaces,
            activeFilter: activeFilter.value,
            onSelectFilter: selectFilter,
            activeSort: activeSort.value,
            onSelectSort: selectSort,
            isContrast: isContrast,
          );
          // Welcome, Vote & Feedback, the room header, and the composer used
          // to stay pinned and leave the posts a sliver above the tab bar.
          // They scroll with the feed at a normal text size (#932). Above
          // about 1.3 they move into the home menu so the first reflection
          // starts near the top (#951).
          final bottomClearance =
              24 + SystemInsets.navigationBar(MediaQuery.of(context));

          return Builder(
            builder: (context) {
              // The feed scroll view carries this chrome (#932). Build it before
              // the post stream resolves so a loading or failed feed can still
              // open Spaces or another room.
              final navigationSlivers = <Widget>[
                if (!largeFont && remoteConfig.bannerEnabled)
                  SliverToBoxAdapter(
                    child: CommunityAnchorBanner(
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                    ),
                  ),
                if (!largeFont)
                  SliverToBoxAdapter(
                    child: _BelongSubHeaderBar(
                      activeSubView: homeSubView.value,
                      spaceTitle: homeSpaceTitle(brand, selectedSpace.value),
                      onSelectFeed: () =>
                          homeSubView.value = BelongHomeSubView.feed,
                      onSelectSpaces: () =>
                          homeSubView.value = BelongHomeSubView.spaces,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      showVote: brand.showFeedbackEntry,
                    ),
                  ),
                if (!largeFont) SliverToBoxAdapter(child: spaceNav),
              ];

              // SliverFillRemaining gets no space once the room header is taller
              // than the phone, which is the large-text case. A box sliver keeps
              // the status in the scroll view, under the navigation.
              Widget feedStatus(Widget child) => CustomScrollView(
                key: const Key('home_feed_scroll'),
                slivers: [
                  ...navigationSlivers,
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const .all(24),
                      child: Center(child: child),
                    ),
                  ),
                ],
              );

              if (postsSnapshot.hasError) {
                return feedStatus(
                  Text('Error loading reflections: ${postsSnapshot.error}'),
                );
              }
              if (!postsSnapshot.hasData) {
                return feedStatus(const CircularProgressIndicator());
              }

              final allPosts = postsSnapshot.data!;
              final queried = FeedQuery.apply(
                posts: allPosts,
                toneFilter: activeFilter.value,
                sort: activeSort.value,
                signedIn: profile.isSignedIn,
                latestActivityByPost: activityTimestampsAsync.valueOrNull,
                commentCounts: commentCountsAsync.valueOrNull,
                userInterests: FeedQuery.interestsFrom(
                  comfortBadges: profile.comfortBadges,
                  bio: profile.bio,
                  tagline: profile.tagline,
                ),
              );
              final posts = visibleHomeFeedPosts(
                brand: brand,
                selectedSpace: selectedSpace.value,
                queried: queried,
              );

              final showInlineComposer =
                  (kIsWeb || !isDesktop) &&
                  selectedSpace.value != 'saved_for_later' &&
                  !ref.watch(isCurrentMemberBannedProvider);

              final feedSlivers = <Widget>[
                ...navigationSlivers,
                if (!largeFont &&
                    brand.isBema &&
                    selectedSpace.value != 'saved_for_later')
                  SliverToBoxAdapter(
                    child: BemaThisWeekCard(
                      study: currentBemaWeeklyStudy,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      showCalendarDate: brand.isBema,
                      onJoinCall: () => openGroupCallLobby(
                        context: context,
                        displayName: profile.displayName,
                        initialCallId: currentBemaWeeklyStudy.callRoom,
                        shareOrigin: Uri.parse(flavor.websiteUrl),
                      ),
                      onOpenDiscussion: () => openBemaWeeklyDiscussion(
                        activeFilter: activeFilter,
                        selectSpace: selectSpace,
                        highlightedPostId: highlightedPostId,
                        study: currentBemaWeeklyStudy,
                      ),
                    ),
                  ),
                if (selectedSpace.value == 'saved_for_later')
                  SliverToBoxAdapter(
                    child: Container(
                      margin: const .symmetric(horizontal: 14.0, vertical: 4.0),
                      padding: const .symmetric(
                        horizontal: 12.0,
                        vertical: 8.0,
                      ),
                      decoration: BoxDecoration(
                        color: isContrast
                            ? Colors.black
                            : primaryColor.withValues(alpha: 0.08),
                        borderRadius: .circular(10.0),
                        border: Border.all(
                          color: isContrast
                              ? Colors.yellow
                              : primaryColor.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.bookmark_added_rounded,
                            size: 16,
                            color: isContrast ? Colors.yellow : primaryColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Your private bookmarks sanctuary. Only you can see reflections saved here.',
                              maxLines: largeFont ? 2 : null,
                              overflow: largeFont
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: TextStyle(
                                fontSize: 11,
                                color: isContrast
                                    ? Colors.white
                                    : Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.color,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!largeFont && brand.isBema && bemaRoomCountLine != null)
                  SliverToBoxAdapter(
                    child: QuietDigestBanner(
                      key: const Key('bema_room_count_banner'),
                      primaryColor: primaryColor,
                      legacyMessage: bemaRoomCountLine,
                      isContrast: isContrast,
                    ),
                  ),
                if (!largeFont &&
                    !brand.isBema &&
                    quietDigestSnapshot.hasData &&
                    quietDigestSnapshot.data != null &&
                    quietDigestSnapshot.data!.isNotEmpty)
                  SliverToBoxAdapter(
                    child: QuietDigestBanner(
                      primaryColor: primaryColor,
                      legacyMessage: quietDigestSnapshot.data,
                      isContrast: isContrast,
                    ),
                  ),
                if (!largeFont && showInlineComposer)
                  SliverToBoxAdapter(
                    child: ReflectionComposer(
                      selectedSpace: selectedSpace.value,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      onSubmit:
                          ({
                            required String content,
                            required String toneTag,
                            String? specialInterestTag,
                            String? imageUrl,
                          }) => submitPost(
                            content: content,
                            toneTag: toneTag,
                            specialInterestTag: specialInterestTag,
                            imageUrl: imageUrl,
                          ),
                    ),
                  ),
              ];

              if (posts.isEmpty) {
                feedSlivers.add(
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: selectedSpace.value == 'saved_for_later'
                        ? Center(
                            child: Padding(
                              padding: const .all(24.0),
                              child: Column(
                                mainAxisSize: .min,
                                children: [
                                  Icon(
                                    Icons.bookmark_border_rounded,
                                    size: 40,
                                    color: Theme.of(context).disabledColor,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No saved reflections yet.\n\nTap the bookmark icon (🔖) on any reflection in Prayer Sanctuary or Community Spaces to save it here for private reading.',
                                    key: const Key(
                                      'saved_for_later_empty_explainer',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.color
                                          ?.withValues(alpha: 0.75),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : Center(
                            child: Padding(
                              padding: const .symmetric(horizontal: 28),
                              child: brand.isBema
                                  ? _BemaEmptyRoom(
                                      spaceKey: selectedSpace.value,
                                      signedIn: profile.isSignedIn,
                                    )
                                  : Text(
                                      profile.isSignedIn
                                          ? 'No community reflections yet in this space.'
                                          : 'Space is quiet right now.\nBe the first to share an unhurried thought.',
                                      key: const Key(
                                        'empty_reflections_placeholder',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.color
                                            ?.withValues(alpha: 0.6),
                                      ),
                                    ),
                            ),
                          ),
                  ),
                );
              } else {
                feedSlivers.add(
                  SliverPadding(
                    padding: .only(
                      left: 12.0,
                      right: 12.0,
                      top: 8.0,
                      bottom: bottomClearance,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final p = posts[index];
                        return ReflectionCard(
                          post: p,
                          isContrast: isContrast,
                          isHighlighted: highlightedPostId.value == p.id,
                          onNavigateToSaved: () =>
                              selectSpace('saved_for_later'),
                          hideDuplicateWeeklyLinks:
                              brand.isBema &&
                              selectedSpace.value != 'saved_for_later' &&
                              !largeFont,
                          onAddReaction: (reactionType) =>
                              activeRepository.toggleReaction(
                                postId: p.id,
                                reactionType: reactionType,
                                userId: profile.userId,
                                displayName: profile.displayName,
                                avatarUrl: profile.avatarUrl,
                              ),
                        );
                      }, childCount: posts.length),
                    ),
                  ),
                );
              }

              return CustomScrollView(
                key: const Key('home_feed_scroll'),
                slivers: feedSlivers,
              );
            },
          );
        },
      );
    }

    Widget buildActiveBottomTabBody() {
      switch (activeBottomTab.value) {
        case BelongBottomTab.home:
          // The feed scroll view carries the welcome card and Vote & Feedback.
          // Other home pages keep that chrome pinned so Spaces stays reachable.
          // Large text keeps both in the drawer so the page itself stays the feed
          // or the directory (#951).
          final largeFont = useLargeFontHomeLayout(
            MediaQuery.textScalerOf(context).scale(1),
          );
          final pinChrome =
              !largeFont && homeSubView.value != BelongHomeSubView.feed;
          return Column(
            children: [
              if (pinChrome && remoteConfig.bannerEnabled)
                CommunityAnchorBanner(
                  primaryColor: primaryColor,
                  isContrast: isContrast,
                ),
              if (pinChrome)
                _BelongSubHeaderBar(
                  activeSubView: homeSubView.value,
                  spaceTitle: homeSpaceTitle(brand, selectedSpace.value),
                  onSelectFeed: () =>
                      homeSubView.value = BelongHomeSubView.feed,
                  onSelectSpaces: () =>
                      homeSubView.value = BelongHomeSubView.spaces,
                  primaryColor: primaryColor,
                  isContrast: isContrast,
                  showVote: brand.showFeedbackEntry,
                ),
              Expanded(child: buildHomeBody()),
            ],
          );
        case BelongBottomTab.notifications:
          return CalmNotificationsView(
            onBackToHome: () => activeBottomTab.value = BelongBottomTab.home,
            onNavigate: (target) async {
              activeBottomTab.value = target.tab;
              if (target.spaceKey != null) {
                selectSpace(target.spaceKey!);
              }
              if (target.postId != null && target.openDiscussion) {
                final posts = await activeRepository
                    .watchPosts(
                      spaceKey: target.spaceKey ?? selectedSpace.value,
                    )
                    .first
                    .timeout(
                      const Duration(milliseconds: 600),
                      onTimeout: () => [],
                    );
                final post = posts.cast<Post?>().firstWhere(
                  (p) => p?.id == target.postId,
                  orElse: () => null,
                );
                if (context.mounted && post != null) {
                  ThreadedDiscussionSheet.show(context, post: post);
                }
              }
            },
          );
        case BelongBottomTab.msgs:
          return BelongMessagesView(
            initialActiveThreadId: activeDirectMessageThreadId.value,
          );
        case BelongBottomTab.search:
          return CommunitySearchView(
            repository: activeRepository,
            isContrast: isContrast,
          );
      }
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final largeFont = useLargeFontHomeLayout(textScale);
    final grownToolbar = textScale * 26 + 18;
    // Two title lines (15 and 11) plus padding. The bar grows with system
    // text instead of clipping the wordmark (#927).
    final toolbarHeight = textScale <= 1 || grownToolbar < kToolbarHeight
        ? kToolbarHeight
        : grownToolbar;
    // The amber flavor chip needs about 40dp. On a phone it collides with the
    // logo and the 48dp actions, including at the default font size.
    final showFlavorChip =
        brand.showEnvironmentBadge &&
        flavor.environmentTag != null &&
        textScale < 1.3 &&
        MediaQuery.sizeOf(context).width >= 520;

    final showShareThought =
        largeFont &&
        activeBottomTab.value == BelongBottomTab.home &&
        homeSubView.value == BelongHomeSubView.feed &&
        selectedSpace.value != 'saved_for_later' &&
        !ref.watch(isCurrentMemberBannedProvider) &&
        (kIsWeb || MediaQuery.sizeOf(context).width < 768);

    return Scaffold(
      key: scaffoldKey,
      drawer: largeFont
          ? LargeFontHomeDrawer(
              spaceTitle: homeSpaceTitle(brand, selectedSpace.value),
              selectedSpace: selectedSpace.value,
              feedSelected: homeSubView.value == BelongHomeSubView.feed,
              spacesSelected: homeSubView.value == BelongHomeSubView.spaces,
              activeFilter: activeFilter.value,
              activeSort: activeSort.value,
              isContrast: isContrast,
              primaryColor: primaryColor,
              showWelcome: remoteConfig.bannerEnabled,
              welcomeTitle: remoteConfig.welcomeTitle,
              welcomeMessage: remoteConfig.welcomeMessage,
              gatheringSummary: brand.isBema
                  ? bemaRoomCountLine
                  : quietDigestSnapshot.data,
              showVote: brand.showFeedbackEntry,
              onSelectFeed: () {
                activeBottomTab.value = BelongBottomTab.home;
                homeSubView.value = BelongHomeSubView.feed;
              },
              onSelectSpaces: () {
                activeBottomTab.value = BelongBottomTab.home;
                homeSubView.value = BelongHomeSubView.spaces;
              },
              onSelectSpace: (spaceKey) {
                activeBottomTab.value = BelongBottomTab.home;
                selectSpace(spaceKey);
              },
              onSelectFilter: selectFilter,
              onSelectSort: selectSort,
              onOpenVote: openVoteAndFeedback,
              onOpenAbout: openAbout,
              onBackToSpaces: () {
                activeBottomTab.value = BelongBottomTab.home;
                homeSubView.value = BelongHomeSubView.spaces;
              },
            )
          : null,
      floatingActionButton: showShareThought
          ? LargeFontShareThoughtButton(
              onPressed: () => showLargeFontComposer(
                context: context,
                selectedSpace: selectedSpace.value,
                primaryColor: primaryColor,
                isContrast: isContrast,
                onSubmit: submitPost,
              ),
            )
          : null,
      appBar: AppBar(
        elevation: 0.5,
        toolbarHeight: toolbarHeight,
        titleSpacing: 8,
        automaticallyImplyLeading: false,
        leading: largeFont
            ? Semantics(
                identifier: 'large_font_open_drawer_button',
                button: true,
                label:
                    'Open navigation menu, ${homeSpaceTitle(brand, selectedSpace.value)}',
                hint: 'Opens the large-text home menu, including About and sensory settings',
                excludeSemantics: true,
                onTap: () => scaffoldKey.currentState?.openDrawer(),
                child: IconButton(
                  key: const Key('large_font_open_drawer_button'),
                  tooltip: 'Open navigation menu',
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => scaffoldKey.currentState?.openDrawer(),
                  icon: const Icon(Icons.menu_rounded),
                ),
              )
            : null,
        title: InkWell(
          key: const Key('belong_app_bar_title_tap_target'),
          excludeFromSemantics: true,
          borderRadius: .circular(8),
          onTap: () {
            final now = DateTime.now();
            if (easterEggLastTap.value == null ||
                now.difference(easterEggLastTap.value!).inSeconds > 4) {
              easterEggTapCount.value = 1;
            } else {
              easterEggTapCount.value++;
            }
            easterEggLastTap.value = now;

            if (easterEggTapCount.value >= 7) {
              easterEggTapCount.value = 0;
              ObservabilityEasterEggDialog.show(context);
            }
          },
          child: Padding(
            padding: const .symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                // The DEV chip plus four 48dp actions overflow a phone once
                // text is large. The chip stays at the default size. The
                // sign-in wall still names the flavor.
                if (showFlavorChip) ...[
                  FlavorEnvironmentChip(tag: flavor.environmentTag!),
                  const SizedBox(width: 6),
                ],
                if (brand.logoAssetPath.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: .circular(6),
                    child: Image.asset(
                      brand.logoAssetPath,
                      key: const Key('belong_header_logo'),
                      width: 28,
                      height: 28,
                      errorBuilder: (_, _, _) =>
                          const Text('♾️', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      if (brand.isBema)
                        const Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              'BEMA',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                            Text(
                              'Discussion Group',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Flexible(
                              child: Semantics(
                                container: true,
                                explicitChildNodes: true,
                                child: Text(
                                  brand.shortName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BelongTextStyles.of(context).emphasis
                                      .copyWith(fontSize: 15),
                                ),
                              ),
                            ),
                            if (!brand.isBema) ...[
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Refuge',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BelongTextStyles.of(context).emphasis
                                      .copyWith(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      if (!brand.isBema)
                        Row(
                          children: [
                            if (brand.showLiveStatus) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isLiveFeed
                                      ? const Color(0xFF4CAF50)
                                      : const Color(0xFF68A67D),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Semantics(
                                identifier:
                                    'active_sensory_theme_${currentMode.name}',
                                label: brand.isBema
                                    ? brand.tagline
                                    : 'Active sensory theme ${_sensoryThemeLabel(currentMode)}',
                                container: true,
                                explicitChildNodes: true,
                                child: Text(
                                  brand.isBema
                                      ? brand.tagline
                                      : largeFont
                                      ? '${homeSpaceTitle(brand, selectedSpace.value)} • '
                                            '${isLiveFeed ? "Live" : "Resilient"}'
                                      : 'Calm Tech • ${isLiveFeed ? "Live" : "Resilient"}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.color
                                        ?.withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          Semantics(
            identifier: 'home_high_contrast_toggle_button',
            button: true,
            // The name stays here without a tooltip on Belong. A tooltip hit
            // region was remaining over Vote & Feedback after the pointer
            // passed this icon. Bema has no Vote button, so the tooltip is safe.
            label: brand.isBema
                ? (isContrast ? 'Standard contrast' : 'High contrast')
                : (isContrast
                      ? 'Switch to Sage Theme'
                      : 'Switch to High Contrast'),
            hint: 'Toggles high-contrast sensory comfort',
            excludeSemantics: true,
            child: IconButton(
              key: const Key('home_high_contrast_toggle_button'),
              // Identifier lives on the wrapping Semantics so Maestro can toggle
              // sensory comfort without relying on the unlabeled Belong tooltip.
              tooltip: brand.isBema
                  ? (isContrast ? 'Standard contrast' : 'High contrast')
                  : '',
              icon: Icon(
                brand.isBema
                    ? Icons.contrast
                    : (isContrast
                          ? Icons.contrast_rounded
                          : Icons.circle_outlined),
                color: isContrast ? Colors.yellow : null,
                size: 20,
              ),
              onPressed: () {
                if (themeNotifier != null) {
                  themeNotifier!.toggleHighContrast();
                } else {
                  ref
                      .read(sensoryThemeModeProvider.notifier)
                      .toggleHighContrast();
                }
              },
            ),
          ),
          if (!brand.isBema)
            Semantics(
              identifier: 'sensory_theme_toggle_button',
              button: true,
              label: 'Sensory Themes',
              hint: 'Opens Clean, Sage, Dark, and Contrast palettes',
              child: PopupMenuButton<SensoryMode>(
                tooltip: 'Sensory Themes',
                icon: const Icon(Icons.brightness_6_rounded, size: 20),
                onSelected: setSensoryMode,
                itemBuilder: (context) => [
                  _sensoryThemeMenuItem(
                    mode: SensoryMode.clean,
                    emoji: '☀️',
                    label: 'Clean',
                  ),
                  _sensoryThemeMenuItem(
                    mode: SensoryMode.sage,
                    emoji: '🌿',
                    label: 'Sage',
                  ),
                  _sensoryThemeMenuItem(
                    mode: SensoryMode.charcoal,
                    emoji: '🌙',
                    label: 'Dark',
                  ),
                  _sensoryThemeMenuItem(
                    mode: SensoryMode.contrast,
                    emoji: '👁️',
                    label: 'Contrast',
                  ),
                ],
              ),
            ),
          // About moves into the home menu at large text. The icon plus the
          // menu button overflow a phone-width bar by a pixel or two.
          if (!largeFont)
            Semantics(
              identifier: 'about_belong_info_button',
              button: true,
              label: aboutActionLabel(brand),
              hint: 'Opens About Belong and sensory comfort settings',
              child: IconButton(
                tooltip: kIsWeb ? '' : aboutActionLabel(brand),
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                onPressed: openAbout,
              ),
            ),
          Padding(
            padding: const .symmetric(horizontal: 2.0),
            child: Semantics(
              label: 'Create post or image post (+)',
              button: true,
              child: PopupMenuButton<String>(
                key: const Key('home_top_bar_create_post_button'),
                tooltip: '',
                offset: const Offset(0, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: .circular(14),
                  side: BorderSide(
                    color: isContrast
                        ? Colors.white
                        : Theme.of(context).dividerColor,
                  ),
                ),
                onSelected: (action) {
                  if (ref.read(isCurrentMemberBannedProvider)) return;
                  if (largeFont) {
                    showLargeFontComposer(
                      context: context,
                      selectedSpace: selectedSpace.value == 'saved_for_later'
                          ? 'general_chat'
                          : selectedSpace.value,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      isImagePost: action == 'create_image_post',
                      onSubmit: submitPost,
                    );
                    return;
                  }
                  if (action == 'create_post') {
                    _showCreatePostModal(
                      context: context,
                      selectedSpace: selectedSpace.value == 'saved_for_later'
                          ? 'general_chat'
                          : selectedSpace.value,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      isImagePost: false,
                      onSubmit: submitPost,
                    );
                  } else if (action == 'create_image_post') {
                    _showCreatePostModal(
                      context: context,
                      selectedSpace: selectedSpace.value == 'saved_for_later'
                          ? 'general_chat'
                          : selectedSpace.value,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      isImagePost: true,
                      onSubmit: submitPost,
                    );
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String>(
                    key: const Key('menu_item_create_post'),
                    value: 'create_post',
                    child: Row(
                      children: [
                        Container(
                          padding: const .all(6),
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.15),
                            borderRadius: .circular(8),
                          ),
                          child: Icon(
                            Icons.edit_note_rounded,
                            color: primaryColor,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisSize: .min,
                            children: [
                              const Text(
                                'Create Post',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Share an unhurried thought or prayer',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    key: const Key('menu_item_create_image_post'),
                    value: 'create_image_post',
                    child: Row(
                      children: [
                        Container(
                          padding: const .all(6),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: .circular(8),
                          ),
                          child: const Icon(
                            Icons.image_outlined,
                            color: Colors.amber,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisSize: .min,
                            children: [
                              const Text(
                                'Create Image Post',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Share a meme, photo, or scripture art',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                child: Container(
                  padding: const .all(6),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ),
          if (!profile.isSignedIn)
            Padding(
              padding: const .symmetric(horizontal: 4),
              // Below 1.2 the word fits beside the other 48dp actions. Up to 2
              // it ellipsizes in a capped width. At 2 and above that cap leaves
              // no readable letters, so the control is the icon. The tooltip is
              // the accessible Sign In name.
              child: textScale >= 2
                  ? IconButton.filledTonal(
                      key: const Key('home_top_bar_sign_in_button'),
                      tooltip: 'Sign In',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => SimpleAuthScreen.show(context),
                      icon: const Icon(
                        Icons.login_rounded,
                        semanticLabel: 'Sign In',
                      ),
                    )
                  : FilledButton.tonalIcon(
                      key: const Key('home_top_bar_sign_in_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const .symmetric(horizontal: 10, vertical: 0),
                      ),
                      onPressed: () => SimpleAuthScreen.show(context),
                      icon: const Icon(Icons.login_rounded, size: 15),
                      label: textScale < 1.2
                          ? const Text(
                              'Sign In',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : const SizedBox(
                              width: 64,
                              child: Text(
                                'Sign In',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                    ),
            )
          else
            Padding(
              padding: const .only(right: 8),
              child: Semantics(
                button: true,
                identifier: 'profile_avatar_button',
                label: 'Member Profile',
                child: InkWell(
                  key: const Key('belong_profile_avatar_button'),
                  borderRadius: .circular(999),
                  onTap: () => MemberProfileDialog.show(context),
                  child: Tooltip(
                    message: 'Member Profile (${profile.displayName})',
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: isContrast
                          ? Colors.yellow
                          : primaryColor.withValues(alpha: 0.2),
                      backgroundImage:
                          (profile.avatarUrl != null &&
                              profile.avatarUrl!.isNotEmpty)
                          ? NetworkImage(profile.avatarUrl!)
                          : null,
                      onBackgroundImageError:
                          (profile.avatarUrl != null &&
                              profile.avatarUrl!.isNotEmpty)
                          ? (_, _) {}
                          : null,
                      child:
                          (profile.avatarUrl == null ||
                              profile.avatarUrl!.isEmpty)
                          ? Text(
                              profile.initials,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isContrast ? Colors.black : primaryColor,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: PopScope(
        canPop:
            activeBottomTab.value == BelongBottomTab.home &&
            homeSubView.value == BelongHomeSubView.feed &&
            selectedSpace.value == defaultHomeSpace(brand),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (homeSubView.value == BelongHomeSubView.comingSoonItem ||
              homeSubView.value == BelongHomeSubView.membersDirectory) {
            homeSubView.value = BelongHomeSubView.spaces;
            return;
          }
          if (homeSubView.value == BelongHomeSubView.spaces) {
            homeSubView.value = BelongHomeSubView.feed;
            return;
          }
          if (activeBottomTab.value != BelongBottomTab.home) {
            activeBottomTab.value = BelongBottomTab.home;
            return;
          }
          final rootSpace = defaultHomeSpace(brand);
          if (selectedSpace.value != rootSpace) {
            selectedSpace.value = rootSpace;
          }
        },
        child: RepaintBoundary(
          key: rootFeedbackRepaintBoundaryKey,
          child: SafeArea(
            top: false,
            bottom: true,
            left: true,
            right: true,
            child: ref.watch(isCurrentMemberBannedProvider)
                ? const Center(child: _BannedSessionLockout())
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: Column(
                        children: [
                          const UnverifiedEmailBanner(),
                          if (previewJoinCallSurface(
                                previewEnabled:
                                    streamVideoPreviewEnabled &&
                                    ref.watch(previewFeaturesEnabledProvider),
                                signedIn: profile.isSignedIn,
                                config: StreamVideoConfig.fromDefines(),
                                hideWhenUnconfigured: true,
                              ) ==
                              PreviewJoinCallSurface.ready)
                            PreviewJoinCallEntry(
                              previewEnabled:
                                  streamVideoPreviewEnabled &&
                                  ref.watch(previewFeaturesEnabledProvider),
                              signedIn: profile.isSignedIn,
                              config: StreamVideoConfig.fromDefines(),
                              hideWhenUnconfigured: true,
                              compact: true,
                              initialCallId: previewCallIdFromLink(
                                Uri.base.toString(),
                              ),
                              onJoin: (request) => openGroupCallLobby(
                                context: context,
                                displayName: profile.displayName,
                                initialCallId: request.callId,
                                shareOrigin: belongStreamGroupCallShareOrigin(
                                  flavor: ref.watch(appFlavorProvider),
                                  pageLocation: Uri.base,
                                ),
                              ),
                            )
                          else if (groupCallEntryVisible(
                            compileTimePreview: streamVideoPreviewEnabled,
                            previewFeaturesEnabled: ref.watch(
                              previewFeaturesEnabledProvider,
                            ),
                            signedIn: profile.isSignedIn,
                          ))
                            GroupCallPreviewBanner(
                              initialCallId: groupCallIdFromLocation(Uri.base),
                              displayName: profile.displayName,
                              shareOrigin: belongStreamGroupCallShareOrigin(
                                flavor: ref.watch(appFlavorProvider),
                                pageLocation: Uri.base,
                              ),
                            ),
                          Expanded(child: buildActiveBottomTabBody()),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
      bottomNavigationBar: BelongBottomNavBar(
        currentTab: activeBottomTab.value,
        isContrast: isContrast,
        onSelectTab: (tab) {
          activeBottomTab.value = tab;
          analytics.logBottomTabSelected(tab.name);
        },
      ),
    );
  }
}

/// Backward-compatible alias for SanctuaryHomeScreen.
typedef SanctuaryHomeScreen = RefugeHomeScreen;

class _BelongSubHeaderBar extends StatelessWidget {
  const _BelongSubHeaderBar({
    required this.activeSubView,
    required this.spaceTitle,
    required this.onSelectFeed,
    required this.onSelectSpaces,
    required this.primaryColor,
    required this.isContrast,
    this.showVote = true,
  });

  final BelongHomeSubView activeSubView;

  /// Name of the space whose posts [onSelectFeed] shows.
  final String spaceTitle;
  final VoidCallback onSelectFeed;
  final VoidCallback onSelectSpaces;
  final Color primaryColor;
  final bool isContrast;
  final bool showVote;

  @override
  Widget build(BuildContext context) {
    final isFeed = activeSubView == BelongHomeSubView.feed;
    final isSpaces = activeSubView == BelongHomeSubView.spaces;
    final postsLabel = thisSpaceSectionLabel(spaceTitle);

    Future<void> openVoteAndFeedback() async {
      final bytes = await captureRepaintBoundary(
        rootFeedbackRepaintBoundaryKey,
      );
      if (context.mounted) {
        BelongFeedbackAndVotingSheet.show(context, screenshotBytes: bytes);
      }
    }

    final feedChip = _webSemanticsTarget(
      label: postsLabel,
      identifier: 'feed_tab',
      selected: isFeed,
      onTap: onSelectFeed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, maxWidth: 280),
        child: ChoiceChip(
          key: const Key('subnav_feed_tab'),
          label: Text(postsLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: isFeed,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onSelected: (_) => onSelectFeed(),
        ),
      ),
    );
    final spacesChip = _webSemanticsTarget(
      label: allSpacesSectionLabel,
      identifier: 'spaces_tab',
      selected: isSpaces,
      onTap: onSelectSpaces,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: ChoiceChip(
          key: const Key('subnav_spaces_tab'),
          label: const Text(allSpacesSectionLabel),
          selected: isSpaces,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onSelected: (_) => onSelectSpaces(),
        ),
      ),
    );
    final voteChip = _webSemanticsTarget(
      label: 'Vote & Feedback',
      identifier: 'vote_feedback_button',
      onTap: openVoteAndFeedback,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: ActionChip(
          key: const Key('open_feedback_and_voting_button'),
          avatar: const Icon(Icons.how_to_vote_outlined, size: 16),
          label: const Text('Vote & Feedback'),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onPressed: openVoteAndFeedback,
        ),
      ),
    );

    return Padding(
      padding: const .fromLTRB(12, 10, 12, 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A single row plus a trailing spacer pushes Vote & Feedback past
          // the right edge on a phone-width web viewport, where hit testing
          // ignores the overflow. Wide layouts keep the chip on the right.
          if (constraints.maxWidth >= 520) {
            return Row(
              children: [
                Flexible(child: feedChip),
                const SizedBox(width: 8),
                spacesChip,
                const Spacer(),
                if (showVote) voteChip,
              ],
            );
          }
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [feedChip, spacesChip, if (showVote) voteChip],
          );
        },
      ),
    );
  }
}

void _showCreatePostModal({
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
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: .vertical(top: .circular(20)),
    ),
    builder: (ctx) => SystemBottomInset(
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Padding(
                padding: const .fromLTRB(16, 14, 16, 4),
                child: Row(
                  mainAxisAlignment: .spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isImagePost
                              ? Icons.image_outlined
                              : Icons.post_add_rounded,
                          size: 20,
                          color: primaryColor,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isImagePost
                              ? 'Create Image Post'
                              : 'Create Reflection Post',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              ReflectionComposer(
                selectedSpace: selectedSpace,
                primaryColor: primaryColor,
                isContrast: isContrast,
                isImagePost: isImagePost,
                isModal: true,
                onSubmit:
                    ({
                      required String content,
                      required String toneTag,
                      String? specialInterestTag,
                      String? imageUrl,
                    }) => onSubmit(
                      content: content,
                      toneTag: toneTag,
                      specialInterestTag: specialInterestTag,
                      imageUrl: imageUrl,
                    ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Stable semantics identifiers for home sub-nav chips (Patrol / Maestro parity).
Widget _webSemanticsTarget({
  required String label,
  required String identifier,
  required VoidCallback onTap,
  bool selected = false,
  required Widget child,
}) => Semantics(
  label: label,
  identifier: identifier,
  button: true,
  selected: selected,
  container: true,
  excludeSemantics: true,
  onTap: onTap,
  child: child,
);

/// Short accessible name for [mode]. Menu items and the calm-tech status
/// use the same words so Maestro can assert the theme that was just chosen.
String _sensoryThemeLabel(SensoryMode mode) => switch (mode) {
  SensoryMode.clean => 'Clean',
  SensoryMode.sage => 'Sage',
  SensoryMode.charcoal => 'Dark',
  SensoryMode.contrast => 'Contrast',
};

/// Popup rows whose accessible name is exactly [label].
///
/// The emoji is decorative. Leaving it in the semantics tree makes the
/// menuitem's name "🌙 Dark", which Maestro's full-string match will not
/// hit with `tapOn: "Dark"`. [PopupMenuItem] already exposes a tappable
/// menuitem; a tooltip on the row would only prepend another copy of the
/// same word.
PopupMenuItem<SensoryMode> _sensoryThemeMenuItem({
  required SensoryMode mode,
  required String emoji,
  required String label,
}) => PopupMenuItem<SensoryMode>(
  value: mode,
  child: Semantics(
    identifier: 'sensory_theme_${mode.name}',
    label: label,
    button: true,
    child: Row(
      children: [
        ExcludeSemantics(
          child: Text(emoji, style: const TextStyle(fontSize: 14)),
        ),
        const SizedBox(width: 8),
        Text(label),
      ],
    ),
  ),
);

/// Blocks the community for a banned session, then ends that sign-in.
class _BannedSessionLockout extends ConsumerStatefulWidget {
  const _BannedSessionLockout();

  @override
  ConsumerState<_BannedSessionLockout> createState() =>
      _BannedSessionLockoutState();
}

class _BannedSessionLockoutState extends ConsumerState<_BannedSessionLockout> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Keep the lockout copy up after this session ends. Signing out first
      // swaps AuthGate back to the sign-in form and the message never stays.
      ref.read(banRefusalVisibleProvider.notifier).state = true;
      ref.read(memberProfileProvider.notifier).signOut();
    });
  }

  @override
  Widget build(BuildContext context) => const AccountPausedLockout();
}

class _BemaEmptyRoom extends StatelessWidget {
  const _BemaEmptyRoom({required this.spaceKey, required this.signedIn});

  final String spaceKey;
  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final message = switch (spaceKey) {
      'resources_videos' =>
        'Nothing here yet. This week’s episode is on the card above.',
      _ when signedIn =>
        'Nothing in this room yet. A post here will show up in this list.',
      _ => 'Nothing in this room yet. Sign in when you want to post.',
    };
    return Text(
      message,
      key: const Key('empty_reflections_placeholder'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 18,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
    );
  }
}
