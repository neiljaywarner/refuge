import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart';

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
    final profile = ref.watch(memberProfileProvider);

    return RefugeFirstVisitWelcomeCard(
      saveButtonLabel: brand.isBema ? 'Save & enter the group' : 'Save & Enter Belong',
      signedInEmail: profile.email,
      enableFellowshipAffiliationField: brand.enableFellowshipAffiliationField,
      fellowshipAffiliationPrompt: brand.fellowshipAffiliationPrompt,
      fellowshipAffiliationOptions: brand.fellowshipAffiliationOptions,
      fellowshipNonMemberOption: brand.fellowshipNonMemberOption,
      onSave: ({required displayName, affiliation}) {
        ref
            .read(memberProfileProvider.notifier)
            .saveCommunityName(displayName: displayName, icocChurchAffiliation: affiliation);
        onFinished();
      },
      onSkip: () {
        ProfileStorageService.instance.markFirstVisitSkipped();
        onFinished();
      },
    );
  }
}
