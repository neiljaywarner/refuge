import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/async_action_button.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../data/stream_token_client.dart';
import '../domain/group_call_room.dart';
import '../domain/guest_invite.dart';
import '../domain/stream_call_credentials.dart';

typedef GroupCallStarter = Future<void> Function(
  BuildContext context, {
  required GroupCallRoom room,
  required StreamCallCredentials credentials,
  required String displayName,
  required GroupCallTokenSource tokenClient,
});

typedef StreamTokenClientFactory = StreamTokenClient? Function();

/// Calm join step. The microphone and camera stay off until the member turns them on.
class GroupCallLobbyPage extends StatefulWidget {
  const GroupCallLobbyPage({
    super.key,
    required this.displayName,
    required this.initialCallId,
    required this.tokenClientFactory,
    required this.onReady,
    this.pageLocation,
    this.shareOrigin,
  });

  final String displayName;
  final String initialCallId;
  final StreamTokenClientFactory tokenClientFactory;
  final GroupCallStarter onReady;

  /// Page used to build the guest link. Tests pass a fixed address.
  final Uri? pageLocation;

  /// https origin used when [pageLocation] is not a web address.
  /// A phone reports `file://`, which is never shared.
  final Uri? shareOrigin;

  @override
  State<GroupCallLobbyPage> createState() => _GroupCallLobbyPageState();
}

class _GroupCallLobbyPageState extends State<GroupCallLobbyPage> {
  late final TextEditingController _name = TextEditingController(text: widget.initialCallId);
  StreamTokenClient? _active;
  bool _busy = false;
  bool _joining = false;
  bool _handedOff = false;
  String? _message;
  final List<_GuestLink> _links = [];
  int? _guestLimit;

  @override
  void dispose() {
    _name.dispose();
    if (!_handedOff) _active?.close();
    super.dispose();
  }

  Future<void> _join() async {
    if (_busy) return;
    final room = GroupCallRoom.tryParse(_name.text);
    if (room == null) {
      setState(() {
        _message = 'Use a short name like monthly. Letters, numbers, and single dashes.';
      });
      return;
    }
    final client = widget.tokenClientFactory();
    if (client == null) {
      setState(() {
        _message =
            'This preview build has no token address yet. '
            'An operator sets STREAM_TOKEN_ENDPOINT when building the preview.';
      });
      return;
    }
    _active = client;
    _handedOff = false;
    setState(() {
      _busy = true;
      _joining = true;
      _message = null;
    });
    try {
      final credentials = await client.mint(callId: room.id);
      if (!mounted) return;
      _handedOff = true;
      await widget.onReady(
        context,
        room: room,
        credentials: credentials,
        displayName: widget.displayName,
        tokenClient: client,
      );
    } on StreamTokenException catch (error) {
      if (!mounted) return;
      setState(() => _message = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _message = 'The call could not start. Try again in a moment.');
    } finally {
      if (!_handedOff) client.close();
      if (identical(_active, client)) _active = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _joining = false;
        });
      }
    }
  }

  Future<void> _createInvite() async {
    final room = GroupCallRoom.tryParse(_name.text);
    if (room == null) {
      setState(() {
        _message = 'Use a short name like monthly. Letters, numbers, and single dashes.';
      });
      return;
    }
    final client = widget.tokenClientFactory();
    if (client == null) {
      setState(() {
        _message =
            'This preview build has no token address yet. '
            'An operator sets STREAM_TOKEN_ENDPOINT when building the preview.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final invite = await client.createGuestInvite(callId: room.id);
      if (!mounted) return;
      final link = guestInvitePageUri(
        page: widget.pageLocation ?? Uri.base,
        shareOrigin: widget.shareOrigin,
        callId: room.id,
        inviteToken: invite.token,
      );
      setState(() {
        _links.add(_GuestLink(token: invite.token, url: link.toString()));
        _guestLimit = invite.guestLimit;
      });
    } on StreamTokenException catch (error) {
      if (!mounted) return;
      setState(() => _message = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _message = 'The guest link could not be created. Try again in a moment.');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeInvite(_GuestLink link) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke this guest link?'),
        content: const Text('People who are not already in the call will not be able to use it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Revoke')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final client = widget.tokenClientFactory();
    if (client == null) return;
    setState(() => _busy = true);
    try {
      await client.revokeGuestInvite(inviteToken: link.token);
      if (!mounted) return;
      setState(() {
        _links.remove(link);
        _message = 'This link no longer works.';
      });
    } on StreamTokenException catch (error) {
      if (!mounted) return;
      setState(() => _message = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _message = 'The link could not be revoked. Try again in a moment.');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeMyLinks() async {
    final room = GroupCallRoom.tryParse(_name.text);
    if (room == null) {
      setState(() {
        _message = 'Use a short name like monthly. Letters, numbers, and single dashes.';
      });
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke your guest links?'),
        content: const Text(
          'Every link you made for this call stops working, including ones from earlier.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Revoke')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final client = widget.tokenClientFactory();
    if (client == null) return;
    setState(() => _busy = true);
    try {
      await client.revokeMyGuestInvites(callId: room.id);
      if (!mounted) return;
      setState(() {
        _links.clear();
        _message = 'Your guest links for this call no longer work.';
      });
    } on StreamTokenException catch (error) {
      if (!mounted) return;
      setState(() => _message = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _message = 'The link could not be revoked. Try again in a moment.');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _brandIsBema(BuildContext context) {
    try {
      return ProviderScope.containerOf(context).read(communityBrandConfigProvider).isBema;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bema = _brandIsBema(context);
    final hostNotes = <Widget>[
      Text(
        'Invite someone who does not have an account. '
        'They open the link, type a name, and join this call. '
        'The link works for about 24 hours unless you revoke it. '
        'At most ${_guestLimit ?? 10} guests can be in the call at once.',
        style: theme.textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      AsyncActionButton(
        key: const Key('group_call_invite_button'),
        variant: AsyncButtonVariant.outlined,
        busyLabel: 'Creating guest link',
        onPressed: _busy ? null : _createInvite,
        child: const Text('Create guest link'),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('group_call_revoke_my_links_button'),
        onPressed: _busy ? null : _revokeMyLinks,
        child: const Text('Revoke my guest links for this call'),
      ),
      for (final link in _links) ...[
        const SizedBox(height: 12),
        SelectableText(link.url, key: Key('group_call_invite_link_${link.token}')),
        const SizedBox(height: 8),
        Text(
          'Select the link to copy it. '
          'Guests start muted, with the camera off. '
          'They cannot end the call or remove people.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        TextButton(
          key: Key('group_call_revoke_invite_${link.token}'),
          onPressed: _busy ? null : () => _revokeInvite(link),
          child: const Text('Revoke link'),
        ),
      ],
    ];
    return Semantics(
      identifier: 'group_call_lobby',
      label: bema ? 'Weekly call' : 'Group call',
      hint: 'Pre-join lobby. Leave without tapping Join call.',
      child: Scaffold(
        appBar: AppBar(
          title: Text(bema ? 'Weekly call' : 'Group call'),
          leading: Semantics(
            identifier: 'group_call_lobby_back_button',
            button: true,
            label: 'Back',
            hint: 'Leaves the lobby without joining a live call',
            child: IconButton(
              key: const Key('group_call_lobby_back_button'),
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const .all(24),
            children: [
              if (bema) ...[
                Semantics(
                  identifier: 'bema_call_welcome',
                  label: 'Sunday discussion, about an hour. You join with mic and camera off.',
                  child: Text(
                    'Sunday discussion, about an hour. You join with mic and camera off.',
                    key: const Key('bema_call_welcome'),
                    style: theme.textTheme.titleMedium?.copyWith(fontSize: 20, height: 1.35),
                  ),
                ),
                const SizedBox(height: 24),
              ] else ...[
                Text(
                  'You join with your microphone and camera off. '
                  'Turn them on when you are ready.',
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'This preview is for a small group, about an hour. '
                  'There is no 40-minute cutoff. '
                  'A signed-in host can end the call or remove someone. '
                  'A guest cannot. Leave only steps you out.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                Semantics(
                  identifier: 'group_call_name_field',
                  textField: true,
                  label: 'Call name',
                  hint: 'Share the same name, or open the preview link with ?call=name',
                  child: TextField(
                    key: const Key('group_call_name_field'),
                    controller: _name,
                    enabled: !_busy,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Call name',
                      helperText: 'Share the same name, or open the preview link with ?call=name',
                    ),
                    onSubmitted: (_) => _join(),
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Semantics(
                identifier: 'group_call_confirm_join_button',
                button: true,
                label: bema ? 'Join' : 'Join call',
                hint: 'Starts the call. Parity flows leave with Back instead.',
                child: Tooltip(
                  message: bema ? 'Join' : 'Join call',
                  child: AsyncActionButton(
                    key: const Key('group_call_confirm_join_button'),
                    busyLabel: 'Joining call',
                    isBusy: _joining,
                    style: bema
                        ? FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          )
                        : null,
                    onPressed: _busy ? null : _join,
                    child: Text(bema ? 'Join' : 'Join call'),
                  ),
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: 28),
              if (bema)
                ExpansionTile(
                  key: const Key('bema_call_host_options'),
                  title: const Text('Host options'),
                  children: hostNotes,
                )
              else
                ...hostNotes,
            ],
          ),
        ),
      ),
    );
  }
}

class const _GuestLink({required this.token, required this.url}) {
  final String token;
  final String url;
}
