import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:talker_flutter/talker_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../branding/domain/community_brand_config.dart';
import '../../branding/presentation/brand_config_provider.dart';

import '../../../core/build/build_identity.dart';
import '../../../core/config/other_site_info_button.dart';
import '../../../core/logging/app_logger.dart';
import '../../sensory_themes/domain/sensory_font_scale.dart';
import '../../sensory_themes/domain/sensory_mode.dart';
import 'about_build_stamp.dart';

/// Dialog content width. Wide windows keep 520. A phone uses the width left
/// after the dialog's horizontal inset so the title row does not overflow.
double _aboutDialogWidth(double screenWidth) {
  final available = screenWidth - 80;
  if (available < 160) return 160;
  if (available > 520) return 520;
  return available;
}

/// Opens Giphy's home page from the About gratitude line.
///
/// Failure stays quiet: the sentence above the link is still readable.
Future<void> _openGiphyHome() async {
  try {
    await launchUrl(
      Uri.parse('https://giphy.com'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // The gratitude line stays readable when the browser cannot open.
  }
}

/// Name of the control that opens About, and the dialog's own title.
///
/// Belong stays "About Belong". BEMA uses its full name in the same shape.
String aboutActionLabel(CommunityBrandConfig brand) =>
    brand.isBema ? 'About ${brand.fullName}' : 'About Belong';

/// Shows the About Belong on the Spectrum & Sensory Settings dialog
/// (with all hackathon / Judge API Explorer clutter removed per Issue #18).
///
/// [buildIdentity] defaults to the compile-time dart-defines. When they are
/// absent the dialog shows git commit `unknown`, build time `unknown`, and
/// source `dev`. It does not invent a commit SHA.
/// [loadVersion] defaults to the platform package version from pubspec.
void showAboutRefugeDialog(
  BuildContext context, {
  required Color primaryColor,
  required bool isContrast,
  SensoryMode currentMode = SensoryMode.sage,
  ValueChanged<SensoryMode>? onSelectMode,
  SensoryFontScale currentFontScale = SensoryFontScale.standard,
  ValueChanged<SensoryFontScale>? onSelectFontScale,
  BuildIdentity? buildIdentity,
  Future<AppVersionLabel> Function()? loadVersion,
  VoidCallback? onOpenFeedback,
}) {
  final identity = buildIdentity ?? BuildIdentity.fromEnvironment;
  final versionFuture = (loadVersion ?? loadPackageVersion)();
  showDialog(
    context: context,
    builder: (ctx) {
      final brand = _brandOrBelong(ctx);
      return Semantics(
        identifier: 'about_belong_dialog',
        namesRoute: true,
        scopesRoute: true,
        explicitChildNodes: true,
        container: true,
        label: aboutActionLabel(brand),
        child: AlertDialog(
          // The title, verse, and font chips grow with system text. Scrolling
          // the dialog keeps them reachable instead of overflowing the screen.
          scrollable: true,
          title: Row(
            children: [
              if (!brand.isBema)
                ClipRRect(
                  borderRadius: .circular(8),
                  child: Image.asset(
                    'assets/images/belong_logo.png',
                    width: 32,
                    height: 32,
                    errorBuilder: (_, _, _) =>
                        const Text('♾️', style: TextStyle(fontSize: 22)),
                  ),
                ),
              if (!brand.isBema) const Gap(10),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  children: [
                    AboutDialogTitle(
                      version: versionFuture,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      communityName: brand.isBema
                          ? aboutActionLabel(brand)
                          : brand.fullName,
                      includeVersion: !brand.isBema,
                    ),
                    if (!brand.isBema)
                      Text(
                        'belongonthespectrum.com • Partnered with DFW Church',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                  ],
                ),
              ),
              if (!brand.isBema) const OtherSiteInfoButton(),
            ],
          ),
          content: SizedBox(
            // 520 is the comfortable reading width. On a phone the dialog inset
            // is about 80dp, so the content must shrink instead of overflowing.
            width: _aboutDialogWidth(MediaQuery.sizeOf(ctx).width),
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                if (!brand.isBema)
                  Container(
                    padding: const .all(10),
                    decoration: BoxDecoration(
                      color: isContrast
                          ? Colors.yellow.withValues(alpha: 0.1)
                          : primaryColor.withValues(alpha: 0.08),
                      borderRadius: .circular(8),
                      border: Border.all(
                        color: isContrast
                            ? Colors.yellow
                            : primaryColor.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          '"I praise you because I am fearfully and wonderfully made; your works are wonderful, I know that full well."',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        SizedBox(height: 4),
                        Semantics(
                          label: 'Psalm 139:14',
                          excludeSemantics: true,
                          child: Text(
                            '— Psalm 139:14',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!brand.isBema) const Gap(12),
                if (brand.isBema)
                  const Text(
                    'A small group that discusses the BEMA podcast together.',
                    key: Key('about_bema_demo_label'),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else
                  AboutBuildStamp(identity: identity, version: versionFuture),
                const Gap(12),
                // Dedicated High Contrast Mode Toggle (Issue #277)
                Semantics(
                  identifier: 'about_high_contrast_switch',
                  toggled: currentMode == SensoryMode.contrast,
                  label: 'High Contrast Mode',
                  hint: 'Turns the stark black and yellow sensory comfort palette on or off',
                  child: SwitchListTile(
                    contentPadding: .zero,
                    dense: true,
                    title: const Text(
                      'High Contrast Mode',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: const Text(
                      'Stark black & yellow palette for maximum visual clarity',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: currentMode == SensoryMode.contrast,
                    onChanged: (val) {
                      onSelectMode?.call(
                        val ? SensoryMode.contrast : SensoryMode.sage,
                      );
                      Navigator.pop(ctx);
                    },
                  ),
                ),
                if (!brand.isBema) ...[
                  const Gap(6),
                  const Text(
                    'Sensory Theme Palettes:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(6),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 4.0,
                    children: [
                      _sensoryChoiceChip(
                        identifier: 'about_sensory_theme_clean',
                        label: '☀️ Clean Slate',
                        selected: currentMode == SensoryMode.clean,
                        onSelected: () {
                          onSelectMode?.call(SensoryMode.clean);
                          Navigator.pop(ctx);
                        },
                      ),
                      _sensoryChoiceChip(
                        identifier: 'about_sensory_theme_sage',
                        label: '🌿 Sage Botanical',
                        selected: currentMode == SensoryMode.sage,
                        onSelected: () {
                          onSelectMode?.call(SensoryMode.sage);
                          Navigator.pop(ctx);
                        },
                      ),
                      _sensoryChoiceChip(
                        identifier: 'about_sensory_theme_charcoal',
                        label: '🌙 Dark',
                        selected: currentMode == SensoryMode.charcoal,
                        onSelected: () {
                          onSelectMode?.call(SensoryMode.charcoal);
                          Navigator.pop(ctx);
                        },
                      ),
                      _sensoryChoiceChip(
                        identifier: 'about_sensory_theme_contrast',
                        label: '👁️ High Contrast',
                        selected: currentMode == SensoryMode.contrast,
                        onSelected: () {
                          onSelectMode?.call(SensoryMode.contrast);
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                  const Gap(12),
                  // Sensory Font Scaling Presets (Issue #277)
                  const Text(
                    'Sensory Font Scaling (Visual Ergonomics):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(4),
                  const Text(
                    'Adjust typography size to relieve visual crowding and reading fatigue:',
                    style: TextStyle(fontSize: 11),
                  ),
                  const Gap(6),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 4.0,
                    children: [
                      for (final scale in SensoryFontScale.values)
                        Semantics(
                          identifier: 'sensory_font_scale_${scale.name}',
                          button: true,
                          selected: currentFontScale == scale,
                          label: '${scale.label} (${scale.percentage})',
                          hint: 'Sets sensory font size to ${scale.percentage}',
                          child: ChoiceChip(
                            label: Text('${scale.label} (${scale.percentage})'),
                            selected: currentFontScale == scale,
                            onSelected: (_) {
                              onSelectFontScale?.call(scale);
                              Navigator.pop(ctx);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
                if (!brand.isBema) ...[
                  const Divider(height: 20),
                  Text(
                    'About Belong on the Spectrum:',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Gap(4),
                  Text(
                    brand.isBema
                        ? '• A small group that discusses the BEMA podcast together.\n'
                              '• This week’s episode, show notes, and call stay at the top of Weekly Study.\n'
                              '• Quiet on purpose: no auto-playing media.'
                        : '• A welcoming Christian & neurodivergent/autistic fellowship community.\n'
                              '• Designed with calm-tech principles: zero surprise pop-ups, zero auto-playing media, and clear conversational intent tags.\n'
                              '• Community announcements and guidance are updated unhurriedly by organizers.',
                    style: const TextStyle(fontSize: 11.5, height: 1.4),
                  ),
                  const Gap(8),
                  Text(
                    key: const Key('about_giphy_line'),
                    brand.isBema
                        ? 'GIF features are gratefully powered by GIPHY.'
                        : 'GIF features are gratefully powered by GIPHY. GIPHY does not endorse Belong.',
                    style: const TextStyle(fontSize: 11.5, height: 1.4),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('about_giphy_link'),
                      style: TextButton.styleFrom(
                        padding: .zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _openGiphyHome,
                      child: const Text(
                        'giphy.com',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const Divider(height: 20),
                  const Text(
                    'Community Support & Feedback:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(4),
                  // Soft launch (#495): help is in-app Vote & Feedback only.
                  // Do not add a public support address here.
                  const Text(
                    key: Key('about_support_copy'),
                    '• Use in-app Vote & Feedback only. Tap Vote & Feedback on the Home screen.\n'
                    '• Share help, an idea, or a quirk there.',
                    style: TextStyle(fontSize: 11.5, height: 1.4),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (onOpenFeedback != null && brand.showFeedbackEntry)
              TextButton.icon(
                key: const Key('about_dialog_open_feedback_button'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenFeedback();
                },
                icon: const Icon(Icons.how_to_vote_outlined, size: 16),
                label: const Text(
                  'Vote & Feedback',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            if (!brand.isBema)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TalkerScreen(talker: talker),
                    ),
                  );
                },
                icon: const Icon(Icons.receipt_long_rounded, size: 16),
                label: const Text(
                  'Diagnostics & Logs',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            Semantics(
              identifier: 'about_belong_close_button',
              button: true,
              hint: 'Closes the About dialog',
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget _sensoryChoiceChip({
  required String identifier,
  required String label,
  required bool selected,
  required VoidCallback onSelected,
}) => Semantics(
  identifier: identifier,
  button: true,
  selected: selected,
  label: label,
  hint: 'Applies this sensory comfort theme',
  child: ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onSelected(),
  ),
);

/// Belong copy when the dialog is opened outside a [ProviderScope] (widget tests).
CommunityBrandConfig _brandOrBelong(BuildContext context) {
  try {
    return ProviderScope.containerOf(context)
        .read(communityBrandConfigProvider);
  } on StateError {
    return const CommunityBrandConfig.belong();
  }
}

/// Backward-compatible alias for showAboutRefugeDialog.
void showAboutSanctuaryDialog(
  BuildContext context, {
  required Color primaryColor,
  required bool isContrast,
  SensoryMode currentMode = SensoryMode.sage,
  ValueChanged<SensoryMode>? onSelectMode,
  SensoryFontScale currentFontScale = SensoryFontScale.standard,
  ValueChanged<SensoryFontScale>? onSelectFontScale,
  BuildIdentity? buildIdentity,
  Future<AppVersionLabel> Function()? loadVersion,
  VoidCallback? onOpenFeedback,
}) => showAboutRefugeDialog(
  context,
  primaryColor: primaryColor,
  isContrast: isContrast,
  currentMode: currentMode,
  onSelectMode: onSelectMode,
  currentFontScale: currentFontScale,
  onSelectFontScale: onSelectFontScale,
  buildIdentity: buildIdentity,
  loadVersion: loadVersion,
  onOpenFeedback: onOpenFeedback,
);
