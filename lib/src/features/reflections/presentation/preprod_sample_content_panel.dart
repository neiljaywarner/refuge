import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../feedback/data/feature_votes_providers.dart';

/// One seeded pre-prod sample reflection with its comment count.
class PreProdSampleReflection {
  const PreProdSampleReflection({
    required this.id,
    required this.spaceTitle,
    required this.authorName,
    required this.body,
    required this.commentCount,
  });

  final String id;
  final String spaceTitle;
  final String authorName;
  final String body;
  final int commentCount;
}

const _sampleQuery = '''
SELECT r.id, r.author_name, r.body, COALESCE(s.title, '') AS space_title,
  (SELECT COUNT(*) FROM sanctuary_comments c WHERE c.reflection_id = r.id) AS comment_count
FROM sanctuary_reflections r
LEFT JOIN sanctuary_spaces s ON s.id = r.space_id
WHERE r.id LIKE 'belong-sample-%'
ORDER BY r.created_at DESC
''';

PreProdSampleReflection _fromRow(Map<String, Object?> row) => PreProdSampleReflection(
  id: (row['id'] as String?) ?? '',
  spaceTitle: (row['space_title'] as String?) ?? '',
  authorName: (row['author_name'] as String?) ?? '',
  body: (row['body'] as String?) ?? '',
  commentCount: (row['comment_count'] as int?) ?? 0,
);

/// Live seeded sample reflections from the synced pre-prod database.
final preProdSampleReflectionsProvider = StreamProvider<List<PreProdSampleReflection>>((ref) {
  final db = ref.watch(featureVotesSyncDatabaseProvider);
  if (db == null) return Stream.value(const []);
  return db
      .watch(_sampleQuery)
      .map((rows) => [for (final row in rows) _fromRow(row)]);
});

/// Small pre-prod-only panel listing the seeded sample reflections.
///
/// Renders nothing in production, when no PowerSync database is bound, or
/// before any sample rows have synced.
class PreProdSampleContentPanel extends ConsumerWidget {
  const PreProdSampleContentPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    if (flavor.isProduction) return const SizedBox.shrink();
    final samples = ref.watch(preProdSampleReflectionsProvider).valueOrNull ?? const [];
    if (samples.isEmpty) return const SizedBox.shrink();
    return PreProdSampleContentList(samples: samples);
  }
}

/// Presentational list used by [PreProdSampleContentPanel].
class PreProdSampleContentList extends StatelessWidget {
  const PreProdSampleContentList({super.key, required this.samples});

  final List<PreProdSampleReflection> samples;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('preprod_sample_content_panel'),
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pre-prod sample reflections', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text('Practice content for pre-prod. Not real member posts.'),
          for (final sample in samples) ...[
            const Divider(height: 16),
            Text(
              [sample.spaceTitle, sample.authorName].where((s) => s.isNotEmpty).join(' • '),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 2),
            Text(sample.body),
            if (sample.commentCount > 0)
              Text(
                sample.commentCount == 1 ? '1 comment' : '${sample.commentCount} comments',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ],
      ),
    ),
  );
}
