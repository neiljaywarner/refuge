import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/async_action_button.dart';
import '../../../core/sync/powersync_upload_rejection.dart';
import '../../../core/widgets/calm_media_image.dart';
import '../../auth/domain/preprod_demo_account.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../domain/post.dart';
import '../../fellowship_spaces/domain/fellowship_space.dart';
import '../../memes/domain/calm_meme.dart';
import '../../auth/presentation/demo_read_only_notice.dart';
import '../../auth/domain/preprod_demo_account.dart';
import '../../memes/presentation/meme_gallery_modal.dart';
import '../../storage/data/inline_post_photo_upload.dart';
import '../../storage/data/gateway_storage_repository.dart';
import '../../storage/data/storage_repository.dart';

/// Collapsed composer placeholder.
///
/// Belong names the room. The BEMA build uses neutral wording so the hint
/// does not name a Belong space.
String collapsedComposerHint({required bool bema, required String spaceSlug}) {
  if (bema) return 'Share an unhurried thought in this group...';
  return 'Share an unhurried thought in the ${getRefugeSpaceInfo(spaceSlug).title} space...';
}

String _composerAccountId() {
  if (preProdDemoSessionStore.isActive) return kPreProdDemoUserId;
  try {
    return FirebaseAuth.instance.currentUser?.uid ?? '';
  } on Object {
    return '';
  }
}

bool _composerIsBema(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(communityBrandConfigProvider).isBema;
  } on Object {
    return false;
  }
}

/// Intent / tone tags available in the dropdown
const kToneOptions = [
  '[General Chat]',
  '[Fellowship]',
  '[Prayer Request]',
  '[Comfort Only]',
  '[Bible Deep Dive]',
  '[Special Interest]',
  '[Autism & Faith Meme]',
  '[Praise Report]',
  '[Other]',
];

/// Storage repository from the nearest [ProviderScope], or `null` in hosts without one.
StorageRepository? _storageOrNull(BuildContext context) {
  final scope = context.getInheritedWidgetOfExactType<UncontrolledProviderScope>();
  return scope?.container.read(storageRepositoryProvider);
}

/// Composes unhurried reflections using declarative Flutter Hooks for text editing controllers.
class ReflectionComposer extends HookWidget {
  final String selectedSpace;
  final Color primaryColor;
  final bool isContrast;
  final bool isImagePost;
  final bool isModal;
  final Future<PostPublishStatus> Function({
    required String content,
    required String toneTag,
    String? specialInterestTag,
    String? imageUrl,
  })
  onSubmit;

  const ReflectionComposer({
    super.key,
    required this.selectedSpace,
    required this.primaryColor,
    required this.isContrast,
    this.isImagePost = false,
    this.isModal = false,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final initialTone = isImagePost
        ? (selectedSpace == 'memes' ? '[Autism & Faith Meme]' : '[Special Interest]')
        : (selectedSpace == 'memes' ? '[Autism & Faith Meme]' : '[Prayer Request]');
    final selectedTone = useState(initialTone);
    final priorTone = useState<String?>(null);
    final attachedMeme = useState<CalmMeme?>(null);
    final isExpanded = useState(isModal || isImagePost);
    final isPublishing = useState(false);
    final contentController = useTextEditingController();
    final specialInterestController = useTextEditingController();
    final imageUrlController = useTextEditingController();
    final altTextController = useTextEditingController();
    final customImageUrl = useState<String>('');

    final submittedDrafts = useRef(<String>[]);

    useEffect(() {
      var cancelled = false;

      void showNotice(String message) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (cancelled || !context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const Key('reflection_publish_failed_snackbar'),
              content: Text(message, style: const TextStyle(fontSize: 12)),
              duration: const Duration(seconds: 4),
            ),
          );
        });
      }

      void handle(PowerSyncRejectedWrite write) {
        if (cancelled || write.table != 'belong_posts' || !context.mounted) return;
        if (write.spaceKey != null && write.spaceKey != selectedSpace) return;
        final owner = write.authorId?.trim() ?? '';
        if (owner.isNotEmpty && owner != _composerAccountId()) return;
        final draft = write.content.trim();
        final mine = submittedDrafts.value.contains(draft);
        final remounted = submittedDrafts.value.isEmpty && contentController.text.trim().isEmpty;
        if (draft.isEmpty || (!mine && !remounted)) return;
        final current = contentController.text.trim();
        // New typing stays. The rejected draft remains pending until the
        // composer is empty enough to restore it.
        if (current.isNotEmpty && current != draft) {
          showNotice('This reflection was not saved. Your new words were left in place.');
          return;
        }
        if (current.isEmpty) {
          contentController.text = draft;
          isExpanded.value = true;
        }
        submittedDrafts.value = [
          for (final submitted in submittedDrafts.value)
            if (submitted != draft) submitted,
        ];
        powerSyncUploadRejectionBus.consume(write);
        showNotice('This reflection was not saved. Your words are still here.');
      }

      void retryPending() {
        if (contentController.text.trim().isNotEmpty) return;
        for (final write in powerSyncUploadRejectionBus.pending) {
          handle(write);
        }
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (cancelled) return;
        for (final write in powerSyncUploadRejectionBus.pending) {
          handle(write);
        }
      });
      contentController.addListener(retryPending);
      final subscription = powerSyncUploadRejectionBus.events.listen(handle);
      return () {
        cancelled = true;
        contentController.removeListener(retryPending);
        subscription.cancel();
      };
    }, [contentController, selectedSpace]);

    useEffect(() {
      void listener() {
        customImageUrl.value = imageUrlController.text.trim();
      }

      imageUrlController.addListener(listener);
      return () => imageUrlController.removeListener(listener);
    }, [imageUrlController]);

    void handleSelectMeme(CalmMeme meme) {
      isExpanded.value = true;
      attachedMeme.value = meme;
      if (meme.imageUrl != null) {
        imageUrlController.text = meme.imageUrl!;
      }
      priorTone.value = selectedTone.value;
      selectedTone.value = '[Autism & Faith Meme]';
      specialInterestController.text = meme.tag;
      if (altTextController.text.trim().isEmpty) {
        altTextController.text = meme.title;
      }
      if (contentController.text.trim().isEmpty) {
        contentController.text = '${meme.icon} "${meme.title}"\n\n${meme.body}';
      }
    }

    Future<void> handlePublish() async {
      if (isPublishing.value) return;
      var text = contentController.text.trim();
      final effectiveImageUrl = customImageUrl.value.isNotEmpty
          ? customImageUrl.value
          : attachedMeme.value?.imageUrl;

      // Bug #321 fix: Check if text is empty with zero user feedback
      if (text.isEmpty) {
        if (effectiveImageUrl != null && effectiveImageUrl.isNotEmpty) {
          text = 'Shared an image reflection';
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const Key('empty_reflection_warning_snackbar'),
              content: const Text(
                'Please write a thought or reflection before publishing.',
                style: TextStyle(fontSize: 12),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
              duration: const Duration(seconds: 3),
            ),
          );
          return;
        }
      }

      final altText = altTextController.text.trim();
      if (altText.isNotEmpty) {
        text = '$text\n\n[Image Description: $altText]';
      }

      final specialInterest = specialInterestController.text.trim().isNotEmpty
          ? specialInterestController.text.trim()
          : (selectedTone.value.contains('Meme') ? 'Faith & Neurodiversity' : null);

      final toneTag = selectedTone.value;
      final publishSpace = selectedSpace;
      isPublishing.value = true;
      try {
        var imageUrlToPublish = effectiveImageUrl;
        var uploadedPhoto = false;
        final storage = _storageOrNull(context);
        // Demo posts stay on this device, including their attached photos.
        if (!preProdDemoSessionStore.isActive &&
            storage is GatewayStorageRepository &&
            isInlineImageDataUrl(effectiveImageUrl)) {
          try {
            imageUrlToPublish = await uploadInlinePostPhoto(
              storage: storage,
              imageUrl: effectiveImageUrl,
              spaceSlug: publishSpace,
            );
            uploadedPhoto = true;
          } on InlinePostPhotoUploadException catch (error) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                key: const Key('reflection_photo_upload_failed_snackbar'),
                content: Text(error.message, style: const TextStyle(fontSize: 12)),
                backgroundColor: Theme.of(context).colorScheme.error,
                duration: const Duration(seconds: 4),
              ),
            );
            return;
          }
          if (!context.mounted) return;
        }

        Future<PostPublishStatus> submit() => onSubmit(
          content: text,
          toneTag: toneTag,
          specialInterestTag: specialInterest,
          imageUrl: imageUrlToPublish,
        );
        final status = uploadedPhoto
            ? await withUploadedPhotoDestination(publishSpace, submit)
            : await submit();
        if (!context.mounted) return;

        if (status == PostPublishStatus.failed) {
          submittedDrafts.value = [
            for (final submitted in submittedDrafts.value)
              if (submitted != text) submitted,
          ];
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              key: Key('reflection_publish_failed_snackbar'),
              content: Text(
                'This reflection was not saved. Your words are still here.',
                style: TextStyle(fontSize: 12),
              ),
              duration: Duration(seconds: 4),
            ),
          );
          return;
        }

        contentController.clear();
        specialInterestController.clear();
        imageUrlController.clear();
        altTextController.clear();
        attachedMeme.value = null;

        submittedDrafts.value = [...submittedDrafts.value, text];

        if (demoReadOnlyNoticeVisible()) {
          showDemoReadOnlyNotice(context);
        } else if (status == PostPublishStatus.pending) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              key: Key('reflection_publish_pending_snackbar'),
              content: Text(
                'Saved on this device. It will be shared when the connection returns.',
                style: TextStyle(fontSize: 12),
              ),
              duration: Duration(seconds: 4),
            ),
          );
        }

        if (isModal) {
          Navigator.of(context).maybePop();
        } else {
          isExpanded.value = false;
        }
      } finally {
        if (context.mounted) {
          isPublishing.value = false;
        }
      }
    }

    final hasActiveImage =
        customImageUrl.value.isNotEmpty || (attachedMeme.value?.imageUrl != null);

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // Above 1.3 the space name ("Prayer Sanctuary") needs more than two
    // lines. Null max lines lets the hint wrap instead of ellipsizing (#932).
    final int? collapsedHintLines = textScale > 1.3 ? null : (textScale > 1.15 ? 2 : 1);

    if (!isExpanded.value) {
      return Container(
        key: const Key('reflection_composer_card'),
        margin: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 3.0),
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(14.0),
          border: Border.all(
            color: isContrast ? Colors.white : Theme.of(context).dividerColor,
            width: isContrast ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.edit_note_rounded, color: primaryColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                identifier: 'reflection_composer',
                child: TextField(
                  key: const Key('reflection_composer_input'),
                  controller: contentController,
                  minLines: 1,
                  maxLines: collapsedHintLines,
                  onTap: () {
                    isExpanded.value = true;
                  },
                  onChanged: (val) {
                    if (val.trim().isNotEmpty && !isExpanded.value) {
                      isExpanded.value = true;
                    }
                  },
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: collapsedComposerHint(
                      bema: _composerIsBema(context),
                      spaceSlug: selectedSpace,
                    ),
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.7),
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
            MergeSemantics(
              child: Semantics(
                identifier: 'composer_add_meme_button',
                button: true,
                label: 'Add Meme / GIF',
                hint: 'Opens attach media without publishing',
                child: IconButton(
                  key: const Key('composer_add_meme_compact_button'),
                  tooltip: 'Add Meme / GIF',
                  icon: const Icon(Icons.sentiment_very_satisfied_outlined, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    isExpanded.value = true;
                    showMemeGalleryModal(context, onSelectedMeme: handleSelectMeme);
                  },
                ),
              ),
            ),
            IconButton(
              key: const Key('composer_expand_button'),
              tooltip: 'Expand',
              icon: const Icon(Icons.open_in_full_rounded, size: 16),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                isExpanded.value = true;
              },
            ),
          ],
        ),
      );
    }

    return _wrapModalEscape(
      context,
      Container(
        key: const Key('reflection_composer_card'),
        margin: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 3.0),
        padding: const EdgeInsets.all(10.0),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(14.0),
          border: Border.all(
            color: isContrast ? Colors.white : Theme.of(context).dividerColor,
            width: isContrast ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Intent Tag: ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Expanded(
                  child: DropdownButton<String>(
                    value: selectedTone.value,
                    isDense: true,
                    isExpanded: true,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: primaryColor,
                    ),
                    underline: const SizedBox(),
                    items: kToneOptions
                        .map((tone) => DropdownMenuItem(value: tone, child: Text(tone)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) selectedTone.value = val;
                    },
                  ),
                ),
                if (!isModal)
                  IconButton(
                    key: const Key('composer_collapse_button'),
                    tooltip: 'Collapse',
                    icon: const Icon(Icons.close_fullscreen_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      isExpanded.value = false;
                    },
                  ),
              ],
            ),
            if (isImagePost ||
                selectedTone.value.contains('Special Interest') ||
                selectedTone.value.contains('Meme') ||
                selectedSpace == 'special_interests' ||
                selectedSpace == 'memes') ...[
              const SizedBox(height: 6),
              TextField(
                key: const Key('special_interest_tag_input'),
                controller: specialInterestController,
                decoration: InputDecoration(
                  hintText: isImagePost
                      ? 'Image Tag / Topic (e.g. Christian Memes, Scripture Art, Church Architecture)...'
                      : 'Special Interest tag (e.g. Church Acoustics, Markan Chiasms, Biblical Maps)...',
                  hintStyle: const TextStyle(fontSize: 11),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8.0),
                    borderSide: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ],
            if (isImagePost) ...[
              const SizedBox(height: 6),
              TextField(
                key: const Key('image_post_url_input'),
                controller: imageUrlController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.link_rounded, size: 16),
                  hintText: 'Paste Image URL (https://...) or tap Add Meme below',
                  hintStyle: const TextStyle(fontSize: 11),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8.0),
                    borderSide: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
              if (kIsWeb) ...[
                const SizedBox(height: 4),
                Text(
                  key: const Key('image_post_web_helper_text'),
                  'On web, use an image URL or Add Meme / GIF. Device upload is not available yet.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                key: const Key('image_post_alt_text_input'),
                controller: altTextController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.accessibility_new_rounded, size: 16),
                  hintText:
                      'Image description / alt-text (for screen readers & sensory comfort)...',
                  hintStyle: const TextStyle(fontSize: 11),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8.0),
                    borderSide: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ],
            if (hasActiveImage) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('image_post_preview_container'),
                constraints: BoxConstraints(maxHeight: isModal ? 140 : 100),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8.0),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8.0),
                      child: Image.network(
                        customImageUrl.value.isNotEmpty
                            ? customImageUrl.value
                            : (attachedMeme.value?.imageUrl ?? ''),
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Container(
                          height: 60,
                          alignment: Alignment.center,
                          child: const Text('🖼️ [Image Attached]', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: InkWell(
                        key: const Key('remove_image_button'),
                        onTap: () {
                          imageUrlController.clear();
                          attachedMeme.value = null;
                          if (priorTone.value != null) {
                            selectedTone.value = priorTone.value!;
                            priorTone.value = null;
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Semantics(
              identifier: 'reflection_composer',
              child: Tooltip(
                message: 'Share an unhurried thought',
                triggerMode: TooltipTriggerMode.manual,
                child: Focus(
                  onKeyEvent: isModal
                      ? (node, event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.escape) {
                            Navigator.of(context).maybePop();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        }
                      : null,
                  child: TextField(
                    key: const Key('reflection_composer_input'),
                    controller: contentController,
                    autofocus: true,
                    maxLines: isImagePost || attachedMeme.value != null ? 2 : 3,
                    decoration: InputDecoration(
                      hintText: isImagePost
                          ? 'Add an optional caption, thought, or context for this image...'
                          : 'Share an unhurried thought, Scripture insight, or relatable reflection...',
                      hintStyle: const TextStyle(fontSize: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.0),
                        borderSide: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      contentPadding: const EdgeInsets.all(12.0),
                    ),
                  ),
                ),
              ),
            ),
            if (attachedMeme.value != null && !isImagePost) ...[
              Container(
                key: const Key('attached_meme_banner'),
                margin: const EdgeInsets.only(top: 8.0),
                padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8.0),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: Row(
                  children: [
                    if (attachedMeme.value!.imageUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4.0),
                        child: Container(
                          width: 24,
                          height: 24,
                          color: Colors.amber.withValues(alpha: 0.2),
                          child: CalmMediaImage(
                            imageUrl: attachedMeme.value!.imageUrl!,
                            fit: BoxFit.cover,
                            fallbackWidget: Center(
                              child: Text(
                                attachedMeme.value!.icon,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Text(attachedMeme.value!.icon, style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Attached: ${attachedMeme.value!.title}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isContrast ? Colors.yellow : Colors.amber.shade900,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    InkWell(
                      key: const Key('remove_attached_meme_button'),
                      onTap: () {
                        attachedMeme.value = null;
                        if (priorTone.value != null) {
                          selectedTone.value = priorTone.value!;
                          priorTone.value = null;
                        }
                      },
                      child: const Icon(Icons.close, size: 14),
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(height: attachedMeme.value != null ? 0 : 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                MergeSemantics(
                  child: Semantics(
                    identifier: 'composer_add_meme_button',
                    button: true,
                    label: attachedMeme.value != null ? 'Change Meme' : 'Add Meme / GIF',
                    hint: 'Opens attach media without publishing',
                    child: Tooltip(
                      message: attachedMeme.value != null ? 'Change Meme' : 'Add Meme / GIF',
                      child: OutlinedButton.icon(
                        key: const Key('add_meme_gif_button'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          side: BorderSide(
                            color: isContrast ? Colors.white : Theme.of(context).dividerColor,
                          ),
                        ),
                        onPressed: () =>
                            showMemeGalleryModal(context, onSelectedMeme: handleSelectMeme),
                        icon: const Icon(Icons.sentiment_very_satisfied_outlined, size: 14),
                        label: Text(
                          attachedMeme.value != null ? 'Change Meme' : 'Add Meme / GIF',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!isModal)
                  TextButton.icon(
                    key: const Key('composer_collapse_bottom_button'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () => isExpanded.value = false,
                    icon: const Icon(Icons.unfold_less_rounded, size: 14),
                    label: const Text('Collapse', style: TextStyle(fontSize: 11)),
                  ),
                AsyncActionButton(
                  key: const Key('publish_reflection_button'),
                  variant: AsyncButtonVariant.elevated,
                  busyLabel: 'Publishing',
                  isBusy: isPublishing.value,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: isContrast ? Colors.black : Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: handlePublish,
                  icon: Icon(
                    isImagePost ? Icons.photo_library_outlined : Icons.send_rounded,
                    size: 14,
                  ),
                  child: Text(
                    isImagePost ? 'Publish Image Post' : 'Publish Reflection',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// When opened from the Create Post sheet, Escape should dismiss like New Message.
  Widget _wrapModalEscape(BuildContext context, Widget child) {
    if (!isModal) return child;
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }
}
