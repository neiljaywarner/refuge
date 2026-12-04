import '../domain/mux_playback_id.dart';
import '../domain/mux_upload_intent.dart';
import 'mux_qa_config.dart';

/// Resolves upload intents to playback ids without embedding secrets.
abstract interface class MuxVideoService {
  Future<MuxPlaybackId> playbackFor(MuxUploadIntent intent);
}

/// QA-safe default: placeholder playback only, no Mux HTTP.
class PlaceholderMuxVideoService implements MuxVideoService {
  const PlaceholderMuxVideoService();

  @override
  Future<MuxPlaybackId> playbackFor(MuxUploadIntent intent) async =>
      MuxPlaybackId.belongBetaPlaceholder;
}

/// Delegates to [live] only when [muxApiCallsAllowed] is true.
class EnvironmentGatedMuxVideoService implements MuxVideoService {
  EnvironmentGatedMuxVideoService({
    required this.environment,
    required this.live,
    this.placeholder = const PlaceholderMuxVideoService(),
  });

  final Map<String, String> environment;
  final MuxVideoService live;
  final MuxVideoService placeholder;

  @override
  Future<MuxPlaybackId> playbackFor(MuxUploadIntent intent) {
    if (!muxApiCallsAllowed(environment)) {
      return placeholder.playbackFor(intent);
    }
    return live.playbackFor(intent);
  }
}
