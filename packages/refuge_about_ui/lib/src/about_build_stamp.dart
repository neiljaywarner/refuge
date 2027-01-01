import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';

import 'about_models.dart';

/// Dialog title. Omits the version until [version] completes, and omits it
/// entirely when the package version is unknown.
class AboutDialogTitle extends StatelessWidget {
  const AboutDialogTitle({
    super.key,
    required this.version,
    required this.primaryColor,
    required this.isContrast,
    this.communityName = 'Belong on the Spectrum',
    this.includeVersion = true,
  });

  final Future<AppVersionLabel> version;
  final Color primaryColor;
  final bool isContrast;
  final String communityName;

  /// When false, the title is only [communityName]. Used by compact tenants so
  /// a placeholder package version is not shown.
  final bool includeVersion;

  @override
  Widget build(BuildContext context) => FutureBuilder<AppVersionLabel>(
    future: version,
    builder: (context, snapshot) {
      final suffix = includeVersion && snapshot.connectionState == ConnectionState.done
          ? snapshot.data?.titleSuffix
          : null;
      final title = suffix == null ? communityName : '$communityName ($suffix)';
      final titleStyle = AboutTextStyles.of(context).title
          .copyWith(color: isContrast ? const Color(0xFFFFEB3B) : primaryColor);
      return Text(title, key: const Key('about_dialog_title'), style: titleStyle);
    },
  );
}

/// Calm, literal build identity under the scripture quote.
class AboutBuildStamp extends StatelessWidget {
  const AboutBuildStamp({
    super.key,
    required this.identity,
    required this.version,
    this.heading = 'This build',
    this.copyLabel = 'Copy build info',
    this.copiedMessage = 'Build info copied to clipboard',
  });

  final AboutBuildIdentity identity;
  final Future<AppVersionLabel> version;
  final String heading;
  final String copyLabel;
  final String copiedMessage;

  @override
  Widget build(BuildContext context) => FutureBuilder<AppVersionLabel>(
    future: version,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return SizedBox(
          key: const Key('about_build_stamp'),
          width: double.infinity,
          child: Text(heading, style: AboutTextStyles.of(context).emphasis),
        );
      }
      final label = snapshot.data ?? AppVersionLabel.unknown;
      return _BuildStampBody(
        identity: identity,
        version: label,
        heading: heading,
        copyLabel: copyLabel,
        copiedMessage: copiedMessage,
      );
    },
  );
}

class _BuildStampBody extends StatelessWidget {
  const _BuildStampBody({
    required this.identity,
    required this.version,
    required this.heading,
    required this.copyLabel,
    required this.copiedMessage,
  });

  final AboutBuildIdentity identity;
  final AppVersionLabel version;
  final String heading;
  final String copyLabel;
  final String copiedMessage;

  @override
  Widget build(BuildContext context) {
    final styles = AboutTextStyles.of(context);
    final release = identity.releaseTagOrNull;
    final commitUrl = identity.commitUrl;
    final source = identity.sourceLabel;
    return Column(
      key: const Key('about_build_stamp'),
      crossAxisAlignment: .start,
      children: [
        Text(heading, style: styles.emphasis),
        const Gap(4),
        Text(
          'Version: ${version.versionLine}',
          key: const Key('about_build_version'),
          style: styles.caption,
        ),
        SelectableText(
          'Git commit: ${identity.commitLabel}',
          key: const Key('about_build_commit'),
          style: styles.caption,
        ),
        Text(
          'Build time: ${identity.buildTimeLine}',
          key: const Key('about_build_time'),
          style: styles.caption,
        ),
        if (release != null)
          Text('Release: $release', key: const Key('about_build_release'), style: styles.caption),
        if (commitUrl != null)
          SelectableText(
            commitUrl,
            key: const Key('about_build_commit_url'),
            style: styles.caption,
          ),
        if (source != null)
          Text('Source: $source', key: const Key('about_build_source'), style: styles.caption),
        const Gap(6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('about_copy_build_info_button'),
            style: TextButton.styleFrom(
              padding: .zero,
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => _copyBuildInfo(
              context,
              identity: identity,
              version: version,
              copiedMessage: copiedMessage,
            ),
            icon: const Icon(Icons.copy_outlined, size: 16),
            label: Text(copyLabel, style: const TextStyle(fontSize: 12)),
          ),
        ),
      ],
    );
  }
}

Future<void> _copyBuildInfo(
  BuildContext context, {
  required AboutBuildIdentity identity,
  required AppVersionLabel version,
  required String copiedMessage,
}) async {
  final text = identity.supportClipboardBlock(versionLine: version.versionLine);
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(copiedMessage)));
}
