/// Demo with synthetic members and no backend.
///
/// Platform folders are not committed. Generate one before the first run:
/// `flutter create --platforms=linux .` (or `web`, `android`), then
/// `flutter run` or `flutter test integration_test`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_messages_ui/refuge_messages_ui.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Refuge messages',
    scaffoldMessengerKey: RefugeMessageArrivalBanner.messengerKey,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF3D7A68)),
    home: const ExampleInbox(),
  );
}

class ExampleInbox extends HookWidget {
  const ExampleInbox({super.key});

  @override
  Widget build(BuildContext context) {
    final threads = useState([
      RefugeMessageThread(
        id: 'quiet-evening',
        participantName: 'Sarah K.',
        avatarInitials: 'SK',
        subject: 'Quiet evening',
        previewSnippet: 'The quiet room is open on Friday.',
        lastActivity: DateTime.now().subtract(const Duration(hours: 2)),
        unreadCount: 1,
        messages: [
          RefugeDirectMessage(
            id: 'hello',
            senderName: 'Sarah K.',
            isFromMe: false,
            content: 'The quiet room is open on Friday.',
            sentAt: DateTime.now().subtract(const Duration(hours: 2)),
          ),
        ],
      ),
    ]);
    final activeThread = useState<RefugeMessageThread?>(null);

    void openNewMessage() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => RefugeNewMessageSheet(
        directory: [
          RefugeMessageRecipient(
            id: 'david',
            name: 'David M.',
            initials: 'DM',
            subtitle: 'Board games and calm walks',
            matches: (query) => 'david m.'.contains(query.trim().toLowerCase()),
            isSample: true,
          ),
        ],
        onSendMessage: (_, _, _, _) async => RefugeMessageSendOutcome.localOnly,
      ),
    );

    return RefugeMessagesInbox<RefugeMessageThread>(
      threads: threads,
      activeThread: activeThread,
      onNewMessage: openNewMessage,
      onReplySent: (current, _) async => RefugeMessageArrivalBanner.show(
        '${current.participantName} sent you a direct message: "Thanks, see you then."',
      ),
    );
  }
}
