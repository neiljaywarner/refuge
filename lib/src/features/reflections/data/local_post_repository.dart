import 'dart:async';

import '../../bema_weekly/bema_weekly_study.dart';
import '../../branding/domain/community_brand_config.dart';
import '../domain/post.dart';
import '../domain/reaction_member.dart';
import 'canonical_organizer_starter_posts.dart';
import 'local_account_scope.dart';
import 'post_merge.dart';
import 'post_repository.dart';
import 'saved_posts_store.dart';

/// Resilient local-first in-memory implementation with asynchronous broadcast streams.
/// Seeds both the original Sanctuary spaces and the Circle.so-style Belong spaces.
class LocalPostRepository implements PostRepository, AccountScopedCache {
  final bool isDevMode;
  final SavedPostsStore _savedPostsStore;
  final List<Post> _store = [];
  final Set<String> _savedPostIds = {};
  final StreamController<List<Post>> _controller = StreamController<List<Post>>.broadcast();
  late final Future<void> _hydrationFuture;
  String? _adoptedAccount;
  bool _didAdopt = false;
  final bool _suppressOrganizerStarters;

  LocalPostRepository({
    this.isDevMode = true,
    List<Post>? initialPosts,
    SavedPostsStore? savedPostsStore,
  }) : _suppressOrganizerStarters = initialPosts != null,
       _savedPostsStore =
           savedPostsStore ??
           SavedPostsStore(environment: reflectionEnvironment(isDevMode: isDevMode)) {
    if (initialPosts != null) {
      _store.addAll(initialPosts);
    } else if (isDevMode) {
      _seedInitialData();
    }
    for (final post in _store) {
      if (post.isSaved) {
        _savedPostIds.add(post.id);
      }
    }
    _hydrationFuture = _hydrateSavedPosts();
  }

  Future<void> _hydrateSavedPosts() async {
    final storedIds = await _savedPostsStore.readSavedIds();
    final snapshots = await _savedPostsStore.readSavedPostSnapshots();
    if (storedIds.isEmpty && snapshots.isEmpty) return;

    _savedPostIds.addAll(storedIds);
    _savedPostIds.addAll(snapshots.keys);

    var changed = false;
    // 1. Mark existing posts in store as saved
    for (final (i, post) in _store.indexed) {
      if (_savedPostIds.contains(post.id) && !post.isSaved) {
        _store[i] = post.copyWith(isSaved: true);
        changed = true;
      }
    }

    // 2. Functional hydration of missing snapshot posts in O(1) set lookup
    final existingIds = _store.map((p) => p.id).toSet();
    final missingPosts = snapshots.entries
        .where((entry) => !existingIds.contains(entry.key))
        .map((entry) => entry.value.copyWith(isSaved: true))
        .toList();

    if (missingPosts.isNotEmpty) {
      _store.addAll(missingPosts);
      changed = true;
    }
    if (changed) {
      _notify();
    }
  }

  /// Completes when the first bookmark hydration has finished.
  Future<void> ensureHydrated() => _hydrationFuture;

  /// The account whose bookmarks are currently loaded, if [adoptAccount] ran.
  String? get adoptedAccount => _adoptedAccount;

  /// Whether [postId] is currently marked as saved by the member.
  bool isPostSaved(String postId) => _savedPostIds.contains(postId);

  /// The in-memory row for [postId], if the feed has already loaded it.
  Post? findPost(String postId) {
    final index = _store.indexWhere((post) => post.id == postId);
    if (index == -1) return null;
    return _store[index];
  }

  /// Drops in-memory bookmarks and reloads the bucket for [accountId].
  ///
  /// The same account is a no-op so an auth rebuild does not flicker the feed.
  /// Pending reflections are removed by the cloud repository before this runs.
  @override
  Future<void> adoptAccount(String? accountId) async {
    final normalized = _normalizeAccount(accountId);
    if (_didAdopt && _adoptedAccount == normalized) return;
    await _hydrationFuture;
    _didAdopt = true;
    _adoptedAccount = normalized;
    _savedPostsStore.adoptAccount(normalized);
    _savedPostIds.clear();
    for (var i = 0; i < _store.length; i++) {
      if (_store[i].isSaved) {
        _store[i] = _store[i].copyWith(isSaved: false);
      }
    }
    await _hydrateSavedPosts();
    _notify();
  }

  /// Removes reflections that were waiting on a cloud write.
  void dropPendingPosts() {
    final before = _store.length;
    _store.removeWhere((post) => post.publishStatus == PostPublishStatus.pending);
    if (_store.length != before) _notify();
  }

  /// Local rows that still need a cloud write.
  List<Post> pendingPosts() => [
    for (final post in _store)
      if (post.publishStatus == PostPublishStatus.pending) post,
  ];

  /// Inserts or replaces [post] in the in-memory feed.
  void upsertLocal(Post post) {
    final index = _store.indexWhere((existing) => existing.id == post.id);
    if (index == -1) {
      _store.insert(0, post);
    } else {
      _store[index] = post;
    }
    _notify();
  }

  /// Puts a reflection back after a failed cloud delete, including its bookmark.
  Future<void> restoreDeletedPost(Post post) async {
    await _hydrationFuture;
    upsertLocal(post);
    if (!post.isSaved) return;
    _savedPostIds.add(post.id);
    await _savedPostsStore.persistToggle(
      postId: post.id,
      isSaved: true,
      allSavedIds: Set<String>.from(_savedPostIds),
      savedPosts: _store.where((row) => _savedPostIds.contains(row.id) || row.isSaved).toList(),
      toggledPost: post,
    );
  }

  /// Restores [post]'s bookmark into [accountId]'s bucket.
  ///
  /// When that account is no longer active, the current in-memory feed is left
  /// alone so a later member does not inherit the earlier member's row.
  Future<void> restoreBookmarkForAccount({required String? accountId, required Post post}) async {
    if (!post.isSaved) return;
    if (_didAdopt && _adoptedAccount == _normalizeAccount(accountId)) {
      await restoreDeletedPost(post);
      return;
    }
    await _savedPostsStore.persistSavedPostForAccount(accountId: accountId, post: post);
  }

  /// Drops posts in [spaceKey] that a successful cloud snapshot no longer has.
  ///
  /// Demo seeds, the weekly discussion post, and [pendingIds] stay. Other
  /// spaces stay. The weekly row is seeded on this device with a stable id,
  /// so a snapshot that has not stored it yet must not erase the thread.
  void retainAuthoritativeSpace({
    required String spaceKey,
    required Set<String> cloudIds,
    required Set<String> pendingIds,
  }) {
    final wanted = normalizeReflectionSpaceKey(spaceKey);
    final before = _store.length;
    _store.removeWhere((post) {
      if (normalizeReflectionSpaceKey(post.spaceKey) != wanted) return false;
      if (post.isDemo) return false;
      if (isWeeklyDiscussionPostId(post.id)) return false;
      if (post.publishStatus == PostPublishStatus.pending) return false;
      if (pendingIds.contains(post.id)) return false;
      return !cloudIds.contains(post.id);
    });
    if (_store.length != before) _notify();
  }

  /// Merges cloud rows into the local feed, preserving a local bookmark.
  void absorbCloudPosts(Iterable<Post> posts) {
    var changed = false;
    for (final raw in posts) {
      if (isStaleWeeklyDiscussionPost(raw)) {
        final index = _store.indexWhere((existing) => existing.id == raw.id);
        if (index != -1 && !_isSavedPost(_store[index])) {
          _store.removeAt(index);
          changed = true;
        }
        continue;
      }
      final incoming = _withReadableWeeklyBody(raw);
      final saved = _savedPostIds.contains(incoming.id) || incoming.isSaved;
      if (saved) _savedPostIds.add(incoming.id);
      final index = _store.indexWhere((existing) => existing.id == incoming.id);
      if (index == -1) {
        _store.add(incoming.copyWith(isSaved: saved, publishStatus: PostPublishStatus.confirmed));
        changed = true;
      } else {
        final existing = _store[index];
        final preferred = preferPost(
          existing,
          incoming.copyWith(isSaved: saved, publishStatus: PostPublishStatus.confirmed),
        );
        final merged = _withReadableWeeklyBody(
          preferred.copyWith(
            publishStatus: PostPublishStatus.confirmed,
            authorId: incoming.authorId ?? existing.authorId ?? preferred.authorId,
            isSaved: saved || existing.isSaved,
          ),
        );
        if (merged != existing || !_sameReactionCounts(merged.reactions, existing.reactions)) {
          _store[index] = merged;
          changed = true;
        }
      }
    }
    if (changed) _notify();
  }

  /// Keeps a weekly discussion row on the readable intro and numbered questions.
  ///
  /// A cloud copy of the same id can still carry the earlier URL dump. The
  /// feed paints from the study record, and the stored text matches it.
  Post _withReadableWeeklyBody(Post post) {
    final study = weeklyStudyForPost(post);
    if (study == null) return post;
    final body = weeklyDiscussionBody(study);
    return post.content == body ? post : post.copyWith(content: body);
  }

  /// Registers cloud reflections in the local store so bookmarking a live
  /// Firestore/Appwrite post works and streams into `Saved for Later`.
  void cacheExternalPosts(Iterable<Post> posts) {
    var changed = false;
    for (final incoming in posts) {
      final saved = _savedPostIds.contains(incoming.id) || incoming.isSaved;
      if (saved) {
        _savedPostIds.add(incoming.id);
      }
      final index = _store.indexWhere((p) => p.id == incoming.id);
      if (index == -1) {
        _store.add(incoming.copyWith(isSaved: saved));
        changed = true;
      } else {
        final existing = _store[index];
        if (existing.isSaved != saved) {
          _store[index] = existing.copyWith(isSaved: saved);
          changed = true;
        }
      }
    }
    if (changed) {
      _notify();
    }
  }

  void _seedInitialData() {
    final now = DateTime.now();
    _store.addAll([
      Post(
        id: '1',
        authorName: 'David M. (UK)',
        spaceKey: 'prayer',
        toneTag: '[Prayer Request]',
        content: 'Please pray for peace of mind this week. Transitioning to a new routine has been disorienting. Reminding myself that rest is spiritual.',
        timestamp: now.subtract(const Duration(minutes: 35)),
        reactions: {'pray': 6, 'peace': 4},
        isDemo: true,
      ),
      Post(
        id: '2',
        authorName: 'Elena R. (Colorado)',
        spaceKey: 'prayer',
        toneTag: '[Comfort Only]',
        content: 'Heavy sensory fatigue after errands today with fluorescent glare. Just needed to share in a safe room. No advice needed, just glad this quiet space exists.',
        timestamp: now.subtract(const Duration(hours: 2)),
        reactions: {'pray': 11, 'peace': 14},
        isDemo: true,
      ),
      Post(
        id: '3',
        authorName: 'Pastor Thomas (Melbourne)',
        spaceKey: 'study',
        toneTag: '[Question]',
        content: 'In Psalm 23, David reflects on "quiet waters." How does that specific imagery ground your mental peace during hectic workdays?',
        timestamp: now.subtract(const Duration(hours: 5)),
        reactions: {'pray': 5, 'peace': 8},
        isDemo: true,
      ),
      Post(
        id: '4',
        authorName: 'Nathan K. (Texas)',
        spaceKey: 'special_interests',
        toneTag: '[Autism & Faith Meme]',
        specialInterestTag: 'Church Acoustics',
        imageUrl: 'https://images.unsplash.com/photo-1543852786-1cf6624b9987?w=600&auto=format&fit=crop&q=80',
        content: 'When the pastor says "make a joyful noise unto the Lord" and my autistic brain starts calculating the sanctuary\'s 432Hz reverberation decay. Praise God for loop earplugs in worship! 😄🎧',
        timestamp: now.subtract(const Duration(minutes: 15)),
        reactions: {'pray': 4, 'peace': 8, 'relatable': 18},
        isDemo: true,
      ),
      Post(
        id: '5',
        authorName: 'Sarah L. (Oxford)',
        spaceKey: 'study',
        toneTag: '[Bible Deep-Dive]',
        specialInterestTag: 'Markan Chiasms',
        content: 'My special interest is literary chiasms in Mark. Did you know Mark 2:27 ("The Sabbath was made for man, not man for the Sabbath") is a perfect inverted parallel structure ABBA? Jesus loved systematic clarity!',
        timestamp: now.subtract(const Duration(hours: 1)),
        reactions: {'pray': 7, 'peace': 9, 'relatable': 14},
        isDemo: true,
      ),
      Post(
        id: '6',
        authorName: 'Belong Organizer (DFW)',
        spaceKey: 'start_here',
        toneTag: '[Welcome]',
        specialInterestTag: 'Neurodivergent Fellowship',
        content: 'Welcome to Belong on the Spectrum! Feel free to introduce yourself here at your own pace, share a favorite hobby or special interest, or simply read quietly.',
        timestamp: now.subtract(const Duration(minutes: 10)),
        reactions: {'pray': 9, 'peace': 12, 'encouraged': 15},
        isDemo: true,
      ),
      Post(
        id: '7',
        authorName: 'Hannah W. (Dallas)',
        spaceKey: 'general_chat',
        toneTag: '[Fellowship]',
        content: 'So grateful for a calm community space without flashing popups or algorithmic timelines. Wishing everyone a peaceful evening!',
        timestamp: now.subtract(const Duration(minutes: 25)),
        reactions: {'pray': 5, 'peace': 10},
        isDemo: true,
      ),
      Post(
        id: '8',
        authorName: 'Caleb T. (Fort Worth)',
        spaceKey: 'memes',
        toneTag: '[Autism & Faith Meme]',
        specialInterestTag: 'BiblicalMaps',
        imageUrl: 'https://images.unsplash.com/photo-1524995997946-a1c2e315a42f?w=600&auto=format&fit=crop&q=80',
        content: 'Me opening the back of my Bible to stare at Paul\'s 3rd Missionary Journey map for 45 minutes straight instead of making small talk in the lobby. 🗺️♾️',
        timestamp: now.subtract(const Duration(minutes: 40)),
        reactions: {'pray': 3, 'peace': 7, 'relatable': 22},
        isDemo: true,
      ),
      Post(
        id: '9',
        authorName: 'Rachel S. (Arlington)',
        spaceKey: 'resources_videos',
        toneTag: '[Resource]',
        specialInterestTag: 'Sensory Friendly Worship',
        content: 'Shared a calm 10-minute video guide on creating sensory-friendly church welcome bags and quiet rooms (caption transcript included, zero autoplay).',
        timestamp: now.subtract(const Duration(hours: 3)),
        reactions: {'pray': 4, 'peace': 9, 'encouraged': 11},
        isDemo: true,
      ),
      Post(
        id: '10',
        authorName: 'Belong Leadership',
        spaceKey: 'announcements',
        toneTag: '[Announcement]',
        specialInterestTag: 'Community Update',
        content: 'Welcome to the soft launch of Belong on the Spectrum! Our transition from Circle.so is underway. Feel free to explore spaces at your own pace.',
        timestamp: now.subtract(const Duration(hours: 1)),
        reactions: {'peace': 15, 'encouraged': 18},
        isDemo: true,
      ),
    ]);
    _notify();
  }

  void _notify() => _controller.add(List.unmodifiable(_store));

  /// In prod (`isDevMode: false`), inject read-only organizer anchors when a space is empty (#664).
  void _ensureOrganizerStartersForSpace(String spaceKey) {
    if (isDevMode || _suppressOrganizerStarters) return;
    final wanted = normalizeReflectionSpaceKey(spaceKey);
    final hasPosts = _store.any((p) => normalizeReflectionSpaceKey(p.spaceKey) == wanted);
    if (hasPosts) return;
    final starters = organizerStarterPostsForSpace(spaceKey);
    if (starters.isEmpty) return;
    _store.addAll(starters);
    _notify();
  }

  /// Inserts or refreshes the current week's discussion post.
  ///
  /// The id comes from the episode number, so a second load does not add a
  /// duplicate. A config edit for the same episode updates the text and keeps
  /// reactions. Repositories built with an explicit post list skip this so
  /// tests stay in control of their rows.
  void _ensureWeeklyDiscussion() {
    if (!kIsBemaBrand || _suppressOrganizerStarters) return;
    applyWeeklyDiscussionMaintenance();
  }

  bool _isSavedPost(Post post) => _savedPostIds.contains(post.id) || post.isSaved;

  /// Removes earlier weekly auto-posts from the public feed, keeping a saved
  /// snapshot so Saved for Later still has the bookmark.
  void _removeStaleWeeklyDiscussionRows() {
    final before = _store.length;
    _store.removeWhere((post) => isStaleWeeklyDiscussionPost(post) && !_isSavedPost(post));
    if (_store.length != before) _notify();
  }

  /// Refreshes this week's discussion row. If the live cloud copy uses a
  /// generated document id, keep that thread instead of inserting a second
  /// post for the same episode.
  void _upsertCurrentWeeklyDiscussion() {
    final post = weeklyDiscussionPost(currentBemaWeeklyStudy);
    var index = _store.indexWhere((existing) => existing.id == post.id);
    if (index == -1) {
      index = _store.indexWhere((existing) {
        final study = weeklyStudyForPost(existing);
        return study != null && study.episodeNumber == currentBemaWeeklyStudy.episodeNumber;
      });
    }
    if (index == -1) {
      _store.insert(0, post);
      _notify();
      return;
    }
    final existing = _store[index];
    if (existing.content == post.content &&
        existing.spaceKey == post.spaceKey &&
        existing.authorName == post.authorName &&
        existing.toneTag == post.toneTag) {
      return;
    }
    _store[index] = existing.copyWith(
      content: post.content,
      spaceKey: post.spaceKey,
      authorName: post.authorName,
      toneTag: post.toneTag,
    );
    _notify();
  }

  /// Visible for tests: [kIsBemaBrand] is compile-time, so widget tests that
  /// only override the brand provider call this directly.
  void applyWeeklyDiscussionMaintenance() {
    _removeStaleWeeklyDiscussionRows();
    _upsertCurrentWeeklyDiscussion();
  }

  @override
  Future<List<Post>> getPosts({required String spaceKey}) async {
    _ensureOrganizerStartersForSpace(spaceKey);
    _ensureWeeklyDiscussion();
    return _store.where((p) => p.spaceKey == spaceKey).toList();
  }

  @override
  Future<Post> createPost(Post post) async {
    _store.insert(0, post);
    _notify();
    return post;
  }

  @override
  Future<void> deletePost({required String postId}) async {
    await _hydrationFuture;
    final before = _store.length;
    _store.removeWhere((post) => post.id == postId);
    _savedPostIds.remove(postId);
    if (_store.length != before) _notify();
    await _savedPostsStore.persistToggle(
      postId: postId,
      isSaved: false,
      allSavedIds: Set<String>.from(_savedPostIds),
      savedPosts: _store.where((post) => _savedPostIds.contains(post.id) || post.isSaved).toList(),
    );
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final name = authorName.trim().toLowerCase();
    final uid = authorId?.trim() ?? '';
    if (name.isEmpty && uid.isEmpty) return 0;
    final before = _store.length;
    _store.removeWhere((post) {
      if (uid.isNotEmpty && post.authorId == uid) return true;
      return name.isNotEmpty && post.authorName.trim().toLowerCase() == name;
    });
    final removed = before - _store.length;
    if (removed > 0) _notify();
    return removed;
  }

  static bool _sameReactionCounts(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static String? _normalizeAccount(String? accountId) {
    final trimmed = accountId?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == 'guest') return null;
    return trimmed;
  }

  @override
  Future<void> addReaction({required String postId, required String reactionType}) =>
      toggleReaction(
        postId: postId,
        reactionType: reactionType,
        userId: 'current_user',
        displayName: 'Fellowship Member',
      );

  @override
  Future<void> toggleReaction({
    required String postId,
    required String reactionType,
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) async {
    final index = _store.indexWhere((p) => p.id == postId);
    if (index != -1) {
      final post = _store[index];
      final currentMembers = List<ReactionMember>.from(
        post.reactionMembers[reactionType] ?? const [],
      );
      final existingIndex = currentMembers.indexWhere((m) => m.userId == userId);

      final updatedReactionMembers = Map<String, List<ReactionMember>>.from(post.reactionMembers);
      final updatedReactions = Map<String, int>.from(post.reactions);

      if (existingIndex != -1) {
        // Toggle OFF: member already reacted -> remove them
        currentMembers.removeAt(existingIndex);
        final currentCount = updatedReactions[reactionType] ?? 1;
        updatedReactions[reactionType] = currentCount > 0 ? currentCount - 1 : 0;
      } else {
        // Toggle ON: member not in list -> add them
        currentMembers.add(
          ReactionMember(
            userId: userId,
            displayName: displayName,
            avatarUrl: avatarUrl,
            timestamp: DateTime.now(),
          ),
        );
        final currentCount = updatedReactions[reactionType] ?? 0;
        updatedReactions[reactionType] = currentCount + 1;
      }

      updatedReactionMembers[reactionType] = currentMembers;
      _store[index] = post.copyWith(
        reactions: updatedReactions,
        reactionMembers: updatedReactionMembers,
      );
      _notify();
    }
  }

  /// Sets whether [userId] currently holds [reactionType], without flipping.
  ///
  /// Turning a reaction off lowers the stored count by one even when the
  /// member list was empty, which is how a cloud row looks after a restart.
  /// The count does not drop below zero.
  void setReactionActive({
    required String postId,
    required String reactionType,
    required String userId,
    required String displayName,
    required bool active,
    String? avatarUrl,
  }) {
    final index = _store.indexWhere((post) => post.id == postId);
    if (index == -1) return;
    final post = _store[index];
    final currentMembers = List<ReactionMember>.from(
      post.reactionMembers[reactionType] ?? const [],
    );
    final existingIndex = currentMembers.indexWhere((member) => member.userId == userId);
    final counts = Map<String, int>.from(post.reactions);
    final members = Map<String, List<ReactionMember>>.from(post.reactionMembers);
    var changed = false;

    if (active) {
      if (existingIndex == -1) {
        currentMembers.add(
          ReactionMember(
            userId: userId,
            displayName: displayName,
            avatarUrl: avatarUrl,
            timestamp: DateTime.now(),
          ),
        );
        counts[reactionType] = (counts[reactionType] ?? 0) + 1;
        changed = true;
      }
    } else if (existingIndex != -1 || (counts[reactionType] ?? 0) > 0) {
      if (existingIndex != -1) currentMembers.removeAt(existingIndex);
      final currentCount = counts[reactionType] ?? 0;
      if (currentCount > 0) counts[reactionType] = currentCount - 1;
      changed = true;
    }

    if (!changed) return;
    members[reactionType] = currentMembers;
    _store[index] = post.copyWith(reactions: counts, reactionMembers: members);
    _notify();
  }

  @override
  Stream<List<Post>> watchPosts({required String spaceKey}) =>
      _watchWhere((post) => post.spaceKey == spaceKey, ensureStarterSpaceKey: spaceKey);

  @override
  Future<List<Post>> getPostsByAuthor({required String authorName}) async =>
      _store.where((p) => _matchesAuthor(p.authorName, authorName)).toList();

  @override
  Stream<List<Post>> watchPostsByAuthor({required String authorName}) =>
      _watchWhere((post) => _matchesAuthor(post.authorName, authorName));

  @override
  Future<void> toggleSavePost({required String postId}) async {
    await _hydrationFuture;
    final isCurrentlySaved = _savedPostIds.contains(postId);
    if (isCurrentlySaved) {
      _savedPostIds.remove(postId);
    } else {
      _savedPostIds.add(postId);
    }

    Post? toggledPost;
    final index = _store.indexWhere((p) => p.id == postId);
    if (index != -1) {
      final updated = _store[index].copyWith(isSaved: !isCurrentlySaved);
      _store[index] = updated;
      toggledPost = updated;
    }
    _notify();

    final currentSaved = _store.where((p) => _savedPostIds.contains(p.id) || p.isSaved).toList();
    await _savedPostsStore.persistToggle(
      postId: postId,
      isSaved: !isCurrentlySaved,
      allSavedIds: Set<String>.from(_savedPostIds),
      savedPosts: currentSaved,
      toggledPost: toggledPost,
    );
  }

  @override
  Future<List<Post>> getSavedPosts() async {
    await _hydrationFuture;
    return _store
        .where((p) => _savedPostIds.contains(p.id) || p.isSaved)
        .map((p) => p.isSaved ? p : p.copyWith(isSaved: true))
        .toList();
  }

  @override
  Stream<List<Post>> watchSavedPosts() => _watchWhere(
    (post) => _savedPostIds.contains(post.id) || post.isSaved,
    transform: (post) => post.isSaved ? post : post.copyWith(isSaved: true),
  );

  /// Each listener gets the current rows immediately, then later edits.
  ///
  /// A single-subscription generator wrapped in [Stream.asBroadcastStream]
  /// drops that first snapshot for anyone who subscribes after the first
  /// listener has already canceled.
  Stream<List<Post>> _watchWhere(
    bool Function(Post post) include, {
    Post Function(Post post)? transform,
    String? ensureStarterSpaceKey,
  }) => Stream<List<Post>>.multi((controller) {
    if (ensureStarterSpaceKey != null) {
      _ensureOrganizerStartersForSpace(ensureStarterSpaceKey);
      _ensureWeeklyDiscussion();
    }
    List<Post> mapPosts(Iterable<Post> source) {
      final filtered = source.where(include);
      return transform == null ? filtered.toList() : filtered.map(transform).toList();
    }

    controller.add(mapPosts(_store));
    final subscription = _controller.stream.listen((posts) {
      if (!controller.hasListener) return;
      controller.add(mapPosts(posts));
    });
    controller.onCancel = subscription.cancel;
  });

  static bool _matchesAuthor(String postAuthor, String targetAuthor) {
    final a = postAuthor.trim().toLowerCase();
    final b = targetAuthor.trim().toLowerCase();
    if (a == b) return true;
    final aFirst = a.split(RegExp(r'[\s(]')).first;
    final bFirst = b.split(RegExp(r'[\s(]')).first;
    if (aFirst.isNotEmpty && bFirst.isNotEmpty && aFirst == bFirst) return true;
    return a.contains(b) || b.contains(a);
  }

  @override
  Future<String?> getQuietDigest({required String spaceKey}) async {
    if (spaceKey.trim().toLowerCase() == 'saved_for_later') {
      final saved = await getSavedPosts();
      if (saved.isEmpty) {
        return 'Your private reading room • Tap the bookmark icon on any reflection to save it here for quiet contemplation.';
      }
      final noun = saved.length == 1 ? 'reflection' : 'reflections';
      return 'Private sanctuary • ${saved.length} saved $noun kept for quiet, unhurried reading.';
    }
    final posts = _store.where((p) => p.spaceKey == spaceKey).toList();
    if (posts.isEmpty) {
      return 'A quiet, unhurried space awaiting the first community reflection.';
    }
    final totalReactions = posts.fold<int>(
      0,
      (sum, p) => sum + p.reactions.values.fold<int>(0, (a, b) => a + b),
    );
    return 'Gathered in peace • ${posts.length} reflections shared with $totalReactions care affirmations.';
  }
}
