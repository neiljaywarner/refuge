import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../admin/data/admin_banning_repository.dart';
import '../../admin/domain/ban_standing.dart';
import '../../admin/domain/soft_deleted_user.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../messages/domain/message_recipient.dart';
import '../../messages/presentation/refuge_messages_view.dart';
import '../data/member_directory_store.dart';
import '../domain/member_profile.dart';
import 'member_profile_sheet.dart';
import 'other_member_profile_dialog.dart';

/// Predefined representative / dummy fellowship members in dev environment
/// demonstrating community profiles, special interests, and ICOC church affiliations.
class DevFellowshipMember {
  const DevFellowshipMember({
    required this.name,
    required this.role,
    required this.bio,
    required this.churchAffiliation,
    required this.isIcocMember,
    required this.comfortBadges,
    this.tagline,
    this.accountId,
    this.handle,
  });

  final String name;
  final String role;
  final String bio;
  final String churchAffiliation;
  final bool isIcocMember;
  final List<String> comfortBadges;
  final String? tagline;

  /// Firebase uid for a real account. Sample members leave this null.
  final String? accountId;

  /// Public plus-tag, without `@`. Sample members leave this null.
  final String? handle;

  String get effectiveTagline => tagline ?? role;

  /// Extracts a 1- or 2-letter uppercase monogram initial string for directory avatars.
  ///
  /// Fallback: Returns 'B' for a Belong fellowship member when name is unset.
  String get initials {
    final cleaned = name.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
    final parts = cleaned
        .split(RegExp(r'\s+'))
        .map((p) => p.replaceAll(RegExp(r'^[^a-zA-Z0-9]+|[^a-zA-Z0-9]+$'), ''))
        .where((p) => p.isNotEmpty)
        .where((p) => !MemberProfile.isHonorificToken(p))
        .toList();
    return switch (parts) {
      [] => 'B',
      [final single] => single.characters.first.toUpperCase(),
      [final first, ..., final last] =>
        '${first.characters.first}${last.characters.first}'.toUpperCase(),
    };
  }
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
class RefugeMembersDirectoryView extends ConsumerStatefulWidget {
  const RefugeMembersDirectoryView({super.key, this.onBackToSpaces});

  final VoidCallback? onBackToSpaces;

  @override
  ConsumerState<RefugeMembersDirectoryView> createState() => _RefugeMembersDirectoryViewState();
}

// Legacy State kept until a HookConsumerWidget retrofit. Search controller plus filters.
// ignore: refuge_lints/prefer_hook_widget
class _RefugeMembersDirectoryViewState extends ConsumerState<RefugeMembersDirectoryView> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = ref.watch(communityBrandConfigProvider);
    final currentProfile = ref.watch(memberProfileProvider);
    final bans = ref.watch(bannedUsersStreamProvider).valueOrNull ?? const <SoftDeletedUser>[];
    final flavor = ref.watch(appFlavorProvider);
    final liveDirectory =
        ref.watch(directoryMembersProvider).valueOrNull ?? const <DirectoryMember>[];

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
    final combinedMembers = <DevFellowshipMember>[
      ...realMembers,
      if (!flavor.isProduction)
        ...kDevFellowshipMembers.where((m) => !existingNames.contains(m.name.toLowerCase())),
    ];

    final filteredMembers = combinedMembers.where((m) {
      final matchesQuery =
          _searchQuery.isEmpty ||
          m.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          m.role.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          m.churchAffiliation.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          m.effectiveTagline.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          m.comfortBadges.any((b) => b.toLowerCase().contains(_searchQuery.toLowerCase()));

      final matchesFilter = switch (_selectedFilter) {
        'ICOC Affiliated' => m.isIcocMember,
        'Organizers' => m.role.toLowerCase().contains('organizer'),
        _ => true,
      };

      if (isIdentityBanned(
        bans: bans,
        userId: m.accountId ?? m.name,
        email: '',
        displayName: m.name,
      )) {
        return false;
      }
      return matchesQuery && matchesFilter;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('members_directory_back_button'),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to Spaces',
          onPressed: widget.onBackToSpaces ?? () => Navigator.of(context).maybePop(),
        ),
        title: const Column(
          crossAxisAlignment: .start,
          children: [
            Text('Member Directory', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text(
              'Fellowship disciples & leaders',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Search field
            Padding(
              padding: const .fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchController,
                key: const Key('members_directory_search_field'),
                decoration: InputDecoration(
                  hintText: 'Search by name, church, or comfort badge...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  contentPadding: const .symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: .circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (val) => setState(() => _searchQuery = val),
              ),
            ),

            // Filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const .symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  for (final f in ['All', 'ICOC Affiliated', 'Organizers']) ...[
                    _memberFilterChip(
                      label: f,
                      selected: _selectedFilter == f,
                      onSelected: () => setState(() => _selectedFilter = f),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 8),

            // Directory list
            Expanded(
              child: ListView(
                padding: const .fromLTRB(16, 4, 16, 24),
                children: [
                  // Current user's card (if signed in)
                  if (currentProfile.isSignedIn) ...[
                    Padding(
                      padding: const .only(bottom: 8),
                      child: Text(
                        'Your Community Card',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    _SelfMemberCard(profile: currentProfile),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const .only(bottom: 8),
                      child: Text(
                        'Fellowship Disciples (${filteredMembers.length})',
                        style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],

                  if (filteredMembers.isEmpty)
                    Padding(
                      padding: const .symmetric(vertical: 40),
                      child: Center(
                        child: Column(
                          children: [
                            const Icon(Icons.people_outline_rounded, size: 48, color: Colors.grey),
                            const SizedBox(height: 12),
                            Text(
                              'No members match "$_searchQuery"',
                              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final member in filteredMembers) ...[
                      _FellowshipMemberCard(
                        member: member,
                        onTap: () => OtherMemberProfileDialog.show(
                          context,
                          authorName: member.name,
                          member: member,
                        ),
                        onMessageTap: () {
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
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelfMemberCard extends StatelessWidget {
  const _SelfMemberCard({required this.profile});

  final MemberProfile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: .circular(14),
        side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: 0.3)),
      ),
      color: theme.colorScheme.primary.withValues(alpha: 0.04),
      child: Padding(
        padding: const .all(14),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
                  backgroundImage: (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty)
                      ? NetworkImage(profile.avatarUrl!)
                      : null,
                  child: (profile.avatarUrl == null || profile.avatarUrl!.isEmpty)
                      ? Text(
                          profile.initials,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              profile.displayName,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const .symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(alpha: 0.15),
                              borderRadius: .circular(6),
                            ),
                            child: Text(
                              'You',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (profile.effectiveTagline.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          profile.effectiveTagline,
                          style: TextStyle(fontSize: 11, color: theme.textTheme.bodySmall?.color),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('members_edit_profile_button'),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: 'Edit Profile & Tagline',
                  onPressed: () => MemberProfileDialog.show(context),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            if (profile.comfortBadges.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final badge in profile.comfortBadges)
                    Container(
                      padding: const .symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: .circular(6),
                      ),
                      child: Text(badge, style: const TextStyle(fontSize: 10)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FellowshipMemberCard extends StatelessWidget {
  const _FellowshipMemberCard({required this.member, required this.onTap, this.onMessageTap});

  final DevFellowshipMember member;
  final VoidCallback onTap;
  final VoidCallback? onMessageTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      key: Key(
        'dev_member_card_${member.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
      ),
      onTap: onTap,
      borderRadius: .circular(14),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: .circular(14),
          side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4)),
        ),
        child: Padding(
          padding: const .all(14),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Row(
                crossAxisAlignment: .start,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: theme.colorScheme.secondaryContainer,
                    child: Text(
                      member.initials,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                member.name,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (member.isIcocMember) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const .symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4CAF50).withValues(alpha: 0.15),
                                  borderRadius: .circular(6),
                                ),
                                child: const Text(
                                  'ICOC',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF2E7D32),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          member.effectiveTagline,
                          style: TextStyle(fontSize: 11, color: theme.textTheme.bodySmall?.color),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${member.churchAffiliation} • ${member.role}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onMessageTap != null)
                    IconButton(
                      key: Key('message_member_button_${member.accountId ?? member.name}'),
                      icon: Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      tooltip: 'Message ${member.name}',
                      visualDensity: VisualDensity.compact,
                      onPressed: onMessageTap,
                    ),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                member.bio,
                style: const TextStyle(fontSize: 11.5, height: 1.3),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (member.comfortBadges.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final badge in member.comfortBadges)
                      Container(
                        padding: const .symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                          borderRadius: .circular(6),
                        ),
                        child: Text(badge, style: const TextStyle(fontSize: 10)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Widget _memberFilterChip({
  required String label,
  required bool selected,
  required VoidCallback onSelected,
}) {
  final chip = ChoiceChip(
    label: Text(label, style: const TextStyle(fontSize: 12)),
    selected: selected,
    onSelected: (_) => onSelected(),
    visualDensity: VisualDensity.compact,
  );
  if (!kIsWeb) return chip;
  final identifier = 'member_filter_${label.toLowerCase().replaceAll(' ', '_')}';
  return Semantics(
    label: label,
    identifier: identifier,
    button: true,
    selected: selected,
    container: true,
    excludeSemantics: true,
    onTap: onSelected,
    child: chip,
  );
}
