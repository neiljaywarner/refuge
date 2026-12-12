import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/preview_mode_override.dart';
import '../../account_deletion/data/account_deletion_provider.dart';
import '../../account_deletion/domain/account_deletion_exception.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_session.dart';
import '../../branding/domain/community_brand_config.dart';
import '../data/member_directory_store.dart';
import '../data/member_profile_cloud_store.dart';
import '../data/profile_storage_service.dart';

/// Represents the signed-in community member's profile and Stage 1 ("Any Auth")
/// session state (#23, #26), backed by the pluggable [AuthRepository] (#52, ADR-0009).
@immutable
class MemberProfile {
  const MemberProfile({
    required this.displayName,
    required this.email,
    required this.bio,
    required this.comfortBadges,
    required this.isSignedIn,
    this.userId = '',
    this.authMethod = 'guest',
    this.icocChurchAffiliation,
    this.tagline,
    this.avatarUrl,
  });

  const MemberProfile.guest()
    : displayName = 'Fellowship Member',
      email = '',
      bio = 'Exploring Belong on the Spectrum',
      comfortBadges = const ['Literal communication appreciated'],
      isSignedIn = false,
      userId = 'guest',
      authMethod = 'guest',
      icocChurchAffiliation = null,
      tagline = 'Exploring Belong on the Spectrum',
      avatarUrl = null;

  final String displayName;
  final String email;
  final String bio;
  final List<String> comfortBadges;
  final bool isSignedIn;

  /// Auth session id. Empty until a session is applied. Guests use `guest`.
  final String userId;
  final String authMethod;
  final String? icocChurchAffiliation;
  final String? tagline;
  final String? avatarUrl;

  /// Effective tagline for community display.
  String get effectiveTagline => (tagline != null && tagline!.trim().isNotEmpty)
      ? tagline!
      : (bio.isNotEmpty ? bio : 'Fellowship member');

  /// Returns true if the member has confirmed affiliation with an ICOC church congregation.
  bool get isIcocMember =>
      icocChurchAffiliation != null &&
      icocChurchAffiliation!.trim().isNotEmpty &&
      icocChurchAffiliation != 'I am not a member of an ICOC church' &&
      icocChurchAffiliation != 'I am not a member of this fellowship';

  /// Returns true when [displayName] is still the generic placeholder rather than a custom name.
  bool get hasDefaultDisplayName =>
      displayName.trim().isEmpty || displayName.trim() == 'Fellowship Member';

  /// True when the stored name is still a brand placeholder (including legacy fellowship text on BEMA).
  bool isPlaceholderDisplayName(CommunityBrandConfig brand) {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return true;
    if (trimmed == 'Fellowship Member') return true;
    return trimmed == brand.defaultMemberDisplayName;
  }

  /// Title line for profile surfaces (dialog header, accessibility).
  String profileDialogTitle(CommunityBrandConfig brand) {
    if (!isSignedIn) return 'Member Profile & Sign-In';
    if (isPlaceholderDisplayName(brand)) return brand.defaultMemberDisplayName;
    return displayName;
  }

  /// Avatar initials respecting brand placeholder copy.
  String avatarInitials(CommunityBrandConfig brand) {
    if (isPlaceholderDisplayName(brand)) {
      return brand.isBema ? 'M' : initials;
    }
    return initials;
  }

  /// Member's first name extracted from [displayName], or empty if still on the default placeholder.
  String get firstName {
    if (hasDefaultDisplayName) return '';
    final parts = displayName.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? '' : parts.first;
  }

  /// Member's last name (remaining tokens after [firstName]), or empty if single-word/default.
  String get lastName {
    if (hasDefaultDisplayName) return '';
    final parts = displayName.trim().split(RegExp(r'\s+'));
    return parts.length <= 1 ? '' : parts.skip(1).join(' ');
  }

  /// Extracts a 1- or 2-letter uppercase monogram initial string for avatars.
  ///
  /// Examples:
  /// - "Marty Organizer" -> "MO"
  /// - "Neil" -> "N"
  /// - "Dr. Grace Hopper" -> "GH"
  /// - "" or whitespace -> "B" (Default monogram for a "Belong" community member)
  String get initials {
    final cleaned = displayName.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
    final parts = cleaned
        .split(RegExp(r'\s+'))
        .map((p) => p.replaceAll(RegExp(r'^[^a-zA-Z0-9]+|[^a-zA-Z0-9]+$'), ''))
        .where((p) => p.isNotEmpty)
        .where((p) => !isHonorificToken(p))
        .toList();
    return switch (parts) {
      [] => 'B', // Default 'B' monogram for Belong fellowship members
      [final single] => single[0].toUpperCase(),
      [final first, ..., final last] => '${first[0]}${last[0]}'.toUpperCase(),
    };
  }

  /// Skips title tokens like `Dr.` when forming fellowship monograms.
  static bool isHonorificToken(String token) =>
      RegExp(r'^(dr|mr|mrs|ms|miss|prof)\.?$', caseSensitive: false).hasMatch(token);

  MemberProfile copyWith({
    String? userId,
    String? displayName,
    String? email,
    String? bio,
    List<String>? comfortBadges,
    bool? isSignedIn,
    String? authMethod,
    String? icocChurchAffiliation,
    String? tagline,
    String? avatarUrl,
  }) => MemberProfile(
    userId: userId ?? this.userId,
    displayName: displayName ?? this.displayName,
    email: email ?? this.email,
    bio: bio ?? this.bio,
    comfortBadges: comfortBadges ?? this.comfortBadges,
    isSignedIn: isSignedIn ?? this.isSignedIn,
    authMethod: authMethod ?? this.authMethod,
    icocChurchAffiliation: icocChurchAffiliation ?? this.icocChurchAffiliation,
    tagline: tagline ?? this.tagline,
    avatarUrl: avatarUrl ?? this.avatarUrl,
  );
}

class MemberProfileNotifier extends Notifier<MemberProfile> {
  StreamSubscription<AuthSession>? _sub;
  static MemberProfile? _persistedProfile;
  Future<void>? _publishFlight;
  Future<void> _cloudFlight = Future<void>.value();
  bool _disposed = false;

  /// Completes after a reload has read `users/{uid}` for church and preview.
  Future<void> get cloudHydration => _cloudFlight;

  /// Set while [signOut] is draining auth events that were already queued.
  ///
  /// Those events arrive on a later microtask. Leaving the latch set after
  /// sign-out returns drops the next Firebase UI sign-in, so it is cleared
  /// once the auth backend has signed out.
  bool _explicitlySignedOut = false;

  MemberProfile _profileFor(AuthSession session) {
    final persisted = _persistedProfile;
    return MemberProfile(
      userId: session.userId,
      displayName: session.displayName.isNotEmpty && session.displayName != 'Fellowship Member'
          ? session.displayName
          : (persisted?.displayName ?? session.displayName),
      email: session.email.isNotEmpty ? session.email : (persisted?.email ?? session.email),
      bio: session.bio.isNotEmpty ? session.bio : (persisted?.bio ?? session.bio),
      comfortBadges: session.comfortBadges.isNotEmpty
          ? session.comfortBadges
          : (persisted?.comfortBadges ?? session.comfortBadges),
      isSignedIn: session.isSignedIn,
      authMethod: session.authMethod,
      icocChurchAffiliation:
          _presentChurch(session.icocChurchAffiliation) ??
          _presentChurch(persisted?.icocChurchAffiliation),
      avatarUrl: session.photoUrl ?? persisted?.avatarUrl,
    );
  }

  void _publishDirectory(MemberProfile profile) {
    if (!profile.isSignedIn || profile.userId.isEmpty || profile.userId == 'guest') {
      return;
    }
    final flight = () async {
      final blocked = await ref
          .read(accountDeletionRepositoryProvider)
          .isSignInBlocked(profile.userId);
      if (blocked) return;
      await ref
          .read(memberDirectoryStoreProvider)
          .publishSignedInMember(
            uid: profile.userId,
            displayName: profile.displayName,
            email: profile.email,
            tagline: profile.effectiveTagline,
          );
    }().timeout(const Duration(seconds: 8));
    _publishFlight = flight;
    unawaited(
      flight.then(
        (_) {
          if (identical(_publishFlight, flight)) _publishFlight = null;
        },
        onError: (_, _) {
          if (identical(_publishFlight, flight)) _publishFlight = null;
        },
      ),
    );
  }

  @override
  MemberProfile build() {
    _disposed = false;
    if (_explicitlySignedOut) {
      _persistedProfile = null;
    } else {
      // Reconcile with storage on every build so a cleared session file does
      // not leave a stale in-memory profile looking signed in.
      final local = ProfileStorageService.instance.load();
      if (local != null && local['displayName'] != null) {
        _persistedProfile = MemberProfile(
          displayName: local['displayName'] as String? ?? 'Fellowship Member',
          email: local['email'] as String? ?? '',
          bio: local['bio'] as String? ?? '',
          comfortBadges:
              (local['comfortBadges'] as List<dynamic>?)?.cast<String>() ??
              const ['Literal communication appreciated'],
          isSignedIn: true,
          authMethod: 'persisted_storage',
          icocChurchAffiliation: local['icocChurchAffiliation'] as String?,
          userId: local['userId'] as String? ?? _persistedProfile?.userId ?? '',
          avatarUrl: local['avatarUrl'] as String? ?? _persistedProfile?.avatarUrl,
          tagline: _persistedProfile?.tagline,
        );
      } else {
        _persistedProfile = null;
      }
    }

    final repo = ref.watch(authRepositoryProvider);
    _sub?.cancel();
    _sub = repo.authStateChanges().listen((session) {
      if (_explicitlySignedOut) {
        _persistedProfile = null;
        state = const MemberProfile.guest();
        return;
      }
      if (session.isSignedIn) {
        state = _profileFor(session);
        _persistedProfile = state;
        _publishDirectory(state);
        _scheduleHydration(state);
      } else if (_persistedProfile != null && _persistedProfile!.isSignedIn) {
        state = _persistedProfile!;
      } else {
        state = const MemberProfile.guest();
      }
    });
    ref.onDispose(() {
      _disposed = true;
      _sub?.cancel();
    });

    final session = repo.currentSession();
    final MemberProfile initial;
    if (!_explicitlySignedOut && session.isSignedIn) {
      final effective = _profileFor(session);
      _persistedProfile = effective;
      initial = effective;
    } else if (!_explicitlySignedOut &&
        _persistedProfile != null &&
        _persistedProfile!.isSignedIn) {
      initial = _persistedProfile!;
    } else {
      initial = const MemberProfile.guest();
    }
    _scheduleHydration(initial);
    return initial;
  }

  /// Reads `users/{uid}` after the member becomes signed in, including when
  /// [build] first ran as a guest and Auth signed in later.
  void _scheduleHydration(MemberProfile profile) {
    if (_disposed) return;
    _cloudFlight = _hydrateCloud(profile, () => _disposed);
  }

  /// Restores the preview switch from local storage, then fills church and
  /// preview from `users/{uid}` when this device does not already have them.
  Future<void> _hydrateCloud(MemberProfile initial, bool Function() disposed) async {
    await Future<void>.value();
    if (disposed() || _explicitlySignedOut) return;
    _applyStoredPreview();
    if (!initial.isSignedIn || initial.userId.isEmpty || initial.userId == 'guest') {
      return;
    }
    MemberProfileCloudFields? cloud;
    try {
      cloud = await ProfileStorageService.cloudStore.load(initial.userId);
    } catch (_) {
      return;
    }
    if (disposed() || _explicitlySignedOut || cloud == null) return;
    if (state.userId != initial.userId || !state.isSignedIn) return;

    final cloudChurch = _presentChurch(cloud.icocChurchAffiliation);
    if (_presentChurch(state.icocChurchAffiliation) == null && cloudChurch != null) {
      state = state.copyWith(icocChurchAffiliation: cloudChurch);
      _persistedProfile = state;
      // Local only. Auth fills bio and badges with defaults, and a cloud merge
      // here would replace the member's saved copy of those fields.
      ProfileStorageService.instance.save(
        displayName: state.displayName,
        email: state.email,
        userId: state.userId,
        bio: state.bio,
        icocChurchAffiliation: state.icocChurchAffiliation,
        comfortBadges: state.comfortBadges,
        avatarUrl: state.avatarUrl,
        syncCloud: false,
      );
    }
    if (disposed()) return;
    if (ref.read(previewModeUserOverrideProvider) == null && cloud.previewFeaturesEnabled != null) {
      ref.read(previewModeUserOverrideProvider.notifier).state = cloud.previewFeaturesEnabled;
      ProfileStorageService.instance.persistPreviewFeatures(
        cloud.previewFeaturesEnabled!,
        userId: state.userId,
      );
    }
  }

  void _applyStoredPreview() {
    if (ref.read(previewModeUserOverrideProvider) != null) return;
    final stored = ProfileStorageService.instance
        .load()?[ProfileStorageService.previewFeaturesEnabledKey];
    if (stored is bool) {
      ref.read(previewModeUserOverrideProvider.notifier).state = stored;
    }
  }

  /// Saves the experimental preview switch without a church answer.
  void persistPreviewFeatures(bool enabled) {
    ref.read(previewModeUserOverrideProvider.notifier).state = enabled;
    final uid = state.isSignedIn && state.userId.isNotEmpty && state.userId != 'guest'
        ? state.userId
        : null;
    ProfileStorageService.instance.persistPreviewFeatures(enabled, userId: uid);
  }

  void signIn({
    required String displayName,
    required String email,
    String? bio,
    List<String>? comfortBadges,
    String? icocChurchAffiliation,
  }) {
    final repo = ref.read(authRepositoryProvider);
    final session = repo.signInWithEmailAndName(
      displayName: displayName,
      email: email,
      bio: bio ?? state.bio,
      comfortBadges: comfortBadges ?? state.comfortBadges,
      icocChurchAffiliation: icocChurchAffiliation ?? state.icocChurchAffiliation,
    );
    _applySession(session);
  }

  Future<void> signInWithPassword({required String email, required String password}) async {
    final repo = ref.read(authRepositoryProvider);
    final session = await repo.signInWithPassword(email: email, password: password);
    _applySession(session);
  }

  Future<void> registerWithPassword({
    required String email,
    required String password,
    required String displayName,
    String? bio,
    List<String>? comfortBadges,
    required String icocChurchAffiliation,
  }) async {
    final repo = ref.read(authRepositoryProvider);
    final session = await repo.registerWithPassword(
      email: email,
      password: password,
      displayName: displayName,
      bio: bio ?? state.bio,
      comfortBadges: comfortBadges ?? state.comfortBadges,
      icocChurchAffiliation: icocChurchAffiliation,
    );
    _applySession(session);
  }

  Future<void> sendMagicLink({required String email, String? redirectUrl}) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.sendMagicLink(email: email, redirectUrl: redirectUrl);
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.sendPasswordResetEmail(email: email);
  }

  Future<void> signInWithMagicLink({required String email, required String emailLink}) async {
    final repo = ref.read(authRepositoryProvider);
    final session = await repo.signInWithMagicLink(email: email, emailLink: emailLink);
    _applySession(session);
  }

  void signInWithOAuth(String provider) {
    final repo = ref.read(authRepositoryProvider);
    final session = repo.signInWithOAuthProvider(provider);
    _applySession(session);
  }

  void _applySession(AuthSession session) {
    if (session.isSignedIn) {
      _explicitlySignedOut = false;
    }
    state = MemberProfile(
      userId: session.userId,
      displayName: session.displayName,
      email: session.email,
      bio: session.bio,
      comfortBadges: session.comfortBadges,
      isSignedIn: session.isSignedIn,
      authMethod: session.authMethod,
      icocChurchAffiliation: session.icocChurchAffiliation,
      avatarUrl: session.photoUrl,
    );
    if (session.isSignedIn) {
      final preservedAvatar = session.photoUrl ?? state.avatarUrl ?? _persistedProfile?.avatarUrl;
      state = state.copyWith(avatarUrl: preservedAvatar);
      _persistedProfile = state;
      ProfileStorageService.instance.save(
        displayName: state.displayName,
        email: state.email,
        userId: state.userId,
        bio: state.bio,
        icocChurchAffiliation: state.icocChurchAffiliation,
        comfortBadges: state.comfortBadges,
        avatarUrl: state.avatarUrl,
      );
      _publishDirectory(state);
      _scheduleHydration(state);
    } else {
      _persistedProfile = null;
      ProfileStorageService.instance.clear();
    }
  }

  /// Updates the signed-in display name without starting a new auth session (#663).
  void saveCommunityName({required String displayName, String? icocChurchAffiliation}) {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty || trimmed == 'Fellowship Member') return;
    state = state.copyWith(displayName: trimmed, icocChurchAffiliation: icocChurchAffiliation);
    _persistedProfile = state;
    if (state.isSignedIn) {
      ProfileStorageService.instance.save(
        displayName: state.displayName,
        email: state.email,
        userId: state.userId,
        bio: state.bio,
        icocChurchAffiliation: state.icocChurchAffiliation,
        comfortBadges: state.comfortBadges,
        avatarUrl: state.avatarUrl,
      );
      _publishDirectory(state);
    }
    try {
      fb_auth.FirebaseAuth.instance.currentUser?.updateDisplayName(trimmed);
    } catch (_) {}
  }

  void setAvatarUrl(String? url) {
    state = MemberProfile(
      userId: state.userId,
      displayName: state.displayName,
      email: state.email,
      bio: state.bio,
      comfortBadges: state.comfortBadges,
      isSignedIn: state.isSignedIn,
      authMethod: state.authMethod,
      icocChurchAffiliation: state.icocChurchAffiliation,
      tagline: state.tagline,
      avatarUrl: url,
    );
    _persistedProfile = state;
    if (state.isSignedIn) {
      ProfileStorageService.instance.save(
        displayName: state.displayName,
        email: state.email,
        userId: state.userId,
        bio: state.bio,
        icocChurchAffiliation: state.icocChurchAffiliation,
        comfortBadges: state.comfortBadges,
        avatarUrl: url ?? '',
      );
    } else {
      try {
        fb_auth.FirebaseAuth.instance.currentUser?.updatePhotoURL(url);
      } catch (_) {}
    }
  }

  Future<void> signOut() async {
    // Guest state is applied before the first await so callers that do not
    // wait still observe a signed-out profile. Auth sign-out runs before
    // directory publish so a new sign-in is not undone by this method.
    _explicitlySignedOut = true;
    final pending = _publishFlight;
    _persistedProfile = null;
    ProfileStorageService.instance.clear();
    state = const MemberProfile.guest();
    ref.read(previewModeUserOverrideProvider.notifier).state = null;

    await ref.read(authRepositoryProvider).signOut();
    if (!_explicitlySignedOut) return;

    // Broadcast auth events are delivered one per microtask, and the next
    // event is scheduled only after the previous one is delivered. Drain the
    // queue that already existed when sign-out started before accepting a
    // later sign-in.
    for (var i = 0; i < 8; i++) {
      await Future<void>.microtask(() {});
      if (!_explicitlySignedOut) return;
    }
    _explicitlySignedOut = false;

    final session = ref.read(authRepositoryProvider).currentSession();
    if (session.isSignedIn) {
      _applySession(session);
    } else {
      _persistedProfile = null;
      ProfileStorageService.instance.clear();
      state = const MemberProfile.guest();
    }

    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
  }

  /// Republishes the directory when a tombstone is cleared but Firebase Auth
  /// did not emit a new session (for example after RESTORE on the gate).
  void publishDirectoryAfterRestore() {
    if (!state.isSignedIn || state.userId.isEmpty || state.userId == 'guest') {
      return;
    }
    _publishDirectory(state);
  }

  /// Deletes the signed-in account (including full Firebase Auth deletion when
  /// backed by a live Firebase user), then signs out on this device.
  ///
  /// Throws [AccountDeletionException] when confirmation, auth, or a backend
  /// write fails. The caller should stay on the confirm dialog in that case.
  Future<void> deleteMyAccount() async {
    final session = ref.read(authRepositoryProvider).currentSession();
    await ref
        .read(accountDeletionRepositoryProvider)
        .softDeleteSelf(
          userId: session.isSignedIn ? session.userId : '',
          displayName: state.displayName,
          email: session.email.isNotEmpty ? session.email : state.email,
          confirmed: true,
        );
    try {
      await fb_auth.FirebaseAuth.instance.currentUser?.delete();
    } catch (_) {}
    await signOut();
  }
}

/// Blank Auth church must not hide a stored answer. Auth has no church field.
String? _presentChurch(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

final memberProfileProvider = NotifierProvider<MemberProfileNotifier, MemberProfile>(
  MemberProfileNotifier.new,
);

/// Alias provider for backwards compatibility and clean semantic naming.
final currentUserProfileProvider = memberProfileProvider;
