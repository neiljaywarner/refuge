import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_thread.dart';
import 'package:refuge4serverpod/src/features/notifications/data/direct_message_push_caller.dart';
import 'package:refuge4serverpod/src/features/notifications/domain/belong_notification.dart';
import 'package:refuge4serverpod/src/features/notifications/domain/direct_message_push_policy.dart';
import 'package:refuge4serverpod/src/features/notifications/presentation/notifications_controller.dart';

void main() {
  test('the bema brand does not call the push function', () {
    expect(directMessagePushEnabledForBrand(bema: true), isFalse);
    expect(directMessagePushEnabledForBrand(bema: false), isTrue);
  });

  test('belong demo chats stay for belong and drop for bema', () {
    final now = DateTime.utc(2026, 12, 7);
    final threads = [
      MessageThread(
        id: 'thread-welcome',
        participantName: 'Welcome',
        avatarInitials: 'W',
        previewSnippet: 'Hello',
        lastActivity: now,
        isSample: true,
      ),
      MessageThread(
        id: 'real-thread',
        participantName: 'A note that says belong',
        avatarInitials: 'A',
        previewSnippet: 'A real reply can say belong',
        lastActivity: now,
      ),
    ];

    expect(threadsForBrand(threads: threads, bema: false), threads);
    expect(threadsForBrand(threads: threads, bema: true).map((thread) => thread.id), [
      'real-thread',
    ]);
  });

  test('belong demo notices stay for belong and drop for bema', () {
    final now = DateTime.utc(2026, 12, 7);
    final notifications = [
      BelongNotification(
        id: 'notif-mention-1',
        type: BelongNotificationType.mention,
        authorName: 'Fellow Member',
        postTitle: 'Welcome',
        timestamp: now,
      ),
      BelongNotification(
        id: 'real-note',
        type: BelongNotificationType.reply,
        authorName: 'Fellow Member',
        postTitle: 'A real notice can say belong',
        timestamp: now,
      ),
    ];

    expect(notificationsForBrand(notifications: notifications, bema: false), notifications);
    expect(notificationsForBrand(notifications: notifications, bema: true).map((note) => note.id), [
      'real-note',
    ]);
  });

  test('a turned-off or muted member does not get a push', () {
    expect(
      shouldSendDirectMessagePush(
        enabled: false,
        schedule: 'twiceDaily',
        fcmToken: 'real-device-token',
      ),
      isFalse,
    );
    expect(
      shouldSendDirectMessagePush(enabled: true, schedule: 'muted', fcmToken: 'real-device-token'),
      isFalse,
    );
  });

  test('a placeholder token is not a real device', () {
    expect(
      shouldSendDirectMessagePush(
        enabled: true,
        schedule: 'immediateGentle',
        fcmToken: 'fcm_token_calm_digest_alpha_preview',
      ),
      isFalse,
    );
  });

  test('an opted-in member with a real token gets a notification', () {
    expect(
      shouldSendDirectMessagePush(
        enabled: true,
        schedule: 'twiceDaily',
        fcmToken: 'real-device-token',
      ),
      isTrue,
    );
  });

  test('a normal schedule makes a sound and Gentle Cards stays quiet', () {
    expect(directMessageIsQuiet('twiceDaily'), isFalse);
    expect(directMessageIsQuiet('immediateGentle'), isTrue);
  });

  test('only a message Firestore accepted asks for a notification', () {
    expect(shouldRequestDirectMessagePush('delivered'), isTrue);
    expect(shouldRequestDirectMessagePush('localOnly'), isFalse);
    expect(shouldRequestDirectMessagePush('deviceOnly'), isFalse);
  });

  test('the shade names the sender and the snippet', () {
    expect(
      directMessagePushBody(
        senderName: 'Fellow Member',
        content: 'Quiet hello from the fellowship.',
      ),
      'Fellow Member sent you a direct message: "Quiet hello from the fellowship."',
    );
  });


  test('Bema may only send a disable-only registration update', () {
    expect(
      shouldExecuteDirectMessagePushCall(bema: false, action: 'send', enabled: true),
      isTrue,
    );
    expect(
      shouldExecuteDirectMessagePushCall(bema: false, action: 'register', enabled: true),
      isTrue,
    );
    expect(
      shouldExecuteDirectMessagePushCall(bema: true, action: 'send', enabled: true),
      isFalse,
    );
    expect(
      shouldExecuteDirectMessagePushCall(bema: true, action: 'register', enabled: true),
      isFalse,
    );
    expect(
      shouldExecuteDirectMessagePushCall(bema: true, action: 'register', enabled: false),
      isTrue,
    );
  });

  test('sample recipients stay on Belong and drop for Bema and production', () {
    expect(
      allowBelongSampleRecipients(includeSamples: true, isProduction: false, bema: false),
      isTrue,
    );
    expect(
      allowBelongSampleRecipients(includeSamples: true, isProduction: false, bema: true),
      isFalse,
    );
    expect(
      allowBelongSampleRecipients(includeSamples: true, isProduction: true, bema: false),
      isFalse,
    );
    expect(
      allowBelongSampleRecipients(includeSamples: false, isProduction: false, bema: false),
      isFalse,
    );
  });

  test('Bema does not open a Belong seed thread as the active conversation', () {
    final threads = MessageThread.sampleThreads();
    final seedId = 'thread-welcome';
    expect(
      eligibleThreadForBrand(threads: threads, id: seedId, bema: false)?.id,
      seedId,
    );
    expect(eligibleThreadForBrand(threads: threads, id: seedId, bema: true), isNull);

    final real = MessageThread(
      id: 'real-thread',
      participantName: 'Ada',
      avatarInitials: 'A',
      previewSnippet: 'Hello',
      lastActivity: DateTime.utc(2026, 12, 7),
    );
    expect(
      eligibleThreadForBrand(threads: [...threads, real], id: 'real-thread', bema: true)?.id,
      'real-thread',
    );
  });
}
