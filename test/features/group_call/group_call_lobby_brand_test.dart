import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_token_client.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/group_call_room.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/stream_call_credentials.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/group_call_lobby.dart';

Future<void> _pumpLobby(WidgetTester tester, {CommunityBrandConfig? brand}) {
  final page = GroupCallLobbyPage(
    displayName: 'Fellow Member',
    initialCallId: 'weekly',
    tokenClientFactory: () => null,
    onReady: (
      BuildContext context, {
      required GroupCallRoom room,
      required StreamCallCredentials credentials,
      required String displayName,
      required GroupCallTokenSource tokenClient,
    }) async {},
  );
  final home = MaterialApp(home: page);
  return tester.pumpWidget(
    brand == null
        ? home
        : ProviderScope(
            overrides: [communityBrandConfigProvider.overrideWithValue(brand)],
            child: home,
          ),
  );
}

void main() {
  testWidgets('belong keeps the group call lobby when no brand scope is present', (tester) async {
    await _pumpLobby(tester);

    expect(find.text('Group call'), findsOneWidget);
    expect(find.text('Join call'), findsOneWidget);
    expect(find.byKey(const Key('group_call_name_field')), findsOneWidget);
    expect(find.text('Create guest link'), findsOneWidget);
    expect(find.text('Weekly call'), findsNothing);
    expect(find.byKey(const Key('bema_call_host_options')), findsNothing);
  });

  testWidgets('bema uses the weekly call title and tucks host tools away', (tester) async {
    await _pumpLobby(tester, brand: const CommunityBrandConfig.bema());

    expect(find.text('Weekly call'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.byKey(const Key('bema_call_welcome')), findsOneWidget);
    expect(find.byKey(const Key('group_call_name_field')), findsNothing);
    expect(find.text('Create guest link'), findsNothing);
    expect(find.byKey(const Key('bema_call_host_options')), findsOneWidget);

    await tester.tap(find.text('Host options'));
    await tester.pumpAndSettle();
    expect(find.text('Create guest link'), findsOneWidget);
  });
}
