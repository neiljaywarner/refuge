import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Host configuration for the optional affiliation question.
class const RefugeAffiliationConfig({
  required final bool enabled,
  required final String prompt,
  required final List<String> options,
  required final String nonMemberOption,
  final String requiredError = 'Please choose an affiliation.',
  final String helpText = 'Required.',
});

/// Field values of the profile form, both on open and on save.
class const RefugeProfileDraft({
  final String firstName = '',
  final String lastName = '',
  final String email = '',
  final String bio = '',
  final String affiliation = '',
});

/// Member profile view and edit dialog.
class RefugeProfileEditForm extends HookWidget {
  const RefugeProfileEditForm({
    super.key,
    required this.initial,
    required this.isSignedIn,
    required this.displayName,
    required this.avatar,
    required this.affiliation,
    required this.onSave,
    this.onSignOut,
    this.signedOutSubtitle = 'Complete your profile',
    this.bioLabel = 'Bio',
    this.extraSections = const [],
    this.insetPadding,
  });

  final RefugeProfileDraft initial;
  final bool isSignedIn;
  final String displayName;
  final Widget avatar;
  final RefugeAffiliationConfig affiliation;

  /// Receives trimmed values. The dialog closes afterwards.
  final ValueChanged<RefugeProfileDraft> onSave;
  final Future<void> Function()? onSignOut;
  final String signedOutSubtitle;
  final String bioLabel;

  /// Host-owned rows below the bio, such as settings or account actions.
  final List<Widget> extraSections;
  final EdgeInsets? insetPadding;

  @override
  Widget build(BuildContext context) {
    final firstNameController = useTextEditingController(text: initial.firstName);
    final lastNameController = useTextEditingController(text: initial.lastName);
    final emailController = useTextEditingController(text: initial.email);
    final bioController = useTextEditingController(text: initial.bio);
    final affiliationController = useTextEditingController(text: initial.affiliation);
    // The stored affiliation can arrive after the dialog opens.
    useEffect(() {
      if (initial.affiliation.trim().isNotEmpty && affiliationController.text.trim().isEmpty) {
        affiliationController.text = initial.affiliation;
      }
      return null;
    }, [initial.affiliation]);
    final validationError = useState<String?>(null);

    final allOptions = [...affiliation.options, affiliation.nonMemberOption];
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // Above this, the pinned Sign Out / Cancel / Save row stacks and eats the
    // dialog, leaving the sections below the bio under the fold (#932).
    final largeText = textScale > 1.15;
    final available = MediaQuery.sizeOf(context).width - 80;
    final sheetWidth = available < 380 ? available.clamp(220.0, 380.0) : 380.0;
    final subtitleStyle = TextStyle(
      color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.75),
    );

    Future<void> signOut() async {
      await onSignOut!();
      if (context.mounted) Navigator.of(context).pop();
    }

    void cancel() => Navigator.of(context).pop();

    void save() {
      final chosen = affiliationController.text.trim();
      if (affiliation.enabled && chosen.isEmpty) {
        validationError.value = affiliation.requiredError;
        return;
      }
      onSave(
        RefugeProfileDraft(
          firstName: firstNameController.text.trim(),
          lastName: lastNameController.text.trim(),
          email: emailController.text.trim(),
          bio: bioController.text.trim(),
          affiliation: chosen,
        ),
      );
      Navigator.of(context).pop();
    }

    void select(String value) {
      affiliationController.text = value;
      validationError.value = null;
    }

    List<PopupMenuEntry<String>> menuItems() => [
      for (final option in allOptions)
        PopupMenuItem(
          value: option,
          child: Text(
            option,
            style: TextStyle(
              fontSize: 12,
              fontStyle: option == affiliation.nonMemberOption ? .italic : .normal,
            ),
          ),
        ),
    ];

    final signOutButton = isSignedIn && onSignOut != null
        ? TextButton(
            key: const Key('profile_sign_out_button'),
            style: TextButton.styleFrom(
              visualDensity: largeText ? .standard : .compact,
              minimumSize: largeText ? const Size(48, 48) : null,
            ),
            onPressed: signOut,
            child: const Text('Sign Out'),
          )
        : null;
    final cancelButton = TextButton(
      key: const Key('profile_cancel_button'),
      style: TextButton.styleFrom(
        visualDensity: largeText ? .standard : .compact,
        minimumSize: largeText ? const Size(48, 48) : null,
      ),
      onPressed: cancel,
      child: const Text('Cancel'),
    );
    final saveButton = FilledButton(
      key: const Key('profile_save_sign_in_button'),
      style: FilledButton.styleFrom(
        visualDensity: largeText ? .standard : .compact,
        minimumSize: largeText ? const Size(48, 48) : null,
      ),
      onPressed: save,
      child: Text(isSignedIn ? 'Save Profile' : 'Save & Sign In'),
    );
    Widget stretch(Widget child) => Row(children: [Expanded(child: child)]);
    final stackedActions = Column(
      crossAxisAlignment: .stretch,
      children: [
        stretch(saveButton),
        const SizedBox(height: 8),
        stretch(cancelButton),
        if (signOutButton != null) ...[const SizedBox(height: 8), stretch(signOutButton)],
      ],
    );

    return AlertDialog(
      insetPadding: insetPadding,
      titlePadding: const .fromLTRB(20, 20, 20, 12),
      contentPadding: const .fromLTRB(20, 4, 20, 12),
      actionsPadding: const .fromLTRB(16, 0, 16, 12),
      title: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Text(
                  isSignedIn ? displayName : 'Member Profile & Sign-In',
                  style: const TextStyle(fontSize: 16, fontWeight: .bold),
                ),
                if (isSignedIn && initial.email.isNotEmpty)
                  Text(initial.email, style: subtitleStyle.copyWith(fontSize: 12))
                else if (!isSignedIn)
                  Text(signedOutSubtitle, style: subtitleStyle.copyWith(fontSize: 11.5)),
              ],
            ),
          ),
          IconButton(
            key: const Key('profile_sheet_close_button'),
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: cancel,
            tooltip: 'Close',
          ),
        ],
      ),
      content: SizedBox(
        width: sheetWidth,
        child: SingleChildScrollView(
          key: largeText ? const Key('profile_sheet_scroll') : null,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: largeText ? .stretch : .start,
            children: [
              if (validationError.value != null)
                Container(
                  key: const Key('profile_validation_error_banner'),
                  padding: const .all(8),
                  margin: const .only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    borderRadius: .circular(8),
                    border: .all(color: Colors.red.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 16, color: Colors.red),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          validationError.value!,
                          key: const Key('profile_affiliation_error_text'),
                          style: const TextStyle(fontSize: 11, color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: .start,
                children: [
                  Expanded(
                    child: _WrappingFieldLabel(
                      label: 'First Name',
                      largeText: largeText,
                      child: TextField(
                        key: const Key('profile_display_name_field'),
                        controller: firstNameController,
                        textCapitalization: .words,
                        decoration: InputDecoration(
                          labelText: largeText ? null : 'First Name',
                          hintText: 'First name',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _WrappingFieldLabel(
                      label: 'Last Name',
                      largeText: largeText,
                      child: TextField(
                        key: const Key('profile_last_name_field'),
                        controller: lastNameController,
                        textCapitalization: .words,
                        decoration: InputDecoration(
                          labelText: largeText ? null : 'Last Name',
                          hintText: 'Last name',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (!isSignedIn || initial.email.isEmpty) ...[
                const SizedBox(height: 12),
                _WrappingFieldLabel(
                  label: 'Email Address',
                  largeText: largeText,
                  child: TextField(
                    key: const Key('profile_email_field'),
                    controller: emailController,
                    keyboardType: .emailAddress,
                    decoration: InputDecoration(
                      labelText: largeText ? null : 'Email Address',
                      helperText: 'For notifications and account recovery',
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
              if (affiliation.enabled) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisSize: .min,
                  children: [
                    Flexible(
                      child: Text(
                        affiliation.prompt,
                        style: const TextStyle(fontSize: 12, fontWeight: .bold),
                      ),
                    ),
                    const Text(
                      ' *',
                      style: TextStyle(color: Colors.red, fontWeight: .bold),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  affiliation.helpText,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  key: const Key('profile_church_affiliation_dropdown'),
                  controller: affiliationController,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const .symmetric(horizontal: 10, vertical: 10),
                    border: const OutlineInputBorder(),
                    hintText: 'Select or enter your church affiliation...',
                    hintStyle: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                    suffixIcon: PopupMenuButton<String>(
                      key: const Key('profile_church_dropdown_trigger_button'),
                      tooltip: 'Select church affiliation',
                      icon: const Icon(Icons.arrow_drop_down, size: 24),
                      onSelected: select,
                      itemBuilder: (_) => menuItems(),
                    ),
                  ),
                  onTap: () async {
                    final box = context.findRenderObject() as RenderBox?;
                    final offset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
                    final size = box?.size ?? Size.zero;
                    final selected = await showMenu<String>(
                      context: context,
                      position: .fromLTRB(
                        offset.dx,
                        offset.dy + size.height,
                        offset.dx + size.width,
                        offset.dy + size.height + 250,
                      ),
                      items: menuItems(),
                    );
                    if (selected != null) select(selected);
                  },
                  onChanged: (value) {
                    if (value.trim().isNotEmpty) validationError.value = null;
                  },
                ),
              ],
              const SizedBox(height: 14),
              _WrappingFieldLabel(
                label: bioLabel,
                largeText: largeText,
                child: TextField(
                  key: const Key('profile_bio_field'),
                  controller: bioController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: largeText ? null : bioLabel,
                    hintText: 'A quiet sentence about yourself',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ...extraSections,
              if (largeText) ...[const SizedBox(height: 16), stackedActions],
            ],
          ),
        ),
      ),
      actions: largeText ? null : [?signOutButton, cancelButton, saveButton],
    );
  }
}

/// Floating field labels ellipsize to "First N…" at large text. Above the
/// field they can wrap to as many lines as the words need.
class _WrappingFieldLabel extends StatelessWidget {
  const _WrappingFieldLabel({required this.label, required this.largeText, required this.child});

  final String label;
  final bool largeText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!largeText) return child;
    return Column(
      crossAxisAlignment: .start,
      children: [
        ExcludeSemantics(child: Text(label)),
        const SizedBox(height: 4),
        Semantics(label: label, child: child),
      ],
    );
  }
}
