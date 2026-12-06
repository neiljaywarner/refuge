import '../../../core/config/app_flavor.dart';
import 'stream_video_preview_config.dart';

/// Belong QA beta on refugesite (feature parity target for prod).
///
/// Firebase still exposes `qa-belongonthespectrum.web.app` via [AppFlavor.qa].
/// Operators may also deploy the same `qa` flavor to [belongQaRefugesiteHost].
const belongQaRefugesiteHost = 'belong-qa.refugesite.com';

/// Deploy / launcher label for the QA channel (not a dart-define).
const belongBetaChannelLabel = 'belong-beta';

/// HTTPS path for the Supabase-style mint used by group video preview.
///
/// No API secrets are embedded. Runtime still prefers an explicit
/// `STREAM_TOKEN_ENDPOINT` dart-define when the build supplies one.
Uri belongQaStreamTokenMintUri() =>
    Uri.https(belongQaRefugesiteHost, '/functions/v1/mint-stream-call-token');

/// Guest invite and lobby links should use the page the member actually opened.
Uri belongStreamGroupCallShareOrigin({
  required AppFlavor flavor,
  Uri? pageLocation,
}) {
  final host = pageLocation?.host.trim().toLowerCase() ?? '';
  if (host == belongQaRefugesiteHost) {
    return Uri.https(belongQaRefugesiteHost, '/');
  }
  return Uri.parse(flavor.websiteUrl);
}

/// Resolve the mint URL for this flavor without adding a second Stream client.
///
/// Compile-time [streamTokenEndpoint] wins. For [AppFlavor.qa] only, the
/// belong-beta host default applies when no endpoint was baked into the binary.
Uri? effectiveStreamTokenEndpoint({required AppFlavor flavor}) {
  final compiled = streamTokenEndpoint;
  if (compiled != null) return compiled;
  if (flavor == AppFlavor.qa) return belongQaStreamTokenMintUri();
  return null;
}

/// True when preview is compiled on and a mint URL exists for this flavor.
bool belongStreamVideoReadyForFlavor({
  required AppFlavor flavor,
  required bool compileTimePreview,
}) =>
    compileTimePreview && effectiveStreamTokenEndpoint(flavor: flavor) != null;
