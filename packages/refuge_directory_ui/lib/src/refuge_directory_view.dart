import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// A member as shown in the directory.
class RefugeDirectoryMember {
  const RefugeDirectoryMember({
    required this.name,
    required this.role,
    required this.bio,
    required this.affiliation,
    required this.isAffiliated,
    required this.comfortBadges,
    this.tagline,
    this.accountId,
    this.handle,
  });

  final String name;
  final String role;
  final String bio;
  final String affiliation;
  final bool isAffiliated;
  final List<String> comfortBadges;
  final String? tagline;

  /// Auth id of a real account. Sample members leave this null.
  final String? accountId;

  /// Public plus-tag, without `@`.
  final String? handle;

  String get effectiveTagline => tagline ?? role;

  /// Monogram used when [name] has no letters or digits.
  String get fallbackInitial => 'M';

  /// 1- or 2-letter uppercase monogram. Skips titles like `Dr.` and `(notes)`.
  String get initials {
    final honorific = RegExp(r'^(dr|mr|mrs|ms|miss|prof)\.?$', caseSensitive: false);
    final parts = name
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .trim()
        .split(RegExp(r'\s+'))
        .map((p) => p.replaceAll(RegExp(r'^[^a-zA-Z0-9]+|[^a-zA-Z0-9]+$'), ''))
        .where((p) => p.isNotEmpty && !honorific.hasMatch(p))
        .toList();
    return switch (parts) {
      [] => fallbackInitial,
      [final single] => single.characters.first.toUpperCase(),
      [final first, ..., final last] =>
        '${first.characters.first}${last.characters.first}'.toUpperCase(),
    };
  }

  /// True when [query] matches the name, role, affiliation, tagline, or a badge.
  bool matches(String query) {
    final q = query.toLowerCase();
    return q.isEmpty ||
        [
          name,
          role,
          affiliation,
          effectiveTagline,
          ...comfortBadges,
        ].any((field) => field.toLowerCase().contains(q));
  }
}

/// The signed-in member's own card data.
class const RefugeSelfProfile({
  required final String displayName,
  required final String initials,
  required final String tagline,
  final List<String> comfortBadges = const [],
  final String? avatarUrl,
});

/// Host-supplied wording, so community-specific copy stays out of this package.
class const RefugeDirectoryLabels({
  final String title = 'Member Directory',
  final String subtitle = 'Members & leaders',
  final String backTooltip = 'Back',
  final String searchHint = 'Search by name, affiliation, or badge...',
  final String membersHeading = 'Members',
  final String affiliatedBadge = 'Affiliated',
  final String affiliatedFilter = 'Affiliated',
  final String errorTitle = 'Member directory is unavailable',
  final String errorMessage =
      'Check your connection and try again. If you are browsing as a guest, sign in first.',
});

enum _DirectoryFilter { all, affiliated, organizers }

/// Searchable member directory with loading, empty, and error states.
class RefugeDirectoryView<T extends RefugeDirectoryMember> extends HookWidget {
  const RefugeDirectoryView({
    super.key,
    required this.members,
    required this.onBack,
    required this.onMemberTap,
    this.onMessageMember,
    this.selfProfile,
    this.onEditProfile,
    this.isLoading = false,
    this.hasError = false,
    this.onRetry,
    this.labels = const RefugeDirectoryLabels(),
  });

  final List<T> members;
  final VoidCallback onBack;
  final ValueChanged<T> onMemberTap;
  final ValueChanged<T>? onMessageMember;
  final RefugeSelfProfile? selfProfile;
  final VoidCallback? onEditProfile;
  final bool isLoading;

  /// Member data could not be read. Any [members] passed are still listed.
  final bool hasError;
  final VoidCallback? onRetry;
  final RefugeDirectoryLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searchController = useTextEditingController();
    final query = useState('');
    final filter = useState(_DirectoryFilter.all);

    final filtered = members
        .where(
          (m) =>
              m.matches(query.value) &&
              switch (filter.value) {
                .all => true,
                .affiliated => m.isAffiliated,
                .organizers => m.role.toLowerCase().contains('organizer'),
              },
        )
        .toList();
    final waiting = isLoading && !hasError && members.isEmpty;
    final unavailable = hasError && members.isEmpty;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('members_directory_back_button'),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: labels.backTooltip,
          onPressed: onBack,
        ),
        title: Column(
          crossAxisAlignment: .start,
          children: [
            Text(labels.title, style: const TextStyle(fontSize: 16, fontWeight: .bold)),
            Text(labels.subtitle, style: const TextStyle(fontSize: 11, fontWeight: .normal)),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const .fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: searchController,
                key: const Key('members_directory_search_field'),
                decoration: InputDecoration(
                  hintText: labels.searchHint,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: query.value.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            searchController.clear();
                            query.value = '';
                          },
                        )
                      : null,
                  filled: true,
                  contentPadding: const .symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(borderRadius: .circular(12), borderSide: .none),
                ),
                onChanged: (value) => query.value = value,
              ),
            ),
            SingleChildScrollView(
              scrollDirection: .horizontal,
              padding: const .symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  for (final (value, label) in [
                    (_DirectoryFilter.all, 'All'),
                    (_DirectoryFilter.affiliated, labels.affiliatedFilter),
                    (_DirectoryFilter.organizers, 'Organizers'),
                  ]) ...[
                    _filterChip(
                      label: label,
                      selected: filter.value == value,
                      onSelected: () => filter.value = value,
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: const .fromLTRB(16, 4, 16, 24),
                children: [
                  if (selfProfile case final profile?) ...[
                    Padding(
                      padding: const .only(bottom: 8),
                      child: Text(
                        'Your Community Card',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: .bold,
                        ),
                      ),
                    ),
                    _SelfProfileCard(profile: profile, onEdit: onEditProfile),
                    const SizedBox(height: 16),
                    if (!waiting && !unavailable)
                      Padding(
                        padding: const .only(bottom: 8),
                        child: Text(
                          '${labels.membersHeading} (${filtered.length})',
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: .bold),
                        ),
                      ),
                  ],
                  if (hasError) _ErrorNotice(labels: labels, onRetry: onRetry),
                  if (waiting)
                    const Padding(
                      padding: .symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(
                          key: Key('members_directory_loading'),
                          semanticsLabel: 'Loading members',
                        ),
                      ),
                    )
                  else if (filtered.isEmpty && !unavailable)
                    _EmptyState(
                      message: switch ((query.value, filter.value)) {
                        ('', .all) => 'No members to show yet',
                        ('', _) => 'No members in this filter yet',
                        (final q, _) => 'No members match "$q"',
                      },
                    )
                  else
                    for (final member in filtered) ...[
                      RefugeMemberProfileCard(
                        member: member,
                        affiliatedBadge: labels.affiliatedBadge,
                        onTap: () => onMemberTap(member),
                        onMessageTap: onMessageMember == null
                            ? null
                            : () => onMessageMember!(member),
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

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    final chip = ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onSelected(),
      visualDensity: .compact,
    );
    if (!kIsWeb) return chip;
    return Semantics(
      label: label,
      identifier: 'member_filter_${label.toLowerCase().replaceAll(' ', '_')}',
      button: true,
      selected: selected,
      container: true,
      excludeSemantics: true,
      onTap: onSelected,
      child: chip,
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    key: const Key('members_directory_empty_state'),
    padding: const .symmetric(vertical: 40),
    child: Column(
      children: [
        const Icon(Icons.people_outline_rounded, size: 48, color: Colors.grey),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: .center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.grey),
        ),
      ],
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.labels, this.onRetry});

  final RefugeDirectoryLabels labels;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('members_directory_error_state'),
      padding: const .symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 48, color: theme.colorScheme.error),
          const SizedBox(height: 12),
          Text(labels.errorTitle, textAlign: .center, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(labels.errorMessage, textAlign: .center, style: theme.textTheme.bodyMedium),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('members_directory_retry_button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}

class _SelfProfileCard extends StatelessWidget {
  const _SelfProfileCard({required this.profile, this.onEdit});

  final RefugeSelfProfile profile;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatarUrl = profile.avatarUrl ?? '';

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
                  backgroundImage: avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                  child: avatarUrl.isEmpty
                      ? Text(
                          profile.initials,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: .bold,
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
                              style: const TextStyle(fontWeight: .bold, fontSize: 14),
                              overflow: .ellipsis,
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
                                fontWeight: .bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (profile.tagline.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          profile.tagline,
                          style: TextStyle(fontSize: 11, color: theme.textTheme.bodySmall?.color),
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('members_edit_profile_button'),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: 'Edit Profile & Tagline',
                  onPressed: onEdit,
                  visualDensity: .compact,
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

/// One member's card in the directory list.
class RefugeMemberProfileCard extends StatelessWidget {
  const RefugeMemberProfileCard({
    super.key,
    required this.member,
    required this.onTap,
    this.onMessageTap,
    this.affiliatedBadge = 'Affiliated',
  });

  final RefugeDirectoryMember member;
  final VoidCallback onTap;
  final VoidCallback? onMessageTap;
  final String affiliatedBadge;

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
                        fontWeight: .bold,
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: .center,
                          children: [
                            Text(
                              member.name,
                              style: const TextStyle(fontWeight: .bold, fontSize: 14),
                              overflow: .ellipsis,
                            ),
                            if (member.isAffiliated)
                              Container(
                                padding: const .symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4CAF50).withValues(alpha: 0.15),
                                  borderRadius: .circular(6),
                                ),
                                child: Text(
                                  affiliatedBadge,
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: .bold,
                                    color: Color(0xFF2E7D32),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          member.effectiveTagline,
                          style: TextStyle(fontSize: 11, color: theme.textTheme.bodySmall?.color),
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${member.affiliation} • ${member.role}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: theme.colorScheme.primary,
                            fontWeight: .w500,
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
                      visualDensity: .compact,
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
                overflow: .ellipsis,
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
