import 'package:flutter/material.dart';
import 'package:refuge_about_ui/refuge_about_ui.dart' as about_ui;
import 'package:refuge_about_ui/refuge_about_ui.dart' show AppVersionLabel;

import '../../../core/build/build_identity.dart';
import '../../../core/theme/belong_text_styles.dart';

export 'package:refuge_about_ui/refuge_about_ui.dart'
    show AboutDialogTitle, AppVersionLabel, loadPackageVersion;

/// Maps the app [BuildIdentity] onto the reusable About stamp identity.
about_ui.AboutBuildIdentity aboutBuildIdentityFrom(BuildIdentity identity) =>
    about_ui.AboutBuildIdentity(
      gitCommitSha: identity.gitCommitSha,
      buildTimeMs: identity.buildTimeMs,
      releaseTag: identity.releaseTag,
      commitUrlPrefix: gitCommitUrlPrefix,
    );

/// Copies Belong text roles into the About package theme extension.
about_ui.AboutTextStyles aboutTextStylesFrom(BuildContext context) => about_ui.AboutTextStyles(
  title: BelongTextStyles.of(context).title,
  body: BelongTextStyles.of(context).body,
  caption: BelongTextStyles.of(context).caption,
  emphasis: BelongTextStyles.of(context).emphasis,
);

/// Calm, literal build identity under the scripture quote.
class AboutBuildStamp extends StatelessWidget {
  const AboutBuildStamp({super.key, required this.identity, required this.version});

  final BuildIdentity identity;
  final Future<AppVersionLabel> version;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(extensions: [...theme.extensions.values, aboutTextStylesFrom(context)]),
      child: about_ui.AboutBuildStamp(identity: aboutBuildIdentityFrom(identity), version: version),
    );
  }
}
