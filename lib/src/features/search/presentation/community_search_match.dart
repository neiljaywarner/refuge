import 'package:refuge_search_ui/refuge_search_ui.dart' as search_ui;

import '../../reflections/domain/post.dart';

search_ui.CommunitySearchItem _itemFromPost(Post post) => search_ui.CommunitySearchItem(
  id: post.id,
  authorName: post.authorName,
  toneTag: post.toneTag,
  content: post.content,
  specialInterestTag: post.specialInterestTag,
);

/// When search matches [Post.toneTag] or [Post.specialInterestTag] but not visible
/// body or author text, return a calm affordance label for the result row (#697).
String? communitySearchMatchedTagLabel({required Post post, required String query}) =>
    search_ui.communitySearchMatchedTagLabel(item: _itemFromPost(post), query: query);

/// True when [post] should appear for a non-empty [query] (same rules as feed search).
bool communitySearchPostMatches({required Post post, required String query}) =>
    search_ui.communitySearchItemMatches(item: _itemFromPost(post), query: query);
