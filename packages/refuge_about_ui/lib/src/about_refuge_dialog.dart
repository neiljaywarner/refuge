import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import 'about_build_stamp.dart';
import 'about_models.dart';

/// Dialog content width. Wide windows keep 520. A phone uses the width left
/// after the dialog's horizontal inset so the title row does not overflow.
double aboutDialogWidth(double screenWidth) {
  final available = screenWidth - 80;
  if (available < 160) return 160;
  if (available > 520) return 520;
  return available;
}

/// Opens the tenant gratitude URL. Failure stays quiet: the sentence above
/// the link is still readable.
Future<void> openAboutExternalUrl(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    // The gratitude line stays readable when the browser cannot open.
  }
}

/// Shows the About dialog with Belong 1.0 layout and parameterized tenant copy.
///
/// [buildIdentity] defaults to the compile-time dart-defines. When they are
/// absent the dialog shows git commit `unknown`, build time `unknown`, and
/// source `dev`. It does not invent a commit SHA.
/// [loadVersion] defaults to the platform package version from pubspec.
void showAboutRefugeDialog(
  BuildContext context, {
  required Color primaryColor,
  required bool isContrast,
  AboutDialogCopy copy = const AboutDialogCopy(),
  AboutSensoryMode currentMode = AboutSensoryMode.sage,
  ValueChanged<AboutSensoryMode>? onSelectMode,
  AboutFontScale currentFontScale = AboutFontScale.standard,
  ValueChanged<AboutFontScale>? onSelectFontScale,
  AboutBuildIdentity? buildIdentity,
  Future<AppVersionLabel> Function()? loadVersion,
  VoidCallback? onOpenFeedback,
  VoidCallback? onOpenDiagnostics,
  Widget? logo,
  Widget? titleTrailing,
  AboutTextStyles? textStyles,
}) {
  final identity = buildIdentity ?? AboutBuildIdentity.fromEnvironment;
  final versionFuture = (loadVersion ?? loadPackageVersion)();
  showDialog(
    context: context,
    builder: (ctx) {
      final dialog = Semantics(
        namesRoute: true,
        scopesRoute: true,
        explicitChildNodes: true,
        container: true,
        label: copy.actionLabel,
        child: AlertDialog(
          // The title, verse, and font chips grow with system text. Scrolling
          // the dialog keeps them reachable instead of overflowing the screen.
          scrollable: true,
          title: Row(
            children: [
              if (copy.showLogo)
                logo ?? Text(copy.logoFallback, style: const TextStyle(fontSize: 22)),
              if (copy.showLogo) const Gap(10),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  children: [
                    AboutDialogTitle(
                      version: versionFuture,
                      primaryColor: primaryColor,
                      isContrast: isContrast,
                      communityName: copy.resolvedTitleName,
                      includeVersion: copy.includeVersion,
                    ),
                    if (copy.showSubtitle)
                      Text(
                        copy.subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                  ],
                ),
              ),
              if (copy.showTitleTrailing && titleTrailing != null) titleTrailing,
            ],
          ),
          content: SizedBox(
            // 520 is the comfortable reading width. On a phone the dialog inset
            // is about 80dp, so the content must shrink instead of overflowing.
            width: aboutDialogWidth(MediaQuery.sizeOf(ctx).width),
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                if (copy.showScripture)
                  Container(
                    padding: const .all(10),
                    decoration: BoxDecoration(
                      color: isContrast
                          ? Colors.yellow.withValues(alpha: 0.1)
                          : primaryColor.withValues(alpha: 0.08),
                      borderRadius: .circular(8),
                      border: Border.all(
                        color: isContrast ? Colors.yellow : primaryColor.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          copy.scriptureQuote,
                          style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic),
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          label: copy.scriptureSemanticsLabel,
                          excludeSemantics: true,
                          child: Text(
                            copy.scriptureCitation,
                            style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (copy.showScripture) const Gap(12),
                if (copy.demoLabel != null)
                  Text(
                    copy.demoLabel!,
                    key: const Key('about_bema_demo_label'),
                    style: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600),
                  )
                else if (copy.showBuildStamp)
                  AboutBuildStamp(
                    identity: identity,
                    version: versionFuture,
                    heading: copy.buildStampHeading,
                    copyLabel: copy.copyBuildInfoLabel,
                    copiedMessage: copy.buildInfoCopiedMessage,
                  ),
                const Gap(12),
                // Dedicated High Contrast Mode Toggle (Issue #277)
                SwitchListTile(
                  contentPadding: .zero,
                  dense: true,
                  title: Text(
                    copy.highContrastTitle,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(copy.highContrastSubtitle, style: const TextStyle(fontSize: 11)),
                  value: currentMode == AboutSensoryMode.contrast,
                  onChanged: (val) {
                    onSelectMode?.call(val ? AboutSensoryMode.contrast : AboutSensoryMode.sage);
                    Navigator.pop(ctx);
                  },
                ),
                if (copy.showSensoryPalettes) ...[
                  const Gap(6),
                  Text(
                    copy.palettesHeading,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(6),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 4.0,
                    children: [
                      ChoiceChip(
                        label: Text(copy.paletteCleanLabel),
                        selected: currentMode == AboutSensoryMode.clean,
                        onSelected: (_) {
                          onSelectMode?.call(AboutSensoryMode.clean);
                          Navigator.pop(ctx);
                        },
                      ),
                      ChoiceChip(
                        label: Text(copy.paletteSageLabel),
                        selected: currentMode == AboutSensoryMode.sage,
                        onSelected: (_) {
                          onSelectMode?.call(AboutSensoryMode.sage);
                          Navigator.pop(ctx);
                        },
                      ),
                      ChoiceChip(
                        label: Text(copy.paletteDarkLabel),
                        selected: currentMode == AboutSensoryMode.charcoal,
                        onSelected: (_) {
                          onSelectMode?.call(AboutSensoryMode.charcoal);
                          Navigator.pop(ctx);
                        },
                      ),
                      ChoiceChip(
                        label: Text(copy.paletteContrastLabel),
                        selected: currentMode == AboutSensoryMode.contrast,
                        onSelected: (_) {
                          onSelectMode?.call(AboutSensoryMode.contrast);
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                ],
                if (copy.showFontScaling) ...[
                  const Gap(12),
                  // Sensory Font Scaling Presets (Issue #277)
                  Text(
                    copy.fontScalingHeading,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(4),
                  Text(copy.fontScalingSubtitle, style: const TextStyle(fontSize: 11)),
                  const Gap(6),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 4.0,
                    children: [
                      for (final scale in AboutFontScale.values)
                        ChoiceChip(
                          label: Text('${scale.label} (${scale.percentage})'),
                          selected: currentFontScale == scale,
                          onSelected: (_) {
                            onSelectFontScale?.call(scale);
                            Navigator.pop(ctx);
                          },
                        ),
                    ],
                  ),
                ],
                if (copy.showCommunityDetails) ...[
                  const Divider(height: 20),
                  Text(
                    copy.aboutHeading,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(4),
                  Text(copy.aboutBody, style: const TextStyle(fontSize: 11.5, height: 1.4)),
                  const Gap(8),
                  Text(
                    key: const Key('about_giphy_line'),
                    copy.giphyLine,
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
                      onPressed: () => unawaited(openAboutExternalUrl(copy.giphyUrl)),
                      child: Text(copy.giphyLinkLabel, style: const TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const Divider(height: 20),
                  Text(
                    copy.supportHeading,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Gap(4),
                  // Soft launch (#495): help is in-app Vote & Feedback only.
                  // Do not add a public support address here.
                  Text(
                    key: const Key('about_support_copy'),
                    copy.supportCopy,
                    style: const TextStyle(fontSize: 11.5, height: 1.4),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (onOpenFeedback != null && copy.showFeedbackEntry)
              TextButton.icon(
                key: const Key('about_dialog_open_feedback_button'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenFeedback();
                },
                icon: const Icon(Icons.how_to_vote_outlined, size: 16),
                label: Text(copy.feedbackLabel, style: const TextStyle(fontSize: 12)),
              ),
            if (copy.showDiagnostics && onOpenDiagnostics != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onOpenDiagnostics();
                },
                icon: const Icon(Icons.receipt_long_rounded, size: 16),
                label: Text(copy.diagnosticsLabel, style: const TextStyle(fontSize: 12)),
              ),
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(copy.closeLabel)),
          ],
        ),
      );
      if (textStyles == null) return dialog;
      final theme = Theme.of(ctx);
      return Theme(
        data: theme.copyWith(extensions: [...theme.extensions.values, textStyles]),
        child: dialog,
      );
    },
  );
}

/// Backward-compatible alias for showAboutRefugeDialog.
void showAboutSanctuaryDialog(
  BuildContext context, {
  required Color primaryColor,
  required bool isContrast,
  AboutDialogCopy copy = const AboutDialogCopy(),
  AboutSensoryMode currentMode = AboutSensoryMode.sage,
  ValueChanged<AboutSensoryMode>? onSelectMode,
  AboutFontScale currentFontScale = AboutFontScale.standard,
  ValueChanged<AboutFontScale>? onSelectFontScale,
  AboutBuildIdentity? buildIdentity,
  Future<AppVersionLabel> Function()? loadVersion,
  VoidCallback? onOpenFeedback,
  VoidCallback? onOpenDiagnostics,
  Widget? logo,
  Widget? titleTrailing,
  AboutTextStyles? textStyles,
}) => showAboutRefugeDialog(
  context,
  primaryColor: primaryColor,
  isContrast: isContrast,
  copy: copy,
  currentMode: currentMode,
  onSelectMode: onSelectMode,
  currentFontScale: currentFontScale,
  onSelectFontScale: onSelectFontScale,
  buildIdentity: buildIdentity,
  loadVersion: loadVersion,
  onOpenFeedback: onOpenFeedback,
  onOpenDiagnostics: onOpenDiagnostics,
  logo: logo,
  titleTrailing: titleTrailing,
  textStyles: textStyles,
);
