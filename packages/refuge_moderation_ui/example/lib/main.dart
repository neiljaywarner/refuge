import 'package:flutter/material.dart';
import 'package:refuge_moderation_ui/refuge_moderation_ui.dart';

/// In-memory moderation repository used by the standalone example.
class ExampleModerationRepository {
  final Set<String> banned = {};
  final List<String> posts = ['A quiet note from the feed'];
  bool failNextBan = false;
  int banCalls = 0;

  bool isBanned(String name) => banned.contains(name);

  /// Returns an error message, or null when the ban succeeded.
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

void main() => runApp(ModerationExampleApp());

class ModerationExampleApp extends StatefulWidget {
  ModerationExampleApp({
    super.key,
    ExampleModerationRepository? repository,
    this.initiallyAdmin = true,
    this.textScale = 1,
  }) : repository = repository ?? ExampleModerationRepository();

  final ExampleModerationRepository repository;
  final bool initiallyAdmin;
  final double textScale;

  @override
  State<ModerationExampleApp> createState() => _ModerationExampleAppState();
}

class _ModerationExampleAppState extends State<ModerationExampleApp> {
  static const _member = 'Sample Member';
  late bool _admin = widget.initiallyAdmin;
  bool _viewAsPausedMember = false;
  String? _message;

  ExampleModerationRepository get _repo => widget.repository;

  Future<void> _ban(BuildContext context) async {
    final confirmed = await showRefugeBanMemberDialog(context, memberName: _member);
    if (!confirmed || !mounted) return;
    final error = _repo.ban(_member);
    setState(() {
      _message = error ?? '$_member is banned. Their posts, comments, and messages were removed.';
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(widget.textScale)),
      child: child!,
    ),
    home: Builder(
      builder: (context) {
        if (_viewAsPausedMember && _repo.isBanned(_member)) {
          return Scaffold(
            appBar: AppBar(title: const Text('Paused account')),
            body: Center(
              child: Column(
                mainAxisSize: .min,
                children: [
                  const RefugeAccountPausedLockout(),
                  TextButton(
                    key: const Key('example_back_button'),
                    onPressed: () => setState(() => _viewAsPausedMember = false),
                    child: const Text('Back to admin view'),
                  ),
                ],
              ),
            ),
          );
        }
        final banned = _repo.isBanned(_member);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Moderation example'),
            actions: [
              Row(
                children: [
                  const Text('Admin'),
                  Switch(
                    key: const Key('example_admin_switch'),
                    value: _admin,
                    onChanged: (value) => setState(() => _admin = value),
                  ),
                ],
              ),
            ],
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const .all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    Row(
                      children: [
                        const Flexible(child: Text(_member, key: Key('example_member_name'))),
                        if (_admin) ...[const SizedBox(width: 6), const RefugeAdminModeBadge()],
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (banned) const RefugeBannedMemberBanner(),
                    for (final post in _repo.posts) Text(post, key: const Key('example_post')),
                    if (_repo.posts.isEmpty)
                      const Text('No posts from this member.', key: Key('example_no_posts')),
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(_message!, key: const Key('example_message')),
                    ],
                    const SizedBox(height: 16),
                    if (_admin && !banned) RefugeBanMemberButton(onPressed: () => _ban(context)),
                    if (_admin && banned) const RefugeBanPermanentNote(),
                    if (banned)
                      TextButton(
                        key: const Key('example_view_paused_button'),
                        onPressed: () => setState(() => _viewAsPausedMember = true),
                        child: const Text('View as paused member'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
