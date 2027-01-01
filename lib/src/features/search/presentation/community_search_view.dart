import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_search_ui/refuge_search_ui.dart' as search_ui;

import '../../bema_weekly/bema_weekly_study.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../reflections/data/post_repository.dart';
import '../../reflections/domain/post.dart';
import '../../reflections/presentation/reflection_card.dart';
import 'community_search_match.dart';

/// Instant keyword, author, and special-interest search view for the `Search`
/// bottom navigation tab (#18, #22), built as a [HookConsumerWidget].
class CommunitySearchView extends HookConsumerWidget {
  const CommunitySearchView({super.key, required this.repository, required this.isContrast});

  final PostRepository repository;
  final bool isContrast;

  static const List<String> _searchableSpaces = [
    'prayer',
    'study',
    'announcements',
    'special_interests',
    'general',
    'general_chat',
    'start_here',
    'memes',
    'resources_videos',
    'actually_autistic_chat',
    'friends_chat',
    'family_chat',
  ];

  Future<List<Post>> _loadAllPosts() async {
    final seenIds = <String>{};
    final results = <Post>[];
    for (final space in _searchableSpaces) {
      final posts = await repository.getPosts(spaceKey: space);
      for (final post in posts) {
        if (seenIds.add(post.id)) {
          results.add(post);
        }
      }
    }
    return results;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allPostsSnapshot = useFuture(useMemoized(_loadAllPosts, [repository]));

    final isBema = ref.watch(communityBrandConfigProvider).isBema;

    // On the BEMA brand, search shows only what the BEMA feed shows (#1020).
    final posts = (allPostsSnapshot.data ?? const <Post>[])
        .where((post) => !isBema || bemaKeepsFeedPost(post))
        .toList();

    return search_ui.CommunitySearchView<Post>(
      items: posts,
      itemId: (post) => post.id,
      matchesQuery: (post, query) => communitySearchPostMatches(post: post, query: query),
      matchedTagLabel: (post, query) => communitySearchMatchedTagLabel(post: post, query: query),
      copy: search_ui.SearchUiCopy(
        hintText: isBema
            ? 'Search posts in this group...'
            : 'Search posts, Memes, Online Resources / Videos, or special interests...',
      ),
      itemBuilder: (context, post) => ReflectionCard(
        post: post,
        isContrast: isContrast,
        onAddReaction: (reactionType) =>
            repository.addReaction(postId: post.id, reactionType: reactionType),
      ),
    );
  }
}
