import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';

import '../../branding/presentation/brand_config_provider.dart';
import '../data/profile_storage_service.dart';
import '../domain/member_profile.dart';

/// Calm, skippable prompt for a custom display name after sign-in (#663).
class FirstVisitWelcomeCard extends ConsumerWidget {
  const FirstVisitWelcomeCard({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(communityBrandConfigProvider);

    return RefugeWelcomeCard(
      affiliation: RefugeAffiliationConfig(
        enabled: brand.enableFellowshipAffiliationField,
        prompt: brand.fellowshipAffiliationPrompt,
        options: brand.fellowshipAffiliationOptions,
        nonMemberOption: brand.fellowshipNonMemberOption,
        requiredError:
            'Please select which ICOC church you attend, or choose "${brand.fellowshipNonMemberOption}".',
      ),
      greeting: 'How should we greet you in Start Here and the member directory?',
      description: 'Optional congregation helps fellowship hosts welcome visitors. You can change this anytime in your profile.',
      saveLabel: brand.isBema ? 'Save & enter the group' : 'Save & Enter Belong',
      email: ref.watch(memberProfileProvider).email,
      onSkip: () {
        ProfileStorageService.instance.markFirstVisitSkipped();
        onFinished();
      },
      onSave: (name, affiliation) {
        ref
            .read(memberProfileProvider.notifier)
            .saveCommunityName(displayName: name, icocChurchAffiliation: affiliation);
        onFinished();
      },
    );
  }
}
