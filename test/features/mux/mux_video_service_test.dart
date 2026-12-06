import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/mux/data/mux_qa_config.dart';
import 'package:refuge4serverpod/src/features/mux/data/mux_video_service.dart';
import 'package:refuge4serverpod/src/features/mux/domain/mux_playback_id.dart';
import 'package:refuge4serverpod/src/features/mux/domain/mux_upload_intent.dart';

void main() {
  const intent = MuxUploadIntent(
    localPath: '/tmp/calm-intro.mp4',
    title: 'Intro',
  );

  test('muxApiCallsAllowed is false without env tokens', () {
    expect(muxApiCallsAllowed(const {}), isFalse);
    expect(muxApiCallsAllowed({'MUX_TOKEN_ID': 'id-only'}), isFalse);
  });

  test('muxApiCallsAllowed is true when both env tokens are set', () {
    expect(
      muxApiCallsAllowed({
        'MUX_TOKEN_ID': 'test-id',
        'MUX_TOKEN_SECRET': 'test-secret',
      }),
      isTrue,
    );
  });

  test('placeholder service returns belong-beta placeholder id', () async {
    const service = PlaceholderMuxVideoService();
    final id = await service.playbackFor(intent);
    expect(id, MuxPlaybackId.belongBetaPlaceholder);
    expect(id.isPlaceholder, isTrue);
  });

  test('gated service skips live when tokens are missing', () async {
    var liveCalls = 0;
    final gated = EnvironmentGatedMuxVideoService(
      environment: const {},
      live: _StubLive(onCall: () => liveCalls++),
    );
    final id = await gated.playbackFor(intent);
    expect(liveCalls, 0);
    expect(id, MuxPlaybackId.belongBetaPlaceholder);
  });
}

class _StubLive implements MuxVideoService {
  _StubLive({required this.onCall});

  final void Function() onCall;

  @override
  Future<MuxPlaybackId> playbackFor(MuxUploadIntent intent) async {
    onCall();
    return const MuxPlaybackId('mux-live');
  }
}
