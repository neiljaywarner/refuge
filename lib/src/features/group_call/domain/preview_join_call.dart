import '../data/stream_video_config.dart';
import 'group_call_room.dart';

/// Calm copy when a preview build has no Stream client key (#876).
const previewJoinCallUnavailableMessage = "Video calls aren't configured yet";

/// Calm copy when join fails. Never includes SDK dumps or secret material.
const previewJoinCallFailureMessage = 'The call could not connect.';

/// Sensory-first defaults for a preview join. Microphone and camera stay off.
class const PreviewJoinRequest({
  final String callId = GroupCallRoom.defaultId,
  final bool startMuted = true,
  final bool startCameraOff = true,
  final String? previewLink,
}) {
  /// Always muted with the camera off, even if a caller asks otherwise.
  PreviewJoinRequest get withCalmDefaults => PreviewJoinRequest(
    callId: callId,
    startMuted: true,
    startCameraOff: true,
    previewLink: previewLink,
  );
}

/// Where the preview Join call entry may appear.
enum PreviewJoinCallSurface { hidden, unavailable, ready }

/// Strict gate: preview flag, signed-in member, and [StreamVideoConfig.isConfigured].
///
/// Production and default builds leave [previewEnabled] false, so the surface
/// stays [PreviewJoinCallSurface.hidden]. A preview build with a missing key
/// can show the calm unavailable copy. This helper never throws.
PreviewJoinCallSurface previewJoinCallSurface({
  required bool previewEnabled,
  required bool signedIn,
  required StreamVideoConfig config,
  bool hideWhenUnconfigured = false,
}) {
  if (!previewEnabled || !signedIn) return PreviewJoinCallSurface.hidden;
  if (!config.isConfigured) {
    return hideWhenUnconfigured
        ? PreviewJoinCallSurface.hidden
        : PreviewJoinCallSurface.unavailable;
  }
  return PreviewJoinCallSurface.ready;
}

/// Call name from a pasted preview link, a `?call=` address, or a short name.
///
/// Malformed percent-escapes fall back to the default room. This helper never
/// throws and never returns query tokens from the pasted address.
String previewCallIdFromLink(String raw) {
  try {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return GroupCallRoom.defaultId;
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.hasScheme || trimmed.contains('?'))) {
      return groupCallIdFromLocation(uri);
    }
    return GroupCallRoom.tryParse(trimmed)?.id ?? GroupCallRoom.defaultId;
  } on FormatException {
    return GroupCallRoom.defaultId;
  }
}
