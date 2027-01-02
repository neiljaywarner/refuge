import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';

import '../../../core/config/app_flavor.dart';
import '../../admin/data/admin_banning_repository.dart';
import '../../admin/domain/ban_standing.dart';
import '../../admin/domain/soft_deleted_user.dart';
import '../../messages/domain/message_recipient.dart';
import '../../messages/presentation/refuge_messages_view.dart';
import '../data/member_directory_store.dart';
import '../domain/member_profile.dart';
import 'member_profile_sheet.dart';
import 'other_member_profile_dialog.dart';

/// Predefined representative / dummy fellowship members in dev environment
/// demonstrating community profiles, special interests, and ICOC church affiliations.
class DevFellowshipMember extends RefugeDirectoryMember {
  const DevFellowshipMember({
    required super.name,
    required super.role,
    required super.bio,
    required String churchAffiliation,
    required bool isIcocMember,
    required super.comfortBadges,
    super.tagline,
    super.accountId,
    super.handle,
  }) : super(affiliation: churchAffiliation, isAffiliated: isIcocMember);

  String get churchAffiliation => affiliation;
  bool get isIcocMember => isAffiliated;

  @override
  String get fallbackInitial => 'B';
}

/// True when [query] matches the member's name, tagline, or public handle.
bool memberMatchesPickerQuery(DevFellowshipMember member, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final handle = (member.handle ?? '').toLowerCase();
  return member.name.toLowerCase().contains(q) ||
      member.effectiveTagline.toLowerCase().contains(q) ||
      (handle.isNotEmpty && (handle.contains(q) || '@$handle'.contains(q)));
}

/// Curated dev fellowship members for Belong on the Spectrum.
const List<DevFellowshipMember> kDevFellowshipMembers = [
  DevFellowshipMember(
    name: 'Marty (Organizer)',
    role: 'Community Organizer & Founder',
    tagline: 'Championing neurodiversity in faith communities',
    bio: 'Championing neurodiversity in faith communities. Let’s make church quiet, authentic, and welcoming for autistic Christians.',
    churchAffiliation: 'DFW Church (Partner)',
    isIcocMember: true,
    comfortBadges: ['Community Organizer', 'Literal communication appreciated'],
  ),
  DevFellowshipMember(
    name: 'Caleb Stone',
    role: 'Audio & Visual Ministry',
    tagline: 'Soundscapes, calm lighting, and tech seams',
    bio: 'Audio tech & lighting designer. Obsessed with low-sensory sanctuary environments, chiasms, and soundscapes.',
    churchAffiliation: 'DFW Church',
    isIcocMember: true,
    comfortBadges: ['Sensory Sensitive', 'Direct communication'],
  ),
  DevFellowshipMember(
    name: 'Sarah Chen',
    role: 'Bible Teacher & Scholar',
    tagline: 'Deep dive Greek word studies and chiasms',
    bio: 'Hebrew & Greek linguistic enthusiast. Exploring chiasms in Mark and quiet contemplative prayer.',
    churchAffiliation: 'Boston Church',
    isIcocMember: true,
    comfortBadges: ['Special Interest: Biblical Greek', 'No small talk please'],
  ),
  DevFellowshipMember(
    name: 'David Okafor',
    role: 'Fellowship Deacon',
    tagline: 'Patience, gentle hospitality, and prayer',
    bio: 'Serving autistic adults & young families. Passionate about removing sensory barriers from Sunday assemblies.',
    churchAffiliation: 'London Church',
    isIcocMember: true,
    comfortBadges: ['Calm Tech Supporter', 'Clear expectations preferred'],
  ),
  DevFellowshipMember(
    name: 'Nathan K. (Texas)',
    role: 'Acoustic Specialist',
    tagline: 'Church Acoustics and quiet fellowship',
    bio: 'Passionate about church acoustics and removing sensory barriers from worship assemblies.',
    churchAffiliation: 'DFW Church (Partner)',
    isIcocMember: true,
    comfortBadges: ['Church Acoustics', 'Sensory Sensitive'],
  ),
];

/// A dedicated member directory view allowing disciples to browse fellow community members,
/// view church affiliations, comfort badges, and taglines.
class RefugeMembersDirectoryView extends ConsumerWidget {
  const RefugeMembersDirectoryView({super.key, this.onBackToSpaces});

  final VoidCallback? onBackToSpaces;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(memberProfileProvider);
    final bansAsync = ref.watch(bannedUsersStreamProvider);
    final directoryAsync = ref.watch(directoryMembersProvider);
    // `.value` rethrows a stream error, which paints a gray panel in release.
    final bans = bansAsync.valueOrNull ?? const <SoftDeletedUser>[];
    // Without the ban list, live accounts stay hidden rather than unfiltered.
    final bansUnavailable = bansAsync.hasError && !bansAsync.hasValue;
    final liveDirectory = bansUnavailable
        ? const <DirectoryMember>[]
        : directoryAsync.valueOrNull ?? const <DirectoryMember>[];

    final realMembers = liveDirectory
        .map(
          (dm) => DevFellowshipMember(
            name: dm.displayName,
            role: dm.handle.isNotEmpty ? '@${dm.handle}' : 'Fellowship Member',
            tagline: dm.tagline.isNotEmpty ? dm.tagline : 'Fellowship Member',
            bio: dm.tagline.isNotEmpty ? dm.tagline : 'Community member in Belong on the Spectrum.',
            churchAffiliation: 'Fellowship Circle',
            isIcocMember: true,
            comfortBadges: const ['Directory Member'],
            accountId: dm.uid,
            handle: dm.handle.isNotEmpty ? dm.handle : null,
          ),
        )
        .toList();
    final existingNames = realMembers.map((m) => m.name.toLowerCase()).toSet();
    final members = <DevFellowshipMember>[
      ...realMembers,
      if (!ref.watch(appFlavorProvider).isProduction)
        ...kDevFellowshipMembers.where((m) => !existingNames.contains(m.name.toLowerCase())),
    ];
    members.removeWhere(
      (m) => isIdentityBanned(
        bans: bans,
        userId: m.accountId ?? m.name,
        email: '',
        displayName: m.name,
      ),
    );

    return RefugeDirectoryView<DevFellowshipMember>(
      members: members,
      isLoading: directoryAsync.isLoading,
      hasError: bansAsync.hasError || directoryAsync.hasError,
      onRetry: () {
        ref.invalidate(bannedUsersStreamProvider);
        ref.invalidate(directoryMembersProvider);
      },
      onBack: onBackToSpaces ?? () => Navigator.of(context).maybePop(),
      selfProfile: profile.isSignedIn
          ? RefugeSelfProfile(
              displayName: profile.displayName,
              initials: profile.initials,
              tagline: profile.effectiveTagline,
              comfortBadges: profile.comfortBadges,
              avatarUrl: profile.avatarUrl,
            )
          : null,
      onEditProfile: () => MemberProfileDialog.show(context),
      onMemberTap: (member) =>
          OtherMemberProfileDialog.show(context, authorName: member.name, member: member),
      onMessageMember: (member) {
        final recipient = MessageRecipient.fromDevMember(member);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (ctx) => RefugeMessagesView(
              onBackToHome: () => Navigator.of(ctx).pop(),
              initialComposeRecipients: [recipient],
            ),
          ),
        );
      },
      labels: const RefugeDirectoryLabels(
        subtitle: 'Fellowship disciples & leaders',
        backTooltip: 'Back to Spaces',
        searchHint: 'Search by name, church, or comfort badge...',
        membersHeading: 'Fellowship Disciples',
        affiliatedBadge: 'ICOC',
        affiliatedFilter: 'ICOC Affiliated',
      ),
    );
  }
}
