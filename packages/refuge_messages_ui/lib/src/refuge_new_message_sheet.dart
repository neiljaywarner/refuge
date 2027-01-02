import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

enum RefugeMessageSendOutcome { delivered, localOnly, deviceOnly }

/// A picker row. The host computes the labels and the search rule.
@immutable
class const RefugeMessageRecipient({
  required final String id,
  required final String name,
  required final String initials,
  required final String subtitle,
  required final bool Function(String query) matches,
  final bool isSample = false,
});

/// Compose modal sheet supporting single or multi-recipient autocomplete selection
/// with Member Name as title and Member Profile Tagline as subtitle.
class RefugeNewMessageSheet extends HookWidget {
  const RefugeNewMessageSheet({
    super.key,
    required this.onSendMessage,
    this.directory = const [],
    this.initialRecipients = const [],
  });

  final List<RefugeMessageRecipient> directory;

  final List<RefugeMessageRecipient> initialRecipients;
  final Future<RefugeMessageSendOutcome> Function(
    List<RefugeMessageRecipient> recipients,
    String subject,
    String content,
    String? groupName,
  )
  onSendMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final selectedRecipients = useState<List<RefugeMessageRecipient>>(initialRecipients);
    final recipientQuery = useState('');
    final sending = useState(false);
    final sendResult = useState<String?>(null);
    final sendError = useState<String?>(null);
    final recipientSearchController = useTextEditingController();
    final groupNameController = useTextEditingController();
    final subjectController = useTextEditingController();
    final contentController = useTextEditingController();

    final showingSamplesOnly = directory.isNotEmpty && directory.every((m) => m.isSample);

    final availableMembers = directory.where((m) {
      final notAlreadySelected = !selectedRecipients.value.any((s) => s.id == m.id);
      return notAlreadySelected && m.matches(recipientQuery.value);
    }).toList();

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const .vertical(top: .circular(20)),
      ),
      padding: .only(
        top: 16,
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            // Modal Header
            Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.maps_ugc_rounded, color: primary, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'New Message',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Close new message',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),

            if (showingSamplesOnly)
              Padding(
                padding: const .only(bottom: 8),
                child: Text(
                  'Sample members shown while the directory is offline.',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ),

            // Selected Recipients Chips
            if (selectedRecipients.value.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: selectedRecipients.value
                    .map(
                      (m) => InputChip(
                        key: Key('selected_recipient_chip_${m.name}'),
                        avatar: CircleAvatar(
                          child: Text(m.initials, style: const TextStyle(fontSize: 10)),
                        ),
                        label: Text(m.name, style: const TextStyle(fontSize: 11.5)),
                        onDeleted: () {
                          selectedRecipients.value = selectedRecipients.value
                              .where((s) => s.name != m.name)
                              .toList();
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
            ],

            // Recipient Autocomplete Input
            TextField(
              key: const Key('recipient_search_input'),
              controller: recipientSearchController,
              decoration: InputDecoration(
                hintText: selectedRecipients.value.isEmpty
                    ? 'Search members (single or multiple)...'
                    : 'Add another recipient...',
                hintStyle: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                prefixIcon: const Icon(Icons.person_search_rounded, size: 18),
                isDense: true,
                filled: true,
                fillColor: theme.cardColor,
                contentPadding: const .symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: .circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              onChanged: (val) => recipientQuery.value = val,
            ),
            const SizedBox(height: 6),

            // Who's Here Header + Directory Picker List
            if (availableMembers.isNotEmpty) ...[
              Padding(
                padding: const .only(left: 4, bottom: 4),
                child: Text(
                  "Who's Here — tap to select 1 or more (${availableMembers.length})",
                  key: const Key('dm_whos_here_header'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
                ),
              ),
              Material(
                color: theme.cardColor,
                borderRadius: .circular(10),
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 170),
                  decoration: BoxDecoration(
                    borderRadius: .circular(10),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: availableMembers.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final member = availableMembers[idx];
                      final singleMatch =
                          availableMembers.length == 1 && recipientQuery.value.trim().isNotEmpty;
                      void selectMember() {
                        selectedRecipients.value = [...selectedRecipients.value, member];
                        recipientSearchController.clear();
                        recipientQuery.value = '';
                      }

                      final tile = ListTile(
                        key: Key('member_picker_item_${member.name}'),
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: CircleAvatar(
                          radius: 14,
                          child: Text(member.initials, style: const TextStyle(fontSize: 10)),
                        ),
                        title: Text(
                          member.name,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                        subtitle: Text(
                          member.subtitle,
                          key: Key('member_tagline_${member.name}'),
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Checkbox(
                          key: Key('dm_directory_checkbox_${member.id}'),
                          value: false,
                          visualDensity: VisualDensity.compact,
                          onChanged: (_) => selectMember(),
                        ),
                        onTap: selectMember,
                      );
                      if (!singleMatch) return tile;
                      return Semantics(
                        identifier: 'dm-recipient-match',
                        button: true,
                        label: member.name,
                        child: tile,
                      );
                    },
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),

            if (selectedRecipients.value.length >= 2) ...[
              TextField(
                key: const Key('new_message_group_name_input'),
                controller: groupNameController,
                decoration: InputDecoration(
                  hintText: 'Group Name (optional, e.g. Friday Wingspan Circle)',
                  hintStyle: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  prefixIcon: const Icon(Icons.groups_rounded, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: theme.cardColor,
                  contentPadding: const .symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: .circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Subject Field
            TextField(
              key: const Key('new_message_subject_input'),
              controller: subjectController,
              decoration: InputDecoration(
                hintText: 'Subject (optional)',
                hintStyle: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                isDense: true,
                filled: true,
                fillColor: theme.cardColor,
                contentPadding: const .symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: .circular(10),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Content Field
            Semantics(
              identifier: 'new_message_content_input',
              textField: true,
              child: TextField(
                key: const Key('new_message_content_input'),
                controller: contentController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Write your calm, unhurried message...',
                  hintStyle: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  filled: true,
                  fillColor: theme.cardColor,
                  contentPadding: const .all(12),
                  border: OutlineInputBorder(
                    borderRadius: .circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            if (sendError.value != null) ...[
              Text(
                sendError.value!,
                key: const Key('send_message_error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
              const SizedBox(height: 8),
            ],

            // Send stays in place: spinner, then Sent or the error.
            ElevatedButton.icon(
              key: const Key('send_new_message_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                padding: const .symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: .circular(10)),
              ),
              icon: sending.value
                  ? const SizedBox(
                      key: Key('send_message_spinner'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Icon(
                      sendResult.value == 'OK, it worked'
                          ? Icons.check_rounded
                          : Icons.send_rounded,
                      size: 16,
                    ),
              label: Text(
                sending.value ? 'Sending' : (sendResult.value ?? 'Send Message'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              // A failed send stays retryable; only a sent message locks the button.
              onPressed:
                  sending.value ||
                      sendResult.value == 'OK, it worked' ||
                      sendResult.value == 'Sent on this phone only.'
                  ? null
                  : () async {
                      sendError.value = null;
                      if (selectedRecipients.value.isEmpty) {
                        sendError.value = 'Please select at least one recipient.';
                        return;
                      }
                      if (contentController.text.trim().isEmpty) {
                        sendError.value = 'Please write a message content.';
                        return;
                      }

                      sending.value = true;
                      sendResult.value = null;
                      try {
                        final rawGroupName = groupNameController.text.trim();
                        final outcome = await onSendMessage(
                          selectedRecipients.value,
                          subjectController.text,
                          contentController.text.trim(),
                          rawGroupName.isEmpty ? null : rawGroupName,
                        );
                        sending.value = false;
                        if (!context.mounted) return;
                        if (outcome == RefugeMessageSendOutcome.delivered) {
                          sendResult.value = 'OK, it worked';
                          await Future<void>.delayed(const Duration(milliseconds: 1500));
                          if (context.mounted) Navigator.of(context).pop();
                        } else if (outcome == RefugeMessageSendOutcome.localOnly) {
                          sendResult.value = 'Sent on this phone only.';
                          sendError.value = 'A sample member does not get this message.';
                          await Future<void>.delayed(const Duration(milliseconds: 700));
                          if (context.mounted) Navigator.of(context).pop();
                        } else {
                          sendResult.value = 'Not sent.';
                          sendError.value = 'It stayed on this phone. Sign in, then try again.';
                        }
                      } catch (_) {
                        sending.value = false;
                        sendResult.value = 'Not sent.';
                        sendError.value = 'Something went wrong. Try again.';
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}
