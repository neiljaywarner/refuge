import 'package:flutter/material.dart';

import 'bema_weekly_source_links.dart';
import 'bema_weekly_study.dart';

/// Readable Weekly Study post: a short intro, labeled links, then numbered questions.
///
/// The stored [weeklyDiscussionBody] stays in sync for search and the comment
/// sheet. This widget is what the feed paints, so a cloud row that still has
/// the older URL dump does not show that dump.
class BemaWeeklyPostBody extends StatelessWidget {
  const BemaWeeklyPostBody({
    super.key,
    required this.study,
    required this.postId,
    required this.isContrast,
    this.showLinks = true,
  });

  final BemaWeeklyStudy study;
  final String postId;
  final bool isContrast;

  /// The This Week card already has the links. The pinned post hides them.
  final bool showLinks;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = isContrast || dark ? Colors.white : const Color(0xFF14211C);
    final intro = TextStyle(color: ink, fontSize: 16, height: 1.4, fontWeight: FontWeight.w600);
    final prose = Semantics(
      identifier: 'bema_weekly_post_body',
      container: true,
      // The visible lines say the same words as this label. Exclude them so
      // a screen reader announces the weekly post once.
      excludeSemantics: true,
      label: weeklyDiscussionBody(study),
      hint: 'This week\'s study notes and discussion questions',
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            'This week is BEMA ${study.episodeNumber}, ${study.title}.',
            style: intro.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text('${study.subtitle}. We gather ${study.gatheringLabel}.', style: intro),
          const SizedBox(height: 4),
          Text(
            'It follows episode ${study.followsEpisodeNumber}, ${study.followsTitle}.',
            style: intro.copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 10),
          Text('Discussion questions', style: intro.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (var i = 0; i < study.questions.length; i++) ...[
            Text(
              '${i + 1}. ${study.questions[i]}',
              style: intro.copyWith(fontWeight: FontWeight.w500),
            ),
            if (i != study.questions.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
    if (!showLinks) return prose;
    return Column(
      crossAxisAlignment: .start,
      children: [
        prose,
        const SizedBox(height: 12),
        BemaWeeklySourceLinks(study: study, idPrefix: 'bema_post_$postId', foregroundColor: ink),
      ],
    );
  }
}
