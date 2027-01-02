import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

import 'search_ui_copy.dart';

/// Instant keyword search chrome for a host-provided result list.
///
/// Belong 1.0 shows the empty-state copy while results are still loading, then
/// the same copy when the filtered list is empty. This view keeps that
/// behavior so a thin wrapper can render identically.
class CommunitySearchView<T> extends StatefulWidget {
  const CommunitySearchView({
    super.key,
    required this.items,
    required this.itemId,
    required this.matchesQuery,
    required this.matchedTagLabel,
    required this.itemBuilder,
    this.copy = const SearchUiCopy(),
  });

  final List<T> items;
  final String Function(T item) itemId;
  final bool Function(T item, String query) matchesQuery;
  final String? Function(T item, String query) matchedTagLabel;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final SearchUiCopy copy;

  @override
  State<CommunitySearchView<T>> createState() => _CommunitySearchViewState<T>();
}

class _CommunitySearchViewState<T> extends State<CommunitySearchView<T>> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _queryFocusNode = FocusNode(debugLabel: 'community_search');
  int _fieldGeneration = 0;

  @override
  void dispose() {
    _queryController.dispose();
    _queryFocusNode.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _queryController.clear();
    // On web, pressing clear blurs the accessibility input and removes its
    // editing listeners. Flutter then regains focus without reattaching them,
    // so further typing never reaches the controller. Start a fresh editing
    // session while keeping the same controller.
    setState(() => _fieldGeneration++);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final editable = _queryFocusNode.context?.findAncestorStateOfType<EditableTextState>();
      if (editable != null) {
        editable.requestKeyboard();
      } else {
        _queryFocusNode.requestFocus();
      }
    });
  }

  String get _query => _queryController.text.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final copy = widget.copy;
    final posts = widget.items.where((item) => widget.matchesQuery(item, query)).toList();

    return Padding(
      padding: const .all(12),
      child: Column(
        children: [
          if (copy.title.isNotEmpty) ...[
            Align(alignment: Alignment.centerLeft, child: Text(copy.title)),
            const Gap(10),
          ],
          KeyedSubtree(
            key: ValueKey<int>(_fieldGeneration),
            child: TextField(
              key: const Key('community_search_text_field'),
              controller: _queryController,
              focusNode: _queryFocusNode,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: copy.hintText,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: query.isNotEmpty
                    ? IconButton(icon: const Icon(Icons.clear_rounded), onPressed: _clearQuery)
                    : null,
                border: OutlineInputBorder(borderRadius: .circular(12)),
                isDense: true,
              ),
            ),
          ),
          const Gap(10),
          Expanded(
            child: posts.isEmpty
                ? Center(child: Text(copy.emptyStateText, style: const TextStyle(fontSize: 13)))
                : ListView.builder(
                    itemCount: posts.length,
                    itemBuilder: (context, index) {
                      final item = posts[index];
                      final matchedTag = widget.matchedTagLabel(item, query);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (matchedTag != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 4, bottom: 4),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Chip(
                                  key: Key('search_matched_tag_${widget.itemId(item)}'),
                                  visualDensity: VisualDensity.compact,
                                  label: Text(matchedTag, style: const TextStyle(fontSize: 11)),
                                ),
                              ),
                            ),
                          widget.itemBuilder(context, item),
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
