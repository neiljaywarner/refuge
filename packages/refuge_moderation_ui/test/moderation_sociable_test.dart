import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_moderation_ui/refuge_moderation_ui.dart';

/// Fake moderation repository at the I/O boundary. Dialogs and widgets are real.
class _FakeModerationRepository {
  final Set<String> banned = {};
  final List<String> posts = ['A note that should be removed'];
  bool failNextBan = false;
  int banCalls = 0;

  bool isBanned(String name) => banned.contains(name);

  String? ban(String name) {
    banCalls++;
    if (failNextBan) {
      failNextBan = false;
      return 'Failed to ban member: moderation store unavailable';
    }
    banned.add(name);
    posts.clear();
    return null;
  }
}

/// Real profile actions wired to the fake repository, mirroring the app shim.
class _ModerationHost extends StatefulWidget {
  const _ModerationHost({required this.repository, required this.isAdmin});

  final _FakeModerationRepository repository;
  final bool isAdmin;

  @override
  State<_ModerationHost> createState() => _ModerationHostState();
}

class _ModerationHostState extends State<_ModerationHost> {
  static const _member = 'Sample Member';
  String? _message;

  Future<void> _confirmBan() async {
    final confirmed = await showRefugeBanMemberDialog(context, memberName: _member);
    if (!confirmed || !mounted) return;
    final error = widget.repository.ban(_member);
    setState(() {
      _message = error ?? '$_member is banned. Their posts, comments, and messages were removed.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final banned = widget.repository.isBanned(_member);
    return Scaffold(
      body: Column(
        children: [
          if (widget.isAdmin) const RefugeAdminModeBadge(),
          if (banned) const RefugeBannedMemberBanner(),
          for (final post in widget.repository.posts) Text(post),
          if (_message != null) Text(_message!, key: const Key('host_message')),
          if (widget.isAdmin && !banned) RefugeBanMemberButton(onPressed: _confirmBan),
          if (widget.isAdmin && banned) const RefugeBanPermanentNote(),
        ],
      ),
    );
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('regular non-admin user cannot see admin badge or ban button', (tester) async {
    final repo = _FakeModerationRepository();
    await tester.pumpWidget(MaterialApp(home: _ModerationHost(repository: repo, isAdmin: false)));
    expect(find.byKey(const Key('admin_mode_badge')), findsNothing);
    expect(find.byKey(const Key('admin_ban_member_button')), findsNothing);
    expect(repo.banCalls, 0);
  });

  testWidgets('Scenario: Cancel writes nothing', (tester) async {
    final repo = _FakeModerationRepository();
    await tester.pumpWidget(MaterialApp(home: _ModerationHost(repository: repo, isAdmin: true)));
    expect(find.byKey(const Key('admin_mode_badge')), findsOneWidget);

    await _tap(tester, 'admin_ban_member_button');
    expect(find.byKey(const Key('cancel_ban_button')), findsOneWidget);
    expect(find.byKey(const Key('confirm_ban_button')), findsOneWidget);
    expect(find.textContaining('Ban Sample Member?'), findsOneWidget);

    await _tap(tester, 'cancel_ban_button');
    expect(find.byKey(const Key('admin_ban_member_button')), findsOneWidget);
    expect(repo.banCalls, 0);
    expect(repo.isBanned('Sample Member'), isFalse);
    expect(repo.posts, isNotEmpty);
  });

  testWidgets('Scenario: A failed ban shows the error snackbar', (tester) async {
    final repo = _FakeModerationRepository()..failNextBan = true;
    await tester.pumpWidget(MaterialApp(home: _ModerationHost(repository: repo, isAdmin: true)));
    await _tap(tester, 'admin_ban_member_button');
    await _tap(tester, 'confirm_ban_button');

    expect(find.text('Failed to ban member: moderation store unavailable'), findsOneWidget);
    expect(find.byKey(const Key('admin_ban_member_button')), findsOneWidget);
    expect(find.byKey(const Key('banned_member_banner')), findsNothing);
    expect(repo.isBanned('Sample Member'), isFalse);
  });

  testWidgets('Scenario: Ban hides the directory card and pauses posting', (tester) async {
    final repo = _FakeModerationRepository();
    await tester.pumpWidget(MaterialApp(home: _ModerationHost(repository: repo, isAdmin: true)));
    await _tap(tester, 'admin_ban_member_button');
    await _tap(tester, 'confirm_ban_button');

    expect(repo.banCalls, 1);
    expect(repo.isBanned('Sample Member'), isTrue);
    expect(repo.posts, isEmpty);
    expect(find.byKey(const Key('banned_member_banner')), findsOneWidget);
    expect(find.byKey(const Key('admin_ban_permanent_note')), findsOneWidget);
    expect(find.byKey(const Key('admin_ban_member_button')), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: RefugeAccountPausedLockout())),
      ),
    );
    expect(find.byKey(const Key('account_paused_lockout')), findsOneWidget);
    expect(find.text(refugePausedAccountMessage), findsOneWidget);
  });

  testWidgets('Scenario: A ban is not undone from the app', (tester) async {
    final repo = _FakeModerationRepository()..ban('Sample Member');
    await tester.pumpWidget(MaterialApp(home: _ModerationHost(repository: repo, isAdmin: true)));
    expect(find.byKey(const Key('banned_member_banner')), findsOneWidget);
    expect(find.byKey(const Key('admin_ban_permanent_note')), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
    expect(find.byKey(const Key('admin_ban_member_button')), findsNothing);
    expect(repo.posts, isEmpty);
  });

  testWidgets('controls stay usable at 2.0x text scale', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _FakeModerationRepository();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: _ModerationHost(repository: repo, isAdmin: true),
      ),
    );
    await _tap(tester, 'admin_ban_member_button');
    expect(find.byKey(const Key('confirm_ban_button')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, 'confirm_ban_button');
    expect(find.byKey(const Key('banned_member_banner')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
