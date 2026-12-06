import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../branding/presentation/brand_config_provider.dart';
import 'reflections_providers.dart';

const List<String> kToneFilters = [
  'All',
  '[General Chat]',
  '[Fellowship]',
  '[Prayer Request]',
  '[Comfort Only]',
  '[Bible Deep-Dive]',
  '[Special Interest Infodump]',
  '[Autism & Faith Meme]',
  '[Giving Thanks]',
  '[Question]',
  '[Resource]',
  '[Other]',
];

/// Visible label. The BEMA build drops the literal square brackets.
String toneTagLabel(String tag, {required bool bema}) {
  if (!bema || tag == 'All') return tag;
  return tag.replaceAll('[', '').replaceAll(']', '').trim();
}

/// Tone menu for the active brand. BEMA hides Belong-only tags.
List<String> toneFiltersForBrand({required bool bema}) {
  if (!bema) return kToneFilters;
  const hidden = {
    '[Special Interest Infodump]',
    '[Autism & Faith Meme]',
    '[Autism & Faith Memes]',
  };
  return [
    for (final filter in kToneFilters)
      if (!hidden.contains(filter)) filter,
  ];
}

/// Stable semantics id / widget key for a tone filter pill.
String toneFilterSemanticsId(String filter) {
  if (filter == 'All') return 'tone_filter_chip_all';
  final slug = filter
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return 'tone_filter_chip_$slug';
}

/// Horizontal filter row allowing members to filter by intent tag.
class ToneFilterRow extends ConsumerWidget {
  final String activeFilter;
  final ValueChanged<String> onSelectFilter;

  const ToneFilterRow({
    super.key,
    required this.activeFilter,
    required this.onSelectFilter,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bema = _toneRowIsBema(ref);
    final filters = toneFiltersForBrand(bema: bema);
    return Padding(
      padding: const .symmetric(horizontal: 14.0, vertical: 2.0),
      child: Row(
        children: [
          const Text(
            'Filter: ',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const Gap(6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: filters.map((f) {
                  final isSelected = activeFilter == f;
                  final semanticsId = toneFilterSemanticsId(f);
                  final label = toneTagLabel(f, bema: bema);
                  return Padding(
                    padding: const .only(right: 6.0),
                    child: Semantics(
                      identifier: semanticsId,
                      button: true,
                      selected: isSelected,
                      label: label,
                      child: ChoiceChip(
                        key: Key(semanticsId),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        showCheckmark: false,
                        label: Text(
                          label,
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: isSelected,
                        onSelected: (_) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!context.mounted) return;
                            ref.read(activeFilterProvider.notifier).state = f;
                            onSelectFilter(f);
                          });
                        },
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Belong when this row is built outside a [ProviderScope], which some
/// widget tests still do. The tap handler already tolerated that.
bool _toneRowIsBema(WidgetRef ref) {
  try {
    return ref.watch(communityBrandConfigProvider).isBema;
  } on Object {
    return false;
  }
}
