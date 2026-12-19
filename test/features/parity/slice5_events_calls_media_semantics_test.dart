import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_this_week_card.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/events/presentation/actually_autistic_events_view.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_video_config.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/group_call_room.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/stream_call_credentials.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/group_call_lobby.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/group_call_preview_banner.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/preview_join_call_entry.dart';
import 'package:refuge4serverpod/src/features/memes/presentation/meme_gallery_modal.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_composer.dart';

const _dummyKey = 'test-key';
const _dummySecret = 'test-secret';

StreamVideoConfig get _configured => StreamVideoConfig.fromMap({
  StreamVideoConfig.apiKeyName: _dummyKey,
  StreamVideoConfig.apiSecretName: _dummySecret,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('events view exposes cards, detail, and local RSVP identifiers', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: ActuallyAutisticEventsView()));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('actually_autistic_events_view'), findsOneWidget);
    expect(find.bySemanticsIdentifier('events_coming_soon_banner'), findsOneWidget);
    expect(find.bySemanticsIdentifier('event_card_event-weekly-online'), findsOneWidget);
    expect(find.bySemanticsIdentifier('event_rsvp_event-weekly-online'), findsOneWidget);
    expect(find.byTooltip('RSVP on this device'), findsWidgets);

    await tester.tap(find.bySemanticsIdentifier('event_open_event-weekly-online'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('event_detail_event-weekly-online'), findsOneWidget);
    expect(find.text('Quiet room available'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('event_rsvp_event-weekly-online'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel RSVP'), findsWidgets);

    await tester.tap(find.bySemanticsIdentifier('event_rsvp_event-weekly-online'));
    await tester.pumpAndSettle();
    expect(find.text('RSVP'), findsWidgets);

    await tester.tap(find.bySemanticsIdentifier('event_detail_back_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('event_card_event-weekly-online'), findsOneWidget);
  });

  testWidgets('bema this week card exposes join and source-link identifiers', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var joined = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BemaThisWeekCard(
            study: currentBemaWeeklyStudy,
            primaryColor: const Color(0xFF1B4332),
            isContrast: false,
            onJoinCall: () => joined = true,
            onOpenDiscussion: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('bema_this_week_card'), findsOneWidget);
    expect(find.bySemanticsIdentifier('bema_weekly_join_call'), findsOneWidget);
    expect(find.byTooltip('Join the weekly call'), findsOneWidget);
    expect(find.bySemanticsIdentifier('bema_card_show_notes'), findsOneWidget);
    expect(find.byTooltip('Show notes'), findsOneWidget);
    expect(joined, isFalse);
  });

  testWidgets('group call preview entry, sheet cancel, and lobby back stay pre-join', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var joined = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            onJoin: (_) async => joined = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('preview_join_call_button'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('preview_join_call_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('preview_join_call_sheet'), findsOneWidget);
    expect(find.bySemanticsIdentifier('preview_join_call_muted_status'), findsOneWidget);
    expect(find.bySemanticsIdentifier('preview_join_call_camera_status'), findsOneWidget);
    expect(find.bySemanticsIdentifier('preview_join_call_cancel_button'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('preview_join_call_cancel_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('preview_join_call_sheet'), findsNothing);
    expect(joined, isFalse);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GroupCallPreviewBanner(initialCallId: 'monthly', displayName: 'Fellow Member'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_join_button'), findsOneWidget);
    expect(find.byTooltip('Join call'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: GroupCallLobbyPage(
          displayName: 'Fellow Member',
          initialCallId: 'monthly',
          tokenClientFactory: () => null,
          onReady: (
            context, {
            required GroupCallRoom room,
            required StreamCallCredentials credentials,
            required String displayName,
            required tokenClient,
          }) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_lobby'), findsOneWidget);
    expect(find.bySemanticsIdentifier('group_call_lobby_back_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('group_call_confirm_join_button'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.bySemanticsIdentifier('group_call_leave_button'), findsNothing);
  });

  testWidgets('composer media attach exposes identifiers and unsupported URL feedback', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionComposer(
              selectedSpace: 'general_chat',
              primaryColor: const Color(0xFF1B4332),
              isContrast: false,
              onSubmit: ({
                required content,
                required toneTag,
                specialInterestTag,
                imageUrl,
              }) async => PostPublishStatus.confirmed,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('composer_add_meme_button'), findsOneWidget);
    expect(find.byTooltip('Add Meme / GIF'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('composer_add_meme_button'));
    await tester.pumpAndSettle();
    expect(find.text('Attach media'), findsOneWidget);
    expect(find.bySemanticsIdentifier('meme_gallery_close_button'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('attach_media_more'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('attach_media_photo'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('attach_media_photo'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('meme_upload_camera_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('meme_upload_gallery_button'), findsOneWidget);
    expect(find.byTooltip('Use Camera'), findsOneWidget);
    expect(find.byTooltip('Choose Photo'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('attach_media_link'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('meme_url_input'), findsOneWidget);
    await tester.enterText(find.bySemanticsIdentifier('meme_url_input'), 'javascript:alert(1)');
    await tester.tap(find.bySemanticsIdentifier('attach_custom_meme_button'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('attach_media_unsupported_url'), findsOneWidget);
    expect(find.textContaining('not a supported media URL'), findsWidgets);
    expect(find.textContaining('URL will still be attached'), findsNothing);

    await tester.tap(find.byKey(const Key('preset_elijah')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('attach_media_unsupported_url'), findsNothing);

    await tester.tap(find.bySemanticsIdentifier('meme_gallery_close_button'));
    await tester.pumpAndSettle();
    expect(find.text('Attach media'), findsNothing);
  });

  testWidgets('meme gallery modal can open from helper without attaching', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMemeGalleryModal(context, onSelectedMeme: (_) {}),
                child: const Text('Open Gallery'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Gallery'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('attach_media_more'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('meme_gallery_close_button'));
    await tester.pumpAndSettle();
    expect(find.text('Attach media'), findsNothing);
  });
}
