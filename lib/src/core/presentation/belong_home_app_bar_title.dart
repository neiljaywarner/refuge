import 'package:flutter/material.dart';

import '../theme/refuge_text_styles.dart';
import '../../features/branding/domain/community_brand_config.dart';

/// Home app-bar wordmark that stays readable on a 360dp phone.
///
/// The product suffix drops on a narrow bar so the community name can fit.
/// Large text scales the name down instead of clipping it.
class BelongHomeAppBarTitle extends StatelessWidget {
  const BelongHomeAppBarTitle({
    super.key,
    required this.brand,
    required this.largeFont,
    required this.spaceTitle,
    required this.isLiveFeed,
    required this.subtitleColor,
    required this.liveDotColor,
  });

  final CommunityBrandConfig brand;
  final bool largeFont;
  final String spaceTitle;
  final bool isLiveFeed;
  final Color? subtitleColor;
  final Color liveDotColor;

  @override
  Widget build(BuildContext context) {
    if (brand.isBema) {
      return const Column(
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
            style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w600),
          ),
        ],
      );
    }

    final narrow = MediaQuery.sizeOf(context).width < 380;
    final titleStyle = RefugeTextStyles.of(context).emphasis.copyWith(fontSize: 15);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: .min,
            children: [
              Semantics(
                container: true,
                explicitChildNodes: true,
                child: Text(
                  brand.shortName,
                  key: const Key('belong_app_bar_short_name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
              ),
              if (!narrow) ...[
                const SizedBox(width: 4),
                Text(
                  'Refuge',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RefugeTextStyles.of(context).emphasis
                      .copyWith(fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ],
            ],
          ),
        ),
        Row(
          children: [
            if (brand.showLiveStatus) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(shape: BoxShape.circle, color: liveDotColor),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                largeFont
                    ? '$spaceTitle • ${isLiveFeed ? "Live" : "Resilient"}'
                    : 'Calm Tech • ${isLiveFeed ? "Live" : "Resilient"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: subtitleColor),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
