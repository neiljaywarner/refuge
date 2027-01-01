import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'phone_install_copy.dart';
import 'phone_install_links.dart';

/// Calm member guide for the Android open beta, the pending stores, and the
/// website-on-your-home-screen steps (#737).
class PhoneInstallGuideView extends StatefulWidget {
  const PhoneInstallGuideView({
    super.key,
    required this.focus,
    this.copy = const PhoneInstallCopy(),
    this.links = const PhoneInstallLinkSet(),
  });

  final PhoneInstallFocus focus;
  final PhoneInstallCopy copy;
  final PhoneInstallLinkSet links;

  @override
  State<PhoneInstallGuideView> createState() => _PhoneInstallGuideViewState();
}

class _PhoneInstallGuideViewState extends State<PhoneInstallGuideView> {
  final _androidBetaKey = GlobalKey();
  final _playKey = GlobalKey();
  final _appStoreKey = GlobalKey();
  final _testFlightKey = GlobalKey();
  final _iosWebKey = GlobalKey();
  final _androidWebKey = GlobalKey();

  late final Set<String> _open = {
    widget.focus == PhoneInstallFocus.ios ? 'ios-web' : 'android-beta',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reveal(widget.focus == PhoneInstallFocus.ios ? _iosWebKey : _androidBetaKey);
    });
  }

  Future<void> _reveal(GlobalKey key) async {
    final target = key.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 250),
      alignment: 0.05,
    );
  }

  void _jump(String id, GlobalKey key) {
    setState(() => _open.add(id));
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(key));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final copy = widget.copy;
    final links = widget.links;
    return Scaffold(
      appBar: AppBar(title: Text(copy.appBarTitle)),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Summary(theme: theme, copy: copy),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _Jump(
                        key: const ValueKey('phone_install_jump_android'),
                        label: copy.jumpAndroidBeta,
                        onTap: () => _jump('android-beta', _androidBetaKey),
                      ),
                      _Jump(
                        key: const ValueKey('phone_install_jump_play'),
                        label: copy.jumpPlayStore,
                        onTap: () => _jump('play', _playKey),
                      ),
                      _Jump(
                        key: const ValueKey('phone_install_jump_app_store'),
                        label: copy.jumpAppStore,
                        onTap: () => _jump('app-store', _appStoreKey),
                      ),
                      _Jump(
                        key: const ValueKey('phone_install_jump_testflight'),
                        label: copy.jumpTestFlight,
                        onTap: () => _jump('testflight', _testFlightKey),
                      ),
                      _Jump(
                        key: const ValueKey('phone_install_jump_ios_web'),
                        label: copy.jumpIosWeb,
                        onTap: () => _jump('ios-web', _iosWebKey),
                      ),
                      _Jump(
                        key: const ValueKey('phone_install_jump_android_web'),
                        label: copy.jumpAndroidWeb,
                        onTap: () => _jump('android-web', _androidWebKey),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _Section(
                    key: _androidBetaKey,
                    sectionKey: const ValueKey('phone_install_android_beta'),
                    title: copy.androidBetaTitle,
                    status: copy.androidBetaStatus,
                    pending: false,
                    blurb: copy.androidBetaBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('android-beta'),
                    onToggle: () => _toggle('android-beta'),
                    leading: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('phone_install_open_beta_button'),
                              onPressed: () => openPhoneInstallLink(links.androidBeta),
                              icon: const Icon(Icons.android_rounded),
                              label: Text(copy.openAndroidBeta),
                            ),
                            IconButton(
                              key: const ValueKey('phone_install_beta_info'),
                              tooltip: copy.androidBetaInfoTooltip,
                              onPressed: () => _jump('android-beta', _androidBetaKey),
                              icon: const Icon(Icons.info_outline),
                            ),
                          ],
                        ),
                        TextButton(
                          key: const ValueKey('phone_install_beta_signup_button'),
                          onPressed: () => openPhoneInstallLink(links.androidBetaSignup),
                          child: Text(copy.androidBetaSignup),
                        ),
                      ],
                    ),
                    more: _AndroidBetaMore(copy: copy, links: links),
                  ),
                  _Section(
                    key: _playKey,
                    sectionKey: const ValueKey('phone_install_play_pending'),
                    title: copy.playStoreTitle,
                    status: copy.pendingStatus,
                    pending: true,
                    blurb: copy.playStoreBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('play'),
                    onToggle: () => _toggle('play'),
                    more: Text(copy.playStoreMore),
                  ),
                  _Section(
                    key: _appStoreKey,
                    sectionKey: const ValueKey('phone_install_app_store_pending'),
                    title: copy.appStoreTitle,
                    status: copy.pendingStatus,
                    pending: true,
                    blurb: copy.appStoreBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('app-store'),
                    onToggle: () => _toggle('app-store'),
                    more: Text(copy.appStoreMore),
                  ),
                  _Section(
                    key: _testFlightKey,
                    sectionKey: const ValueKey('phone_install_testflight_pending'),
                    title: copy.testFlightTitle,
                    status: copy.pendingStatus,
                    pending: true,
                    blurb: copy.testFlightBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('testflight'),
                    onToggle: () => _toggle('testflight'),
                    more: _TestFlightMore(copy: copy, links: links),
                  ),
                  _Section(
                    key: _iosWebKey,
                    sectionKey: const ValueKey('phone_install_ios_web'),
                    title: copy.iosWebTitle,
                    status: copy.iosWebStatus,
                    pending: false,
                    blurb: copy.iosWebBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('ios-web'),
                    onToggle: () => _toggle('ios-web'),
                    more: _IosWebMore(copy: copy, links: links),
                  ),
                  _Section(
                    key: _androidWebKey,
                    sectionKey: const ValueKey('phone_install_android_web'),
                    title: copy.androidWebTitle,
                    status: copy.androidWebStatus,
                    pending: false,
                    blurb: copy.androidWebBlurb,
                    hideDetails: copy.hideDetails,
                    moreAboutThis: copy.moreAboutThis,
                    expanded: _open.contains('android-web'),
                    onToggle: () => _toggle('android-web'),
                    more: _AndroidWebMore(copy: copy, links: links),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _toggle(String id) {
    setState(() {
      if (_open.contains(id)) {
        _open.remove(id);
      } else {
        _open.add(id);
      }
    });
  }
}

Future<void> openPhoneInstallLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.platformDefault);
  } catch (_) {
    // Widget tests and locked-down browsers have no handler.
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.theme, required this.copy});

  final ThemeData theme;
  final PhoneInstallCopy copy;

  @override
  Widget build(BuildContext context) {
    final primary = theme.colorScheme.primary;
    return Card(
      key: const ValueKey('phone_install_summary'),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: primary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(copy.summaryTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(copy.summaryBody, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
            const SizedBox(height: 8),
            Text(copy.summaryNote, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
          ],
        ),
      ),
    );
  }
}

class _Jump extends StatelessWidget {
  const _Jump({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(label: Text(label), onPressed: onTap);
}

class _Section extends StatelessWidget {
  const _Section({
    super.key,
    required this.sectionKey,
    required this.title,
    required this.status,
    required this.pending,
    required this.blurb,
    required this.hideDetails,
    required this.moreAboutThis,
    required this.expanded,
    required this.onToggle,
    required this.more,
    this.leading,
  });

  final Key sectionKey;
  final String title;
  final String status;
  final bool pending;
  final String blurb;
  final String hideDetails;
  final String moreAboutThis;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget more;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Card(
      key: sectionKey,
      elevation: 0,
      margin: const EdgeInsets.only(top: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: pending
                        ? theme.colorScheme.surfaceContainerHighest
                        : primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: pending ? theme.colorScheme.onSurfaceVariant : primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(blurb, style: theme.textTheme.bodyMedium?.copyWith(height: 1.35)),
            if (leading != null) ...[const SizedBox(height: 10), leading!],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onToggle,
                child: Text(expanded ? hideDetails : moreAboutThis),
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.bodyMedium!.copyWith(height: 1.4),
                  child: more,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AndroidBetaMore extends StatelessWidget {
  const _AndroidBetaMore({required this.copy, required this.links});

  final PhoneInstallCopy copy;
  final PhoneInstallLinkSet links;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        copy.androidBetaEmailExplanation,
        key: const ValueKey('phone_install_google_email_explanation'),
      ),
      const SizedBox(height: 8),
      Text(copy.androidBetaNoAppsYet),
      const SizedBox(height: 8),
      Text(copy.androidBetaStep1),
      const SizedBox(height: 6),
      Text(copy.androidBetaStep2),
      const SizedBox(height: 6),
      Text(copy.androidBetaStep3),
      const SizedBox(height: 6),
      Text(copy.androidBetaStep4),
      const SizedBox(height: 6),
      Text(copy.androidBetaStep5),
      const SizedBox(height: 6),
      Text(copy.androidBetaStep6),
      const SizedBox(height: 6),
      Text(copy.androidBetaFallback),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          _DocLink(label: copy.googleInstallStepsLabel, url: links.googleInstallUnknownApps),
          _DocLink(label: copy.firebaseTesterStepsLabel, url: links.firebaseTesterHelp),
          _DocLink(label: copy.phoneBlocksInstallLabel, url: links.firebaseUnknownApps),
          _DocLink(label: copy.playProtectLabel, url: links.playProtect),
        ],
      ),
    ],
  );
}

class _TestFlightMore extends StatelessWidget {
  const _TestFlightMore({required this.copy, required this.links});

  final PhoneInstallCopy copy;
  final PhoneInstallLinkSet links;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(copy.testFlightMore),
      const SizedBox(height: 8),
      _DocLink(label: copy.appleTestFlightLabel, url: links.appleTestFlight),
    ],
  );
}

class _IosWebMore extends StatelessWidget {
  const _IosWebMore({required this.copy, required this.links});

  final PhoneInstallCopy copy;
  final PhoneInstallLinkSet links;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(copy.iosWebSafariNote),
      const SizedBox(height: 6),
      Text(copy.iosWebStep1),
      const SizedBox(height: 6),
      Text(copy.iosWebStep2),
      const SizedBox(height: 6),
      Text(copy.iosWebStep3),
      const SizedBox(height: 6),
      Text(copy.iosWebStep4),
      const SizedBox(height: 6),
      Text(copy.iosWebStep5),
      const SizedBox(height: 6),
      Text(copy.iosWebGifNote),
      const SizedBox(height: 8),
      _DocLink(label: copy.appleHomeScreenLabel, url: links.appleWebApp),
      _DocLink(label: copy.openWebAppLabel, url: links.webApp),
    ],
  );
}

class _AndroidWebMore extends StatelessWidget {
  const _AndroidWebMore({required this.copy, required this.links});

  final PhoneInstallCopy copy;
  final PhoneInstallLinkSet links;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        copy.androidWebTestingNote,
        key: const ValueKey('phone_install_android_web_testing_note'),
      ),
      const SizedBox(height: 6),
      Text(copy.androidWebStep1),
      const SizedBox(height: 6),
      Text(copy.androidWebStep2),
      const SizedBox(height: 6),
      Text(copy.androidWebStep3),
      const SizedBox(height: 6),
      Text(copy.androidWebStep4),
      const SizedBox(height: 8),
      _DocLink(label: copy.chromeInstallStepsLabel, url: links.chromeWebApp),
      _DocLink(label: copy.openWebAppLabel, url: links.webApp),
    ],
  );
}

class _DocLink extends StatelessWidget {
  const _DocLink({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => openPhoneInstallLink(url), child: Text(label));
}
