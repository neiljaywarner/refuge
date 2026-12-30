import 'package:firebase_ui_localizations/firebase_ui_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'constants/app_theme.dart';
import 'core/config/app_flavor.dart';
import 'core/presentation/system_insets.dart';
import 'features/auth/presentation/auth_gate.dart';
import 'features/branding/domain/community_brand_config.dart';
import 'features/branding/presentation/bema_theme.dart';
import 'features/group_call/data/stream_video_preview_config.dart';
import 'features/group_call/domain/guest_invite.dart';
import 'features/messages/presentation/direct_message_arrival_banner.dart';
import 'features/reflections/data/post_repository.dart';
import 'features/sensory_themes/domain/sensory_font_scale.dart';
import 'features/sensory_themes/domain/system_text_scaler.dart';
import 'features/sensory_themes/domain/sensory_mode.dart';
import 'features/sensory_themes/presentation/sensory_theme_controller.dart';
import 'home_screen.dart';

/// Root application widget wrapping Refuge in a Riverpod ProviderScope.
class RefugeApp extends StatefulWidget {
  final PostRepository repository;
  final List<Override>? overrides;
  final Widget? homeOverride;
  final SensoryMode initialTheme;
  final bool enforceSignIn;

  const RefugeApp({
    super.key,
    required this.repository,
    this.overrides,
    this.homeOverride,
    this.initialTheme = SensoryMode.sage,
    this.enforceSignIn = false,
  });

  @override
  State<RefugeApp> createState() => _RefugeAppState();
}

/// Backward-compatible alias for SanctuaryApp.
typedef SanctuaryApp = RefugeApp;

class _RefugeAppState extends State<RefugeApp> with WidgetsBindingObserver {
  late final ThemeNotifier _themeNotifier = ThemeNotifier()..setMode(widget.initialTheme);
  final GuestInviteSignals _inviteSignals = GuestInviteSignals();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (streamVideoPreviewEnabled) {
      _inviteSignals.present(
        guestInviteUriFromLaunch(
          platformRoute: WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          page: Uri.base,
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inviteSignals.dispose();
    _themeNotifier.dispose();
    super.dispose();
  }

  /// A preview invite is handled here, before MaterialApp turns the URL into
  /// a missing named route. Other routes are left alone. Production builds
  /// leave [streamVideoPreviewEnabled] false, so this returns false.
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    if (!streamVideoPreviewEnabled) return Future<bool>.value(false);
    final uri = routeInformation.uri;
    if (guestInviteFromLocation(uri) == null) return Future<bool>.value(false);
    _inviteSignals.present(uri);
    return Future<bool>.value(true);
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      postRepositoryProvider.overrideWithValue(widget.repository),
      if (widget.initialTheme != SensoryMode.sage)
        sensoryThemeModeProvider.overrideWith((ref) => SensoryThemeNotifier(widget.initialTheme)),
      ...?widget.overrides,
    ],
    child: ListenableBuilder(
      listenable: _themeNotifier,
      builder: (context, _) => _RefugeAppContent(
        repository: widget.repository,
        themeNotifier: _themeNotifier,
        homeOverride: widget.homeOverride,
        enforceSignIn: widget.enforceSignIn,
        inviteSignals: _inviteSignals,
      ),
    ),
  );
}

class _RefugeAppContent extends ConsumerWidget {
  final PostRepository repository;
  final ThemeNotifier themeNotifier;
  final Widget? homeOverride;
  final bool enforceSignIn;
  final GuestInviteSignals inviteSignals;

  const _RefugeAppContent({
    required this.repository,
    required this.themeNotifier,
    this.homeOverride,
    required this.enforceSignIn,
    required this.inviteSignals,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    return MaterialApp(
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      title: kIsBemaBrand
          ? 'BEMA Discussion Group'
          : (flavor.isProduction ? flavor.launcherTitle : AppFlavor.productionMarketingName),
      theme: kIsBemaBrand ? bemaDiscussionTheme() : SensoryThemeData.getTheme(themeNotifier.mode),
      builder: (context, child) {
        final riverpodFontScale = ref.watch(sensoryFontScaleProvider);
        final activeScale = themeNotifier.fontScale != SensoryFontScale.standard
            ? themeNotifier.fontScale
            : riverpodFontScale;
        final media = SystemInsets.repairPadding(MediaQuery.of(context));
        // Keep the operating-system Font size and multiply the in-app sensory
        // preset. Replacing the scaler with the preset alone clamped system
        // text back to 1.0 whenever the member had not picked a preset (#927).
        final repaired = media.copyWith(
          textScaler: composeSystemAndSensoryScaler(
            system: media.textScaler,
            sensoryFactor: activeScale.scaleFactor,
          ),
        );
        final theme = Theme.of(context);
        return MediaQuery(
          data: repaired,
          child: Theme(
            data: theme.copyWith(
              dialogTheme: theme.dialogTheme.copyWith(
                insetPadding: SystemInsets.dialogInsetPadding(repaired),
              ),
            ),
            child: DirectMessageArrivalHost(child: child!),
          ),
        );
      },
      localizationsDelegates: [
        FirebaseUILocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home:
          homeOverride ??
          (enforceSignIn
              ? AuthGate(
                  repository: repository,
                  themeNotifier: themeNotifier,
                  inviteSignals: inviteSignals,
                )
              : RefugeHomeScreen(repository: repository, themeNotifier: themeNotifier)),
    );
  }
}
