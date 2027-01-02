import 'package:firebase_auth/firebase_auth.dart' as fb_auth hide EmailAuthProvider;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_ui_auth/firebase_ui_auth.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';

import '../../../core/config/preview_mode_provider.dart';
import '../../../core/presentation/system_insets.dart';
import '../../account_deletion/presentation/delete_my_account_dialog.dart';
import 'experimental_preview_dialog.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../domain/member_profile.dart';
import 'avatar_picker_sheet.dart';

/// Composable Belong avatar widget with camera badge that opens [AvatarPickerSheet].
///
/// Can be embedded in [MemberProfileDialog] or passed as `avatar:` to
/// `firebase_ui_auth`'s [ProfileScreen].
class RefugeEditableAvatar extends ConsumerWidget {
  const RefugeEditableAvatar({super.key, this.radius = 20});

  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(memberProfileProvider);
    final hasPhoto = profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty;

    return Tooltip(
      message: 'Change profile avatar',
      child: Semantics(
        identifier: 'edit_avatar_button',
        button: true,
        label: 'Change profile avatar',
        child: InkWell(
          key: const Key('edit_avatar_button'),
          borderRadius: .circular(999),
          onTap: () => AvatarPickerSheet.show(context),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: radius,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                backgroundImage: hasPhoto ? NetworkImage(profile.avatarUrl!) : null,
                onBackgroundImageError: hasPhoto ? (_, _) {} : null,
                child: !hasPhoto
                    ? Text(
                        profile.initials,
                        style: TextStyle(
                          fontSize: radius * 0.65,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      )
                    : null,
              ),
              Positioned(
                bottom: -2,
                right: -2,
                child: Container(
                  padding: const .all(3.5),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Theme.of(context).cardColor, width: 1.5),
                  ),
                  child: Icon(Icons.camera_alt, size: radius * 0.45, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Upper-right Member Profile Dialog combining Belong fellowship fields
/// (Avatar, First/Last Name, ICOC Church Affiliation, Bio) with composable
/// `firebase_ui_auth` account management (#23, #26, #35, #672).
class MemberProfileDialog extends ConsumerWidget {
  const MemberProfileDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog<void>(context: context, builder: (_) => const MemberProfileDialog());

  static bool _isSystemDefaultBio(String bio) {
    final trimmed = bio.trim();
    return trimmed.isEmpty ||
        trimmed == 'Verified Member of Belong on the Spectrum' ||
        trimmed == 'Exploring Belong on the Spectrum';
  }

  static fb_auth.FirebaseAuth? _liveFirebaseAuthWithUser() {
    try {
      if (Firebase.apps.isEmpty) return null;
      final auth = fb_auth.FirebaseAuth.instance;
      return auth.currentUser != null ? auth : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(communityBrandConfigProvider);
    final profile = ref.watch(memberProfileProvider);
    final liveAuth = _liveFirebaseAuthWithUser();

    return RefugeProfileEditForm(
      initial: RefugeProfileDraft(
        firstName: profile.firstName,
        lastName: profile.lastName,
        email: profile.email,
        bio: _isSystemDefaultBio(profile.bio) ? '' : profile.bio,
        affiliation: profile.icocChurchAffiliation ?? '',
      ),
      isSignedIn: profile.isSignedIn,
      displayName: profile.displayName,
      avatar: const RefugeEditableAvatar(radius: 20),
      affiliation: RefugeAffiliationConfig(
        enabled: brand.enableFellowshipAffiliationField,
        prompt: brand.fellowshipAffiliationPrompt,
        options: brand.fellowshipAffiliationOptions,
        nonMemberOption: brand.fellowshipNonMemberOption,
        requiredError: 'Please select which ICOC church you attend, or choose "I am not a member of an ICOC church".',
        helpText: 'Required: Confirms whether you are part of our church fellowship or a welcoming visitor.',
      ),
      signedOutSubtitle: 'Complete your fellowship profile',
      bioLabel: brand.isBema ? 'About you' : 'Bio / Note to Fellowship',
      insetPadding: SystemInsets.dialogInsetPadding(MediaQuery.of(context)),
      onSignOut: () => ref.read(memberProfileProvider.notifier).signOut(),
      onSave: (draft) {
        final combinedName = [
          draft.firstName,
          draft.lastName,
        ].where((part) => part.isNotEmpty).join(' ');
        ref
            .read(memberProfileProvider.notifier)
            .signIn(
              displayName: combinedName.isNotEmpty ? combinedName : profile.displayName,
              email: draft.email.isNotEmpty ? draft.email : profile.email,
              bio: draft.bio.isNotEmpty ? draft.bio : profile.bio,
              icocChurchAffiliation: draft.affiliation,
            );
      },
      extraSections: [
        if (!brand.isBema) ...[
          const Divider(height: 10),
          Consumer(
            builder: (context, ref, _) {
              final isPreview = ref.watch(previewFeaturesEnabledProvider);
              return SwitchListTile.adaptive(
                key: const Key('preview_mode_switch'),
                contentPadding: .zero,
                dense: MediaQuery.textScalerOf(context).scale(1) <= 1.15,
                title: const Text(
                  '🧪 Experimental Preview Features',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Show early, experimental features still being tested.',
                  style: TextStyle(fontSize: 10.5),
                ),
                value: isPreview,
                onChanged: (val) {
                  ref.read(memberProfileProvider.notifier).persistPreviewFeatures(val);
                  if (val) ExperimentalPreviewDialog.show(context);
                },
              );
            },
          ),
        ],
        if (profile.isSignedIn) ...[
          SizedBox(height: brand.isBema ? 28 : 4),
          if (liveAuth != null)
            FirebaseUIActions(
              actions: [
                AccountDeletedAction((ctx, _) async {
                  await ref.read(memberProfileProvider.notifier).signOut();
                  if (ctx.mounted && Navigator.of(ctx).canPop()) {
                    Navigator.of(ctx).pop();
                  }
                }),
                SignedOutAction((ctx) async {
                  await ref.read(memberProfileProvider.notifier).signOut();
                  if (ctx.mounted && Navigator.of(ctx).canPop()) {
                    Navigator.of(ctx).pop();
                  }
                }),
              ],
              child: Align(
                alignment: Alignment.centerLeft,
                child: Theme(
                  data: Theme.of(context).copyWith(
                    colorScheme: Theme.of(context).colorScheme
                        .copyWith(onError: Theme.of(context).colorScheme.error),
                  ),
                  child: DeleteAccountButton(
                    key: const Key('delete_my_account_button'),
                    auth: liveAuth,
                    variant: ButtonVariant.text,
                    showDeleteConfirmationDialog: true,
                    onSignInRequired: () => showReauthenticateDialog(
                      context: context,
                      providers: [EmailAuthProvider()],
                      auth: liveAuth,
                      onSignedIn: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('delete_my_account_button'),
                onPressed: () => DeleteMyAccountDialog.show(context),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                  padding: const .symmetric(horizontal: 8, vertical: 4),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete account'),
              ),
            ),
        ],
      ],
    );
  }
}
