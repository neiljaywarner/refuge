import 'community_search_item.dart';

/// When search matches [CommunitySearchItem.toneTag] or
/// [CommunitySearchItem.specialInterestTag] but not visible body or author
/// text, return a calm affordance label for the result row (#697).
String? communitySearchMatchedTagLabel({required CommunitySearchItem item, required String query}) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return null;

  final bodyMatches = item.content.toLowerCase().contains(normalized);
  final authorMatches = item.authorName.toLowerCase().contains(normalized);
  if (bodyMatches || authorMatches) return null;

  if (item.toneTag.toLowerCase().contains(normalized)) {
    return 'Matched tag: ${_displayTag(item.toneTag)}';
  }
  final interest = item.specialInterestTag;
  if (interest != null && interest.toLowerCase().contains(normalized)) {
    return 'Matched tag: $interest';
  }
  return null;
}

String _displayTag(String toneTag) {
  var label = toneTag.trim();
  if (label.startsWith('[') && label.endsWith(']') && label.length > 2) {
    label = label.substring(1, label.length - 1);
  }
  return label;
}

/// True when [item] should appear for a non-empty [query] (same rules as feed search).
bool communitySearchItemMatches({required CommunitySearchItem item, required String query}) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  return item.content.toLowerCase().contains(normalized) ||
      item.authorName.toLowerCase().contains(normalized) ||
      item.toneTag.toLowerCase().contains(normalized) ||
      (item.specialInterestTag?.toLowerCase().contains(normalized) ?? false);
}
