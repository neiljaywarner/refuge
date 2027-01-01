import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:refuge_about_ui/refuge_about_ui.dart' as about_ui;
import 'package:talker_flutter/talker_flutter.dart';

import '../../branding/domain/community_brand_config.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../../core/build/build_identity.dart';
import '../../../core/config/other_site_info_button.dart';
import '../../../core/logging/app_logger.dart';
import '../../sensory_themes/domain/sensory_font_scale.dart';
import '../../sensory_themes/domain/sensory_mode.dart';
import 'about_build_stamp.dart';

export 'package:refuge_about_ui/refuge_about_ui.dart' show AppVersionLabel;

/// Name of the control that opens About, and the dialog's own title.
///
/// Belong stays "About Belong". Compact discussion-group brands use the full
/// name in the same shape.
String aboutActionLabel(CommunityBrandConfig brand) =>
    brand.isBema ? 'About ${brand.fullName}' : 'About Belong';

about_ui.AboutSensoryMode _aboutMode(SensoryMode mode) => switch (mode) {
  SensoryMode.clean => about_ui.AboutSensoryMode.clean,
  SensoryMode.sage => about_ui.AboutSensoryMode.sage,
  SensoryMode.charcoal => about_ui.AboutSensoryMode.charcoal,
  SensoryMode.contrast => about_ui.AboutSensoryMode.contrast,
};

SensoryMode _sensoryMode(about_ui.AboutSensoryMode mode) => switch (mode) {
  about_ui.AboutSensoryMode.clean => SensoryMode.clean,
  about_ui.AboutSensoryMode.sage => SensoryMode.sage,
  about_ui.AboutSensoryMode.charcoal => SensoryMode.charcoal,
  about_ui.AboutSensoryMode.contrast => SensoryMode.contrast,
};

about_ui.AboutFontScale _aboutFontScale(SensoryFontScale scale) => switch (scale) {
  SensoryFontScale.standard => about_ui.AboutFontScale.standard,
  SensoryFontScale.comfort => about_ui.AboutFontScale.comfort,
  SensoryFontScale.spacious => about_ui.AboutFontScale.spacious,
  SensoryFontScale.clarity => about_ui.AboutFontScale.clarity,
};

SensoryFontScale _sensoryFontScale(about_ui.AboutFontScale scale) => switch (scale) {
  about_ui.AboutFontScale.standard => SensoryFontScale.standard,
  about_ui.AboutFontScale.comfort => SensoryFontScale.comfort,
  about_ui.AboutFontScale.spacious => SensoryFontScale.spacious,
  about_ui.AboutFontScale.clarity => SensoryFontScale.clarity,
};

about_ui.AboutDialogCopy _copyFor(CommunityBrandConfig brand) {
  if (!brand.isBema) {
    return about_ui.AboutDialogCopy(communityName: brand.fullName);
  }
  return about_ui.AboutDialogCopy.compact(
    communityName: brand.fullName,
    actionLabel: aboutActionLabel(brand),
    demoLabel: 'A small group that discusses the BEMA podcast together.',
  );
}

Widget _belongLogo() => ClipRRect(
  borderRadius: .circular(8),
  child: Image.asset(
    'assets/images/belong_logo.png',
    width: 32,
    height: 32,
    errorBuilder: (_, _, _) => const Text('♾️', style: TextStyle(fontSize: 22)),
  ),
);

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
  final brand = _brandOrBelong(context);
  about_ui.showAboutRefugeDialog(
    context,
    primaryColor: primaryColor,
    isContrast: isContrast,
    copy: _copyFor(brand),
    currentMode: _aboutMode(currentMode),
    onSelectMode: onSelectMode == null ? null : (mode) => onSelectMode(_sensoryMode(mode)),
    currentFontScale: _aboutFontScale(currentFontScale),
    onSelectFontScale: onSelectFontScale == null
        ? null
        : (scale) => onSelectFontScale(_sensoryFontScale(scale)),
    buildIdentity: aboutBuildIdentityFrom(buildIdentity ?? BuildIdentity.fromEnvironment),
    loadVersion: loadVersion,
    onOpenFeedback: onOpenFeedback,
    onOpenDiagnostics: brand.isBema
        ? null
        : () {
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => TalkerScreen(talker: talker)));
          },
    logo: brand.isBema ? null : _belongLogo(),
    titleTrailing: brand.isBema ? null : const OtherSiteInfoButton(),
    textStyles: aboutTextStylesFrom(context),
  );
}

/// Belong copy when the dialog is opened outside a [ProviderScope] (widget tests).
CommunityBrandConfig _brandOrBelong(BuildContext context) {
  try {
    return ProviderScope.containerOf(context).read(communityBrandConfigProvider);
  } catch (error) {
    // containerOf reports a missing ProviderScope as StateError.
    if (error is! StateError) rethrow;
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
