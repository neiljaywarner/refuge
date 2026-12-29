import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Version and build number from the running package (pubspec via the platform).
class AppVersionLabel {
  const AppVersionLabel({this.version = '', this.buildNumber = ''});

  static const unknown = AppVersionLabel();

  final String version;
  final String buildNumber;

  bool get isKnown => version.trim().isNotEmpty;

  /// `v0.9.1+2`, or `v0.9.1` when there is no build number. Null when unknown.
  String? get titleSuffix {
    if (!isKnown) return null;
    final name = version.trim();
    final number = buildNumber.trim();
    if (number.isEmpty) return 'v$name';
    return 'v$name+$number';
  }

  String get versionLine => titleSuffix ?? 'unknown';
}

/// Reads [PackageInfo]. Returns [AppVersionLabel.unknown] if the platform
/// plugin is unavailable (widget tests, or a host without package metadata).
Future<AppVersionLabel> loadPackageVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.trim().isEmpty) return AppVersionLabel.unknown;
    return AppVersionLabel(version: info.version.trim(), buildNumber: info.buildNumber.trim());
  } catch (_) {
    return AppVersionLabel.unknown;
  }
}

/// Compile-time identity of the running binary.
///
/// Empty defines stay empty. This type never substitutes a made-up commit SHA.
const gitCommitShaDefine = 'GIT_COMMIT_SHA';
const buildTimeMsDefine = 'BUILD_TIME_MS';
const releaseTagDefine = 'RELEASE_TAG';

/// Default commit URL prefix. Empty hides the URL until a tenant supplies a host.
const belongGitCommitUrlPrefix = '';

final RegExp _fullGitSha = RegExp(r'^[0-9a-f]{40}$');
final RegExp _epochMillis = RegExp(r'^[1-9]\d{0,12}$');

/// Lowercase 40-hex commit, or null when [raw] is not exactly one full SHA.
String? fullGitShaOrNull(String raw) {
  final lines = raw
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.length != 1) return null;
  final sha = lines.single.toLowerCase();
  if (!_fullGitSha.hasMatch(sha)) return null;
  return sha;
}

/// Positive Unix epoch milliseconds, or null when [raw] is missing or invalid.
int? epochMillisOrNull(String raw) {
  final trimmed = raw.trim();
  if (!_epochMillis.hasMatch(trimmed)) return null;
  return int.tryParse(trimmed);
}

/// ISO-8601 UTC with millisecond precision, for example
/// `2026-10-24T22:42:02.123Z`.
String formatUtcEpochMillis(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true);
  String two(int n) => n.toString().padLeft(2, '0');
  String three(int n) => n.toString().padLeft(3, '0');
  final year = dt.year.toString().padLeft(4, '0');
  return '$year-${two(dt.month)}-${two(dt.day)}'
      'T${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}.'
      '${three(dt.millisecond)}Z';
}

/// Values baked in with `--dart-define` at compile time.
class AboutBuildIdentity {
  const AboutBuildIdentity({
    this.gitCommitSha = '',
    this.buildTimeMs = '',
    this.releaseTag = '',
    this.commitUrlPrefix = belongGitCommitUrlPrefix,
  });

  /// Identity of this binary. Empty when the defines were not passed.
  static const fromEnvironment = AboutBuildIdentity(
    gitCommitSha: String.fromEnvironment(gitCommitShaDefine),
    buildTimeMs: String.fromEnvironment(buildTimeMsDefine),
    releaseTag: String.fromEnvironment(releaseTagDefine),
  );

  final String gitCommitSha;
  final String buildTimeMs;
  final String releaseTag;
  final String commitUrlPrefix;

  /// Full lowercase SHA, or null when the define is missing or not a full SHA.
  String? get commitShaOrNull => fullGitShaOrNull(gitCommitSha);

  /// SHA suitable for display. `unknown` when [commitShaOrNull] is null.
  String get commitLabel => commitShaOrNull ?? 'unknown';

  int? get buildTimeEpochMs => epochMillisOrNull(buildTimeMs);

  /// ISO-8601 UTC, or `unknown` when [buildTimeMs] is missing or invalid.
  String get buildTimeUtcLabel {
    final ms = buildTimeEpochMs;
    if (ms == null) return 'unknown';
    return formatUtcEpochMillis(ms);
  }

  /// `2026-10-24T22:42:02.123Z (1761345722123 ms)`, or `unknown`.
  String get buildTimeLine {
    final ms = buildTimeEpochMs;
    if (ms == null) return 'unknown';
    return '${formatUtcEpochMillis(ms)} ($ms ms)';
  }

  String? get commitUrl {
    final sha = commitShaOrNull;
    if (sha == null) return null;
    final prefix = commitUrlPrefix.trim();
    if (prefix.isEmpty) return null;
    return '$prefix$sha';
  }

  String? get releaseTagOrNull {
    final tag = releaseTag.trim();
    if (tag.isEmpty) return null;
    return tag;
  }

  /// True for a normal local `flutter run` that passed none of the defines.
  bool get isLocalDevBuild =>
      gitCommitSha.trim().isEmpty && buildTimeMs.trim().isEmpty && releaseTag.trim().isEmpty;

  /// `dev` for an unstamped local binary. Null when any define was supplied.
  String? get sourceLabel => isLocalDevBuild ? 'dev' : null;

  /// Plain-text block for support threads and deploy audits.
  ///
  /// [versionLine] matches the About dialog (`v0.9.1+2` or `unknown`).
  String supportClipboardBlock({required String versionLine}) {
    final buffer = StringBuffer()
      ..writeln('Version: $versionLine')
      ..writeln('Git commit: $commitLabel')
      ..writeln('Build time: $buildTimeLine');
    final release = releaseTagOrNull;
    if (release != null) buffer.writeln('Release: $release');
    final url = commitUrl;
    if (url != null) buffer.writeln(url);
    final source = sourceLabel;
    if (source != null) buffer.writeln('Source: $source');
    return buffer.toString().trimRight();
  }
}

/// Four text roles used by the About title and build stamp.
class AboutTextStyles extends ThemeExtension<AboutTextStyles> {
  const AboutTextStyles({
    required this.title,
    required this.body,
    required this.caption,
    required this.emphasis,
  });

  final TextStyle title;
  final TextStyle body;
  final TextStyle caption;
  final TextStyle emphasis;

  static AboutTextStyles of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AboutTextStyles>() ?? forTheme(theme);
  }

  /// Belong 1.0 fallback styles when the host theme has no extension.
  static AboutTextStyles forTheme(ThemeData theme, {bool contrast = false}) {
    final scheme = theme.colorScheme;
    final titleColor = contrast ? const Color(0xFFFFEB3B) : scheme.primary;
    final bodyColor = contrast ? Colors.white : scheme.onSurface;
    final captionColor = contrast
        ? Colors.white70
        : (theme.textTheme.bodySmall?.color ?? scheme.onSurface);
    return AboutTextStyles(
      title: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.bold, color: titleColor),
      body: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w400, color: bodyColor),
      caption: TextStyle(
        fontSize: 11.5,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: captionColor,
      ),
      emphasis: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.bold, color: bodyColor),
    );
  }

  @override
  AboutTextStyles copyWith({
    TextStyle? title,
    TextStyle? body,
    TextStyle? caption,
    TextStyle? emphasis,
  }) => AboutTextStyles(
    title: title ?? this.title,
    body: body ?? this.body,
    caption: caption ?? this.caption,
    emphasis: emphasis ?? this.emphasis,
  );

  @override
  AboutTextStyles lerp(ThemeExtension<AboutTextStyles>? other, double t) {
    if (other is! AboutTextStyles) return this;
    return AboutTextStyles(
      title: TextStyle.lerp(title, other.title, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      caption: TextStyle.lerp(caption, other.caption, t)!,
      emphasis: TextStyle.lerp(emphasis, other.emphasis, t)!,
    );
  }
}

/// Visual ergonomics matching calm-tech accessibility and low-stimulation standards.
enum AboutSensoryMode { clean, sage, charcoal, contrast }

/// Sensory-friendly font scaling presets.
enum AboutFontScale {
  standard(1.0, 'Standard', '100%'),
  comfort(1.15, 'Comfort', '115%'),
  spacious(1.30, 'Spacious', '130%'),
  clarity(1.50, 'Max Clarity', '150%');

  final double scaleFactor;
  final String label;
  final String percentage;

  const AboutFontScale(this.scaleFactor, this.label, this.percentage);
}

/// Tenant-specific About copy. Defaults match Belong 1.0.
class AboutDialogCopy {
  const AboutDialogCopy({
    this.communityName = 'Belong on the Spectrum',
    this.titleName,
    this.actionLabel = 'About Belong',
    this.subtitle = 'belongonthespectrum.com • Partnered with DFW Church',
    this.includeVersion = true,
    this.showLogo = true,
    this.showSubtitle = true,
    this.showTitleTrailing = true,
    this.scriptureQuote = '"I praise you because I am fearfully and wonderfully made; your works are wonderful, I know that full well."',
    this.scriptureCitation = '— Psalm 139:14',
    this.scriptureSemanticsLabel = 'Psalm 139:14',
    this.showScripture = true,
    this.demoLabel,
    this.showBuildStamp = true,
    this.showSensoryPalettes = true,
    this.showFontScaling = true,
    this.showCommunityDetails = true,
    this.aboutHeading = 'About Belong on the Spectrum:',
    this.aboutBody =
        '• A welcoming Christian & neurodivergent/autistic fellowship community.\n'
        '• Designed with calm-tech principles: zero surprise pop-ups, zero auto-playing media, and clear conversational intent tags.\n'
        '• Community announcements and guidance are updated unhurriedly by organizers.',
    this.giphyLine = 'GIF features are gratefully powered by GIPHY. GIPHY does not endorse Belong.',
    this.giphyUrl = 'https://giphy.com',
    this.giphyLinkLabel = 'giphy.com',
    this.supportHeading = 'Community Support & Feedback:',
    this.supportCopy =
        '• Use in-app Vote & Feedback only. Tap Vote & Feedback on the Home screen.\n'
        '• Share help, an idea, or a quirk there.',
    this.showDiagnostics = true,
    this.showFeedbackEntry = true,
    this.feedbackLabel = 'Vote & Feedback',
    this.diagnosticsLabel = 'Diagnostics & Logs',
    this.closeLabel = 'Close',
    this.highContrastTitle = 'High Contrast Mode',
    this.highContrastSubtitle = 'Stark black & yellow palette for maximum visual clarity',
    this.palettesHeading = 'Sensory Theme Palettes:',
    this.paletteCleanLabel = '☀️ Clean Slate',
    this.paletteSageLabel = '🌿 Sage Botanical',
    this.paletteDarkLabel = '🌙 Dark',
    this.paletteContrastLabel = '👁️ High Contrast',
    this.fontScalingHeading = 'Sensory Font Scaling (Visual Ergonomics):',
    this.fontScalingSubtitle =
        'Adjust typography size to relieve visual crowding and reading fatigue:',
    this.buildStampHeading = 'This build',
    this.copyBuildInfoLabel = 'Copy build info',
    this.buildInfoCopiedMessage = 'Build info copied to clipboard',
    this.logoFallback = '♾️',
  });

  /// Compact discussion-group layout: title only, no stamp, palettes, or logs.
  const AboutDialogCopy.compact({
    required this.communityName,
    required this.actionLabel,
    required this.demoLabel,
    this.aboutBody = '',
    this.giphyLine = 'GIF features are gratefully powered by GIPHY.',
  }) : titleName = actionLabel,
       subtitle = '',
       includeVersion = false,
       showLogo = false,
       showSubtitle = false,
       showTitleTrailing = false,
       scriptureQuote = '',
       scriptureCitation = '',
       scriptureSemanticsLabel = '',
       showScripture = false,
       showBuildStamp = false,
       showSensoryPalettes = false,
       showFontScaling = false,
       showCommunityDetails = false,
       aboutHeading = '',
       giphyUrl = 'https://giphy.com',
       giphyLinkLabel = 'giphy.com',
       supportHeading = '',
       supportCopy = '',
       showDiagnostics = false,
       showFeedbackEntry = false,
       feedbackLabel = 'Vote & Feedback',
       diagnosticsLabel = 'Diagnostics & Logs',
       closeLabel = 'Close',
       highContrastTitle = 'High Contrast Mode',
       highContrastSubtitle = 'Stark black & yellow palette for maximum visual clarity',
       palettesHeading = 'Sensory Theme Palettes:',
       paletteCleanLabel = '☀️ Clean Slate',
       paletteSageLabel = '🌿 Sage Botanical',
       paletteDarkLabel = '🌙 Dark',
       paletteContrastLabel = '👁️ High Contrast',
       fontScalingHeading = 'Sensory Font Scaling (Visual Ergonomics):',
       fontScalingSubtitle =
           'Adjust typography size to relieve visual crowding and reading fatigue:',
       buildStampHeading = 'This build',
       copyBuildInfoLabel = 'Copy build info',
       buildInfoCopiedMessage = 'Build info copied to clipboard',
       logoFallback = '♾️';

  final String communityName;
  final String? titleName;
  final String actionLabel;
  final String subtitle;
  final bool includeVersion;
  final bool showLogo;
  final bool showSubtitle;
  final bool showTitleTrailing;
  final String scriptureQuote;
  final String scriptureCitation;
  final String scriptureSemanticsLabel;
  final bool showScripture;
  final String? demoLabel;
  final bool showBuildStamp;
  final bool showSensoryPalettes;
  final bool showFontScaling;
  final bool showCommunityDetails;
  final String aboutHeading;
  final String aboutBody;
  final String giphyLine;
  final String giphyUrl;
  final String giphyLinkLabel;
  final String supportHeading;
  final String supportCopy;
  final bool showDiagnostics;
  final bool showFeedbackEntry;
  final String feedbackLabel;
  final String diagnosticsLabel;
  final String closeLabel;
  final String highContrastTitle;
  final String highContrastSubtitle;
  final String palettesHeading;
  final String paletteCleanLabel;
  final String paletteSageLabel;
  final String paletteDarkLabel;
  final String paletteContrastLabel;
  final String fontScalingHeading;
  final String fontScalingSubtitle;
  final String buildStampHeading;
  final String copyBuildInfoLabel;
  final String buildInfoCopiedMessage;
  final String logoFallback;

  String get resolvedTitleName => titleName ?? communityName;
}
