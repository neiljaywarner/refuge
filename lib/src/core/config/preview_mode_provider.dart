import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../features/branding/presentation/brand_config_provider.dart';
import '../firebase/organizer_remote_config_service.dart';
import 'preview_mode_override.dart';

export 'preview_mode_override.dart';

/// StateNotifier that manages the single master **Preview Mode** flag.
///
/// Priority:
/// 1. Local explicit user toggle override (if set).
/// 2. Remote Config default (`organizer_preview_mode_enabled`).
/// 3. False (safe default: experimental features hidden).
class PreviewModeNotifier extends StateNotifier<bool> {
  PreviewModeNotifier(super.initial);

  void toggle() => state = !state;
  void setEnabled(bool value) => state = value;
}

/// Single master provider for checking whether experimental preview features
/// should be displayed across the app.
///
/// BEMA hides the profile switch that would turn this off, so the effective
/// flag stays false even if Remote Config or a stored override is on.
final previewFeaturesEnabledProvider = StateNotifierProvider<PreviewModeNotifier, bool>((ref) {
  final brand = ref.watch(communityBrandConfigProvider);
  if (brand.isBema) return PreviewModeNotifier(false);
  final remoteConfig = ref.watch(organizerRemoteConfigProvider);
  final userOverride = ref.watch(previewModeUserOverrideProvider);
  final effective = userOverride ?? remoteConfig.previewModeEnabled;
  return PreviewModeNotifier(effective);
});
