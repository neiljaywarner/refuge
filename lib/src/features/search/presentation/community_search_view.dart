import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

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
    final queryController = useTextEditingController();
    final query = useValueListenable(queryController).text.trim().toLowerCase();
    final reloadTick = useState(0);
    final allPostsSnapshot = useFuture(useMemoized(_loadAllPosts, [repository, reloadTick.value]));

    final isBema = ref.watch(communityBrandConfigProvider).isBema;

    // On the BEMA brand, search shows only what the BEMA feed shows (#1020).
    final posts = (allPostsSnapshot.data ?? const <Post>[]).where((p) {
      if (isBema && !bemaKeepsFeedPost(p)) return false;
      return communitySearchPostMatches(post: p, query: query);
    }).toList();

    final searchContext = context;
    return Padding(
      padding: const .all(12),
      child: Column(
        children: [
          TextField(
            key: const Key('community_search_text_field'),
            controller: queryController,
            decoration: InputDecoration(
              hintText: isBema
                  ? 'Search posts in this group...'
                  : 'Search posts, Memes, Online Resources / Videos, or special interests...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: queryController.clear,
                    )
                  : null,
              border: OutlineInputBorder(borderRadius: .circular(12)),
              isDense: true,
            ),
          ),
          const Gap(10),
          Expanded(
            child: posts.isEmpty
                ? const Center(
                    child: Text(
                      'No matching community posts found.',
                      style: TextStyle(fontSize: 13),
                    ),
                  )
                : ListView.builder(
                    itemCount: posts.length,
                    itemBuilder: (context, index) {
                      final p = posts[index];
                      final matchedTag = communitySearchMatchedTagLabel(post: p, query: query);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (matchedTag != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 4, bottom: 4),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Chip(
                                  key: Key('search_matched_tag_${p.id}'),
                                  visualDensity: VisualDensity.compact,
                                  label: Text(matchedTag, style: const TextStyle(fontSize: 11)),
                                ),
                              ),
                            ),
                          ReflectionCard(
                            post: p,
                            isContrast: isContrast,
                            repository: repository,
                            onDeleted: () {
                              if (searchContext.mounted) reloadTick.value++;
                            },
                            onAddReaction: (reactionType) =>
                                repository.addReaction(postId: p.id, reactionType: reactionType),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
