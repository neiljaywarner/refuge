import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../domain/message_thread.dart';
import '../domain/message_recipient.dart';
import 'direct_message_mailbox.dart';

/// When false, the picker uses only real directory rows (widget tests).
final messageRecipientIncludeSamplesProvider = Provider<bool>((ref) => true);

final directMessageMailboxProvider = Provider<DirectMessageMailbox>((ref) {
  final flavor = ref.watch(appFlavorProvider);
  final override = ref.watch(directMessageMailboxOverrideProvider);
  if (override != null) return override;
  return createDirectMessageMailbox(flavor: flavor);
});

/// Test override for an in-memory mailbox.
final directMessageMailboxOverrideProvider = Provider<DirectMessageMailbox?>((ref) => null);

final messageRecipientDirectoryProvider = FutureProvider<List<MessageRecipient>>((ref) async {
  final mailbox = ref.watch(directMessageMailboxProvider);
  final flavor = ref.watch(appFlavorProvider);
  final includeSamples = ref.watch(messageRecipientIncludeSamplesProvider);
  final brand = ref.watch(communityBrandConfigProvider);
  final allowSamples = allowBelongSampleRecipients(
    includeSamples: includeSamples,
    isProduction: flavor.isProduction,
    bema: brand.isBema,
  );
  return mailbox.loadDirectory(includeSamples: allowSamples, isProduction: flavor.isProduction);
});
