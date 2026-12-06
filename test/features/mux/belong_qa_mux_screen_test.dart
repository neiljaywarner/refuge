// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/mux/data/mux_qa_config.dart';
import 'package:refuge4serverpod/src/features/mux/data/mux_video_service.dart';
import 'package:refuge4serverpod/src/features/mux/domain/mux_playback_id.dart';
import 'package:refuge4serverpod/src/features/mux/presentation/belong_qa_mux_screen.dart';

void main() {
  testWidgets('shows belong-beta video placeholder without calling Mux', (tester) async {
    var liveCalls = 0;
    final gated = EnvironmentGatedMuxVideoService(
      environment: const {},
      live: _CountingMuxService(onCall: () => liveCalls++),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BelongQaMuxScreen(
          playbackId: MuxPlaybackId.belongBetaPlaceholder,
          videoService: gated,
        ),
      ),
    );

    expect(find.byKey(const Key('belong_qa_mux_screen')), findsOneWidget);
    expect(find.byKey(const Key('belong_beta_channel_label')), findsOneWidget);
    expect(find.text(BelongQaMuxTargets.channelLabel), findsOneWidget);
    expect(find.text(BelongQaMuxTargets.hostingUrl), findsOneWidget);
    expect(find.byKey(const Key('belong_beta_video_placeholder')), findsOneWidget);
    expect(find.text('belong-beta video placeholder'), findsOneWidget);
    expect(find.byKey(const Key('mux_playback_id_label')), findsOneWidget);
    expect(find.text(MuxPlaybackId.belongBetaPlaceholder.value), findsOneWidget);
    expect(liveCalls, 0);
  });

  testWidgets('keeps the playback id readable on a short window', (tester) async {
    tester.view.physicalSize = const Size(640, 240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: BelongQaMuxScreen()));

    final playbackId = find.byKey(const Key('mux_playback_id_label'));
    await tester.scrollUntilVisible(playbackId, 40);
    expect(playbackId, findsOneWidget);
    expect(find.text(MuxPlaybackId.belongBetaPlaceholder.value), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _CountingMuxService implements MuxVideoService {
  _CountingMuxService({required this.onCall});

  final VoidCallback onCall;

  @override
  Future<MuxPlaybackId> playbackFor(_) async {
    onCall();
    return const MuxPlaybackId('live-should-not-run');
  }
}
