import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_feedback_ui/refuge_feedback_ui.dart';

import '../../../core/presentation/system_insets.dart';
import '../../storage/data/storage_repository.dart';
import '../application/feedback_attachment_ref.dart';
import '../data/feature_votes_providers.dart';
import '../data/feature_voting_repository.dart';
import '../data/powersync_feature_votes_repository.dart';
import '../data/vote_persist_failure_bus.dart';
import '../data/vote_storage_service.dart';
import '../domain/feature_votes_repository.dart';
import '../domain/feedback_and_voting_models.dart';
import '../domain/feedback_source_stamp.dart';
import '../domain/local_feedback_receipt.dart';
import 'feedback_drawing_canvas.dart';

/// State notifier managing community feature votes via the pluggable
/// [FeatureVotingRepository] catalog and [FeatureVotesRepository] tallies.
class FeatureVotingNotifier extends Notifier<List<VotableFeatureItem>> {
  StreamSubscription<List<VotableFeatureItem>>? _subscription;
  var _hydrateGeneration = 0;
  var _voteRevision = 0;
  var _disposed = false;
  final _pendingWantVoted = <String, bool>{};
  final _pendingVotes = <String, int>{};
  final _pendingRevisions = <String, int>{};
  final _confirmedItems = <String, VotableFeatureItem>{};
  final _preWriteFallbacks = <String, VotableFeatureItem>{};
  final _guestSessionWantVoted = <String, bool>{};
  final _writeChains = <String, Future<void>>{};
  List<FeatureVoteRecord>? _lastVoteRecords;
  String? _sessionMemberId;
  var _sessionIdentityKnown = false;

  @override
  List<VotableFeatureItem> build() {
    final repo = ref.watch(featureVotingRepositoryProvider);
    final votesRepo = ref.watch(featureVotesRepositoryProvider);
    _disposed = false;
    ref.read(votePersistFailureBusProvider).handler = (revertedItems, message) {
      state = revertedItems;
      ref.read(voteSaveErrorMessageProvider.notifier).state = message;
    };
    _subscription?.cancel();
    _subscription = repo.watchFeatures().listen((updatedList) {
      final votedIds = VoteStorageService.instance.getVotedFeatureIds();
      final currentMap = {for (final item in state) item.id: item};
      state = _applyPendingVotes([
        for (final remote in updatedList)
          remote.copyWith(
            userVoted:
                remote.userVoted ||
                votedIds.contains(remote.id) ||
                (currentMap[remote.id]?.userVoted ?? false),
          ),
      ]);
      unawaited(_hydrateVotes(votesRepo));
    });
    final voteChanges = votesRepo is PowerSyncFeatureVotesRepository
        ? votesRepo.changes.listen((_) => unawaited(_hydrateVotes(votesRepo)))
        : null;
    ref.onDispose(() {
      _disposed = true;
      _subscription?.cancel();
      voteChanges?.cancel();
    });
    unawaited(_hydrateVotes(votesRepo));
    return repo.loadInitialFeatures();
  }

  String? _currentMemberId() {
    final uid = ref.read(featureVotesMemberIdProvider)()?.trim();
    return (uid == null || uid.isEmpty) ? null : uid;
  }

  void _reconcileMemberIdentity() {
    final uid = _currentMemberId();
    if (!_sessionIdentityKnown) {
      _sessionMemberId = uid;
      _sessionIdentityKnown = true;
      return;
    }
    if (uid == _sessionMemberId) return;
    _sessionMemberId = uid;
    _guestSessionWantVoted.clear();
    _confirmedItems.clear();
    _preWriteFallbacks.clear();
    _pendingRevisions.clear();
    _pendingWantVoted.clear();
    _pendingVotes.clear();
    _refreshDisplayedVotesForIdentity();
  }

  void _refreshDisplayedVotesForIdentity() {
    final records = _lastVoteRecords;
    if (records != null) {
      _rememberConfirmedRecords(state, records);
      state = _mergeVoteRecords(state, records);
      return;
    }
    if (_currentMemberId() == null) return;
    state = [for (final item in state) item.copyWith(userVoted: false)];
  }

  Future<void> _hydrateVotes(FeatureVotesRepository votesRepo) async {
    _reconcileMemberIdentity();
    // Catalog-only in-memory harnesses own tallies on the catalog stream.
    // An empty isolated store is not an authoritative zero vote set.
    if (votesRepo is CatalogIsolatedFeatureVotesRepository) return;
    final generation = ++_hydrateGeneration;
    try {
      final records = await votesRepo.listVotes();
      if (_disposed || generation != _hydrateGeneration) return;
      _lastVoteRecords = records;
      _rememberConfirmedRecords(state, records);
      state = _mergeVoteRecords(state, records);
    } catch (_) {
      // Keep the Belong 1.0 catalog when the selected store is unavailable.
    }
  }

  void _rememberConfirmedRecords(List<VotableFeatureItem> items, List<FeatureVoteRecord> records) {
    final uid = _currentMemberId();
    if (uid == null) return;
    final byId = {for (final record in records) record.featureId: record};
    for (final item in items) {
      final remote = byId[item.id];
      _confirmedItems[item.id] = item.copyWith(
        votes: remote?.votes ?? 0,
        userVoted: remote?.voterIds.contains(uid) ?? false,
      );
      _preWriteFallbacks.remove(item.id);
    }
  }

  List<VotableFeatureItem> _mergeVoteRecords(
    List<VotableFeatureItem> items,
    List<FeatureVoteRecord> records,
  ) {
    final byId = {for (final record in records) record.featureId: record};
    final uid = _currentMemberId();
    final signedIn = uid != null;
    return _applyPendingVotes([
      for (final item in items)
        switch (byId[item.id]) {
          final remote? => item.copyWith(
            votes: signedIn
                ? remote.votes
                : remote.votes + (_guestSessionWantVoted[item.id] == true ? 1 : 0),
            userVoted: signedIn
                ? remote.voterIds.contains(uid)
                : (_guestSessionWantVoted[item.id] ?? item.userVoted),
          ),
          _ => item.copyWith(
            votes: signedIn ? 0 : (_guestSessionWantVoted[item.id] == true ? 1 : 0),
            userVoted: signedIn ? false : (_guestSessionWantVoted[item.id] ?? item.userVoted),
          ),
        },
    ]);
  }

  List<VotableFeatureItem> _applyPendingVotes(List<VotableFeatureItem> items) => [
    for (final item in items)
      if (_pendingWantVoted[item.id] case final wantVoted?)
        item.copyWith(userVoted: wantVoted, votes: _pendingVotes[item.id] ?? item.votes)
      else
        item,
  ];

  void toggleVote(String featureId) {
    ref.read(voteSaveErrorMessageProvider.notifier).state = null;
    _hydrateGeneration++;
    _reconcileMemberIdentity();
    final repo = ref.read(featureVotingRepositoryProvider);
    final voterId = _currentMemberId();
    final prior = state.where((item) => item.id == featureId);
    if (prior.isNotEmpty &&
        !_confirmedItems.containsKey(featureId) &&
        !_preWriteFallbacks.containsKey(featureId)) {
      _preWriteFallbacks[featureId] = prior.first;
    }
    // Align the shared device cache with the displayed signed-in flag so a
    // catalog toggle follows the current member instead of a stale guest bit.
    if (voterId != null && prior.isNotEmpty) {
      VoteStorageService.instance.setFeatureVoted(featureId, prior.first.userVoted);
    }
    state = repo.toggleVote(state, featureId);
    final voted = state.where((item) => item.id == featureId);
    if (voted.isEmpty) return;
    if (voterId == null) {
      _guestSessionWantVoted[featureId] = voted.first.userVoted;
    }
    final revision = ++_voteRevision;
    _pendingRevisions[featureId] = revision;
    _pendingWantVoted[featureId] = voted.first.userVoted;
    _pendingVotes[featureId] = voted.first.votes;
    unawaited(
      _enqueueVoteWrite(
        featureId: featureId,
        wantVoted: voted.first.userVoted,
        voterId: voterId,
        revision: revision,
      ),
    );
  }

  Future<void> _enqueueVoteWrite({
    required String featureId,
    required bool wantVoted,
    required String? voterId,
    required int revision,
  }) {
    final previous = _writeChains[featureId];
    final Future<void> next;
    if (previous == null) {
      next = _persistVoteThroughRepository(
        featureId: featureId,
        wantVoted: wantVoted,
        voterId: voterId,
        revision: revision,
      );
    } else {
      next = () async {
        try {
          await previous;
        } catch (_) {}
        if (_disposed) return;
        await _persistVoteThroughRepository(
          featureId: featureId,
          wantVoted: wantVoted,
          voterId: voterId,
          revision: revision,
        );
      }();
    }
    _writeChains[featureId] = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_writeChains[featureId], next)) {
          _writeChains.remove(featureId);
        }
      }),
    );
    return next;
  }

  Future<void> _persistVoteThroughRepository({
    required String featureId,
    required bool wantVoted,
    required String? voterId,
    required int revision,
  }) async {
    if (_disposed) return;
    if (voterId == null || voterId.isEmpty) {
      _clearPendingIfCurrent(featureId, revision);
      return;
    }
    final votesRepo = ref.read(featureVotesRepositoryProvider);
    try {
      final record = await votesRepo.vote(
        featureId: featureId,
        voterId: voterId,
        wantVoted: wantVoted,
      );
      if (_disposed) return;
      _rememberAcceptedVote(record);
      if (_currentMemberId() != voterId) {
        _clearPendingIfCurrent(featureId, revision);
        return;
      }
      final current = state.where((item) => item.id == featureId);
      final baseline = _confirmedItems[featureId] ?? (current.isNotEmpty ? current.first : null);
      if (baseline != null) {
        _confirmedItems[featureId] = baseline.copyWith(votes: record.votes, userVoted: wantVoted);
        _preWriteFallbacks.remove(featureId);
      }
      _clearPendingIfCurrent(featureId, revision);
      // Hydration is confirmation work; the next queued write starts after commit.
      unawaited(_hydrateVotes(votesRepo));
    } catch (_) {
      if (_disposed) return;
      if (_pendingRevisions[featureId] != revision) return;
      _clearPendingIfCurrent(featureId, revision);
      if (_currentMemberId() != voterId) return;
      final restored = _confirmedItems[featureId] ?? _preWriteFallbacks[featureId];
      if (restored == null) {
        unawaited(_hydrateVotes(votesRepo));
        ref.read(voteSaveErrorMessageProvider.notifier).state = kVoteDidNotSaveMessage;
        return;
      }
      VoteStorageService.instance.setFeatureVoted(featureId, restored.userVoted);
      state = [for (final item in state) item.id == featureId ? restored : item];
      _preWriteFallbacks.remove(featureId);
      ref.read(voteSaveErrorMessageProvider.notifier).state = kVoteDidNotSaveMessage;
    }
  }

  void _rememberAcceptedVote(FeatureVoteRecord record) {
    final cachedRecords = _lastVoteRecords;
    // A single accepted vote is a partial update. Keep waiting for listVotes()
    // rather than treating that one record as a complete snapshot.
    if (cachedRecords == null) return;
    _lastVoteRecords = [
      for (final cached in cachedRecords)
        if (cached.featureId != record.featureId) cached,
      record,
    ];
  }

  void _clearPendingIfCurrent(String featureId, int revision) {
    if (_pendingRevisions[featureId] != revision) return;
    _pendingRevisions.remove(featureId);
    _pendingWantVoted.remove(featureId);
    _pendingVotes.remove(featureId);
  }

  void proposeFeature({required String title, required String description}) {
    final repo = ref.read(featureVotingRepositoryProvider);
    state = repo.proposeFeature(state, title: title, description: description);
  }

  Future<FeedbackSubmissionResult> submitFeedback({
    required FeedbackSentiment sentiment,
    required String message,
    int? rating,
    String? contactEmail,
    String? attachmentUrl,
    Uint8List? screenshotAttachment,
    String? submissionId,
  }) {
    final repo = ref.read(featureVotingRepositoryProvider);
    return repo.submitFeedback(
      sentiment: sentiment,
      message: message,
      rating: rating,
      contactEmail: contactEmail,
      attachmentUrl: attachmentUrl,
      screenshotAttachment: screenshotAttachment,
      submissionId: submissionId,
    );
  }
}

/// Provider for the Belong Feature Voting Board.
final featureVotingProvider = NotifierProvider<FeatureVotingNotifier, List<VotableFeatureItem>>(
  FeatureVotingNotifier.new,
);

const _belongFeedbackCopy = RefugeFeedbackCopy(
  sheetTitle: 'Belong Roadmap & Feedback',
  sheetSubtitle: '1-tap feature voting + literal, low-pressure feedback',
  starRatingTitle: 'How do you like Belong on the Spectrum?',
  neutralPromptTitle: 'What would make Belong clearer or calmer for you?',
);

FeedbackSentiment _toAppSentiment(RefugeFeedbackSentiment sentiment) => switch (sentiment) {
  RefugeFeedbackSentiment.happy => FeedbackSentiment.happy,
  RefugeFeedbackSentiment.neutral => FeedbackSentiment.neutral,
  RefugeFeedbackSentiment.sad => FeedbackSentiment.sad,
};

String _formatFeedbackError(Object error) {
  if (error is FirebaseException) {
    return 'Could not submit feedback to cloud: ${error.message ?? error.code}. '
        'Your note and drawing are safely preserved so you can retry.';
  }
  return 'Could not submit feedback: $error. '
      'Your note and drawing are safely preserved so you can retry.';
}

class _BelongFeedbackSubmissionSink implements RefugeFeedbackSubmissionSink {
  const _BelongFeedbackSubmissionSink({
    required this.storageRepository,
    required this.votingNotifier,
  });

  final StorageRepository storageRepository;
  final FeatureVotingNotifier votingNotifier;

  @override
  Future<RefugeFeedbackSubmissionResult> submit(RefugeFeedbackSubmissionRequest request) async {
    final sentiment = _toAppSentiment(request.sentiment);
    String? attachmentUrl;
    final attachmentBytes = request.drawingAttachment;

    if (attachmentBytes != null) {
      attachmentUrl = await storageRepository.uploadFeedbackAttachment(
        bytes: attachmentBytes,
        filename: 'scribble_${DateTime.now().millisecondsSinceEpoch}.png',
      );
    }

    final result = await votingNotifier.submitFeedback(
      sentiment: sentiment,
      message: request.message,
      rating: request.rating,
      contactEmail: request.contact,
      attachmentUrl: attachmentUrl,
      screenshotAttachment: attachmentBytes,
      submissionId: request.submissionId,
    );

    final hostedUpload = FeedbackAttachmentRef.isHostedUpload(attachmentUrl);
    final keptDrawing = attachmentBytes != null && !hostedUpload;
    final stamp = FeedbackSourceStamp.current();
    final summary = StringBuffer()
      ..writeln(
        '[Belong ${request.rating}★ · ${sentiment.label} (${sentiment.subtitle})] ${request.message}',
      )
      ..writeln('Source environment: ${stamp.sourceEnvironment} (${stamp.sourceHost})');
    if (request.contact != null && request.contact!.isNotEmpty) {
      summary.writeln('From: ${request.contact}');
    }
    if (keptDrawing) {
      summary.writeln('Drawing saved with this note.');
    } else if (hostedUpload) {
      summary.writeln('Attachment: $attachmentUrl');
    }
    try {
      await Clipboard.setData(ClipboardData(text: summary.toString()))
          .timeout(const Duration(milliseconds: 100));
    } on Exception catch (_) {}

    return RefugeFeedbackSubmissionResult(
      isPrivateTriage: result.isPrivateTriage,
      externalReferenceNumber: result.githubIssueNumber,
      keptDrawing: keptDrawing,
      hasHostedAttachment: hostedUpload,
    );
  }
}

class _BelongFeedbackReceiptStore implements RefugeFeedbackReceiptStore {
  const _BelongFeedbackReceiptStore();

  @override
  Future<List<RefugeFeedbackReceipt>> loadReceipts() async {
    final items = await LocalFeedbackReceiptStore.loadReceipts();
    return [
      for (final item in items)
        RefugeFeedbackReceipt(
          id: item.id,
          message: item.message,
          sentimentLabel: item.sentimentLabel,
          sentimentEmoji: item.sentimentEmoji,
          rating: item.rating,
          contact: item.contact,
          hasDrawing: item.hasDrawing,
          timestamp: item.timestamp,
        ),
    ];
  }

  @override
  Future<void> saveReceipt(RefugeFeedbackReceipt receipt) => LocalFeedbackReceiptStore.saveReceipt(
    LocalFeedbackReceipt(
      id: receipt.id,
      message: receipt.message,
      sentimentLabel: receipt.sentimentLabel,
      sentimentEmoji: receipt.sentimentEmoji,
      rating: receipt.rating,
      contact: receipt.contact,
      hasDrawing: receipt.hasDrawing,
      timestamp: receipt.timestamp,
    ),
  );
}

/// Clean, neurodivergent-affirming modal sheet combining:
/// 1. **Feature Voting & WIP Roadmap** (so members testing the preview tonight
///    can see what is actively in progress before Oct 31 and upvote priorities).
/// 2. **Literal 3-Intent Feedback Funnel ("Private Feedback, Public Praise")**
///    evaluated in ADR-0007 (`docs/adr/0007-neurodivergent-first-ux-and-feedback-evaluation.md`).
class RefugeFeedbackAndVotingSheet extends HookConsumerWidget {
  const RefugeFeedbackAndVotingSheet({super.key, this.initialTabIndex = 0, this.screenshotBytes});

  final int initialTabIndex;
  final Uint8List? screenshotBytes;

  static Future<void> show(
    BuildContext context, {
    int initialTabIndex = 0,
    Uint8List? screenshotBytes,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => SystemBottomInset(
      child: FractionallySizedBox(
        heightFactor: 0.88,
        child: RepaintBoundary(
          key: feedbackSheetRepaintBoundaryKey,
          child: RefugeFeedbackAndVotingSheet(
            initialTabIndex: initialTabIndex,
            screenshotBytes: screenshotBytes,
          ),
        ),
      ),
    ),
  );

  static String starLiteralDescription(int stars) => refugeFeedbackStarDescription(stars);

  static FeedbackSentiment sentimentForStars(int stars) =>
      _toAppSentiment(refugeFeedbackSentimentForStars(stars));

  /// Displays a friendly, neurodivergent-affirming dialog confirming whether
  /// the user wants to discard unsaved feedback text or drawing strokes.
  static Future<bool> confirmDiscardDraft(BuildContext context) =>
      RefugeFeedbackSheet.confirmDiscardDraft(context, copy: _belongFeedbackCopy);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final features = ref.watch(featureVotingProvider);
    final voteError = ref.watch(voteSaveErrorMessageProvider);
    final storageRepository = ref.read(storageRepositoryProvider);
    final votingNotifier = ref.read(featureVotingProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = SystemInsets.bottom(MediaQuery.of(context));
    final listPadding = EdgeInsets.fromLTRB(16, 16, 16, 24 + bottomInset);

    return RefugeFeedbackSheet(
      submissionSink: _BelongFeedbackSubmissionSink(
        storageRepository: storageRepository,
        votingNotifier: votingNotifier,
      ),
      receiptStore: const _BelongFeedbackReceiptStore(),
      screenshotBytes: screenshotBytes,
      copy: _belongFeedbackCopy,
      headerIcon: Icons.how_to_vote_outlined,
      initialTabIndex: initialTabIndex,
      onFormatError: _formatFeedbackError,
      leadingTab: RefugeFeedbackLeadingTab(
        label: 'Vote on Features',
        tabKey: const Key('tab_feature_voting'),
        webIdentifier: 'tab_vote_on_features',
        builder: (_) => ListView(
          padding: listPadding,
          children: [
            Container(
              padding: const .all(12),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: .circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.touch_app_outlined, color: colorScheme.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tap the thumb to upvote! Features with the most community support are built first.',
                      style: textTheme.bodySmall?.copyWith(color: colorScheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
            if (voteError != null) ...[
              const SizedBox(height: 12),
              _VoteSaveErrorBanner(message: voteError),
            ],
            const SizedBox(height: 12),
            for (final item in features)
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  side: BorderSide(
                    color: item.userVoted ? colorScheme.primary : colorScheme.outlineVariant,
                    width: item.userVoted ? 2.0 : 1.0,
                  ),
                  borderRadius: .circular(12),
                ),
                margin: const .only(bottom: 12),
                child: Padding(
                  padding: const .all(14),
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const .symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: item.stage == FeatureStage.workInProgress
                                    ? colorScheme.primary.withValues(alpha: 0.15)
                                    : colorScheme.surfaceContainerHighest,
                                borderRadius: .circular(6),
                              ),
                              child: Text(
                                item.stage.badgeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: item.stage == FeatureStage.workInProgress
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _VoteTallyButton(
                            item: item,
                            onToggle: () => votingNotifier.toggleVote(item.id),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.title,
                        style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.description,
                        style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      if (formatTrackedGitHubIssues(item).isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          formatTrackedGitHubIssues(item),
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoteSaveErrorBanner extends StatelessWidget {
  const _VoteSaveErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('vote_save_error_banner'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Semantics(
        identifier: 'vote_save_error',
        label: message,
        container: true,
        child: Text(
          message,
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onErrorContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _VoteTallyButton extends StatelessWidget {
  const _VoteTallyButton({required this.item, required this.onToggle});

  final VotableFeatureItem item;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = item.userVoted ? 'Remove vote for ${item.title}' : 'Vote for ${item.title}';
    // The tooltip sits right above the card title. Repeating the title there
    // made it look duplicated and overlapping for a moment on upvote (#1363).
    // Screen readers still get the full label from Semantics.
    final tooltip = item.userVoted ? 'Remove vote' : 'Upvote';
    return Semantics(
      label: label,
      identifier: 'vote_${item.id}',
      button: true,
      container: true,
      child: Tooltip(
        message: tooltip,
        child: OutlinedButton.icon(
          key: Key('vote_button_${item.id}'),
          style: OutlinedButton.styleFrom(
            backgroundColor: item.userVoted ? colorScheme.primaryContainer : null,
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            onToggle();
          },
          icon: Icon(
            item.userVoted ? Icons.thumb_up : Icons.thumb_up_alt_outlined,
            size: 16,
            color: item.userVoted ? colorScheme.primary : null,
          ),
          label: Text(
            '${item.votes}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: item.userVoted ? colorScheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}
