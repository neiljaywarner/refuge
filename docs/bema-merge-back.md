# Fold `bema-main` into `main`

`origin/bema-main` (`b74a940`) is 15 commits behind `origin/main` (`69fade05`). Merge-base is `dbfcc70`. The branch’s own changes are `git diff main...origin/bema-main`: **52 files**. Do not merge the branch. A merge would delete Belong work that landed after the branch point (`lib/main_qa.dart`, the PowerSync skeleton, Mux QA, newer tests, and CI entries).

Port those 52 files onto current `main` as the PRs below. Belong with `BRAND` unset must keep today’s behavior. BEMA-only behavior is gated with `kIsBemaBrand` / `CommunityBrandConfig.isBema` from PR 1 (`lib/main_bema.dart` builds with `--dart-define=BRAND=bema`). Where `main` also edited a file, patch the current file. Do not check out the `bema-main` blob.

Files `main` also changed since the merge-base:

- `lib/src/core/firebase/organizer_remote_config_service.dart`
- `lib/src/features/auth/presentation/simple_sign_in_screen.dart`
- `lib/src/features/fellowship_spaces/domain/fellowship_space.dart`
- `lib/src/features/fellowship_spaces/presentation/belong_spaces_directory_view.dart`
- `lib/src/features/messages/presentation/calm_notifications_view.dart`
- `lib/src/features/navigation/presentation/large_font_home_layout.dart`
- `lib/src/features/profile/presentation/member_profile_sheet.dart`
- `lib/src/features/reflections/data/local_comment_repository.dart`
- `lib/src/features/reflections/presentation/reflection_composer.dart`
- `lib/src/features/reflections/presentation/space_navigation_bar.dart`
- `lib/src/features/reflections/presentation/threaded_discussion_sheet.dart`
- `lib/src/home_screen.dart`
- `test/features/reflections/comment_save_errors_test.dart`
- `test/features/reflections/firestore_comment_sync_test.dart`
- `test/features/reflections/reaction_details_sheet_widget_test.dart`
- `test/features/reflections/reaction_toggle_and_attribution_test.dart`
- `tool/ci_widget_test_manifest.txt`

Each PR stays at 10 files or fewer, compiles on its own after the earlier PRs, and leaves Belong green. `tool/ci_widget_test_manifest.txt` is appended in the PR that adds a listed test. Do not replace it with the `bema-main` copy: that copy is missing tests `main` added.

## PR 1 — Brand switch, theme, entrypoint, BEMA hosting (this PR)

No Belong UI change when `BRAND` is unset. `CommunityBrandConfig.resolve()` returns `belong()`. App title and theme stay on the flavor title and `SensoryThemeData`.

- `docs/bema-merge-back.md`
- `lib/main_bema.dart`
- `lib/src/app.dart`
- `lib/src/features/branding/domain/community_brand_config.dart`
- `lib/src/features/branding/presentation/brand_config_provider.dart`
- `lib/src/features/branding/presentation/bema_theme.dart`
- `firebase.bema.json` (new site `bemademo` only)
- `scripts/bema_brand_web_shell.py`
- `scripts/bema_demo_deploy.sh` (builds `lib/main_bema.dart`, deploys site `bemademo`)
- `scripts/bema_demo_preview_deploy.sh` (reads `firebase.dev.json`, does not edit it; preview channel on the dev site)

`bema_brand_test.dart` also pumps Home and sign-in, so it waits for PR 5. There is no script test on the branch. Do not run the deploy scripts.

Belong regression (CI list unless noted):

- `test/core/config/app_flavor_hosting_urls_test.dart`
- `test/features/profile/member_profile_test.dart` (Belong brand options)
- `test/features/accessibility/system_text_scale_app_test.dart` (pumps `RefugeApp`)
- `test/features/auth/belong_auth_sheet_widget_test.dart`
- `test/features/auth/soft_verify_banner_widget_test.dart`

## PR 2 — Weekly study library

New files. Nothing in Belong imports them yet, so the feed stays as it is.

- `lib/src/features/bema_weekly/bema_weekly_study.dart`
- `lib/src/features/bema_weekly/bema_weekly_source_links.dart`
- `lib/src/features/bema_weekly/bema_weekly_post_body.dart`
- `lib/src/features/bema_weekly/bema_this_week_card.dart`

Belong regression: existing feed tests, because they do not import this library. `test/features/reflections/reflection_feed_reaction_widget_test.dart` and `test/features/reflections/save_for_later_bookmarks_test.dart` cover the unchanged feed. `bema_weekly_study_test.dart` also pumps Home, so it lands in PR 4. The branch manifest does not list that test; leave it off the manifest.

## PR 3 — Spaces, composer, banner, welcome

Patch current `main`. `study` is already a Belong room (“Thematic questions and scripture meditations” under WELCOME). Do not move it, do not change that subtitle, and do not remove the Disciples Today link, `isPostableSpace`, or `kPostableBelongSpaces`. Add `bemaFeedSpaces()` and `bemaSpaceTitle()`, and filter the directory / switcher only when `visibleSpaceSlugs` is non-null (Belong passes null and still shows every room).

- `lib/src/features/fellowship_spaces/domain/fellowship_space.dart`
- `lib/src/features/fellowship_spaces/presentation/belong_spaces_directory_view.dart`
- `lib/src/features/reflections/presentation/space_navigation_bar.dart`
- `lib/src/features/reflections/presentation/reflection_composer.dart` (`collapsedComposerHint` returns today’s hint unless `bema`)
- `lib/src/features/reflections/presentation/tone_filter_row.dart` (`toneTagLabel` / `toneFiltersForBrand` return the Belong lists unless `bema`)
- `lib/src/features/reflections/presentation/community_anchor_banner.dart`
- `lib/src/features/profile/presentation/first_visit_welcome_card.dart`

Belong regression:

- `test/features/spaces/space_room_title_test.dart`
- `test/features/spaces/space_switcher_postable_spaces_test.dart`
- `test/features/spaces/prayer_sanctuary_reentry_test.dart`
- `test/features/fellowship_spaces/spaces_links_directory_widget_test.dart`
- `test/features/reflections/space_routing_and_isolation_test.dart`
- `test/features/reflections/compact_reflection_composer_test.dart` (excluded from CI; run it locally)

## PR 4 — Home, cards, search

Wire the weekly card, readable weekly body, and search filter behind `brand.isBema`. Default space stays Prayer for Belong. `showVote` defaults to true so the Vote & Feedback tile stays. Append `test/features/bema_weekly/bema_search_test.dart` to the CI manifest in this PR.

- `lib/src/home_screen.dart`
- `lib/src/features/reflections/presentation/reflection_card.dart`
- `lib/src/features/reflections/data/local_post_repository.dart`
- `lib/src/features/search/presentation/community_search_view.dart`
- `lib/src/features/navigation/presentation/large_font_home_layout.dart`
- `test/features/bema_weekly/bema_weekly_study_test.dart`
- `test/features/bema_weekly/bema_search_test.dart`
- `tool/ci_widget_test_manifest.txt` (append the search test only)

Belong regression:

- `test/features/navigation/subheader_vote_feedback_520_test.dart` (exists on `main`; the branch deletes it — keep it)
- `test/features/accessibility/large_font_feed_viewport_test.dart`
- `test/features/circle_home_navigation_test.dart`
- `test/widget_test.dart`
- `test/features/reflections/space_routing_and_isolation_test.dart`

## PR 5 — Sign-in, about, profile, organizer welcome

Title swap is already gated (`brand.isBema` skips the flavor tag). Keep Belong’s forgot-password button. `bema-main` hides it on the shared Firebase footer for every brand, because FirebaseUI already has a link. That is a Belong behavior change. Add `showForgotPasswordButton` with default `true`, and pass `false` only when `brand.isBema`. About and profile copy stay on the Belong strings unless `brand.isBema`. Organizer welcome overrides apply only when `brand.isBema`. Append `bema_brand_test.dart` to the manifest.

- `lib/src/features/auth/presentation/simple_sign_in_screen.dart`
- `lib/src/features/auth/presentation/sign_in_recovery_panel.dart`
- `lib/src/features/about/presentation/about_refuge_dialog.dart`
- `lib/src/features/about/presentation/about_build_stamp.dart` (new args default to today’s Belong title and version line)
- `lib/src/features/profile/presentation/member_profile_sheet.dart`
- `lib/src/core/firebase/organizer_remote_config_service.dart`
- `test/features/bema_weekly/bema_brand_test.dart`
- `tool/ci_widget_test_manifest.txt` (append the brand test only)

Belong regression:

- `test/features/accessibility/large_text_sign_in_test.dart`
- `test/features/auth/belong_auth_sheet_widget_test.dart`
- `test/features/about/about_build_stamp_test.dart`
- `test/features/profile/member_profile_widget_test.dart`
- `test/features/admin/admin_remote_config_and_soft_delete_test.dart`

## PR 6 — Messages and notifications

Seed threads and seed notifications are hidden only when `bema` is true. `threadsForBrand` / `notificationsForBrand` return the input list otherwise. `directMessagePushEnabledForBrand` returns true unless `bema`. The push policy test is already on the CI manifest.

- `lib/src/features/messages/domain/message_thread.dart`
- `lib/src/features/messages/presentation/belong_messages_view.dart`
- `lib/src/features/messages/presentation/calm_notifications_view.dart`
- `lib/src/features/notifications/presentation/notifications_controller.dart`
- `lib/src/features/notifications/data/direct_message_push_caller.dart`
- `lib/src/features/notifications/domain/direct_message_push_policy.dart`
- `test/features/notifications/direct_message_push_policy_test.dart`

Belong regression:

- `test/features/notifications/direct_message_push_policy_test.dart` (existing cases plus the new brand case)
- `test/features/messages/direct_message_banner_test.dart`
- `test/features/messages/member_notification_store_test.dart`
- `test/features/accessibility/large_text_notifications_test.dart`
- `test/features/notifications/mocked_notification_bell_test.dart`

## PR 7 — Group call lobby

Patch the current lobby. Guest-invite and host copy that is BEMA-specific goes behind `_brandIsBema`, which returns false when no brand scope is present. Do not replace `group_call_flow.dart`, session controls, or the stage; those tip diffs are `main` moving ahead, not BEMA work.

- `lib/src/features/group_call/presentation/group_call_lobby.dart`

Belong regression:

- `test/features/group_call/group_call_screen_share_controls_test.dart`
- `test/features/group_call/group_call_screen_share_bdd_test.dart`
- `test/features/accessibility/large_text_video_call_test.dart`

## PR 8 — Discussion sheet gates and cross-feature tests

On the current sheet, show `weeklyDiscussionBody` and `toneTagLabel(..., bema: true)` only for the BEMA brand. Keep `commentSendFailedMessage(error, {restored})` and `restoreFailedCommentComposer`’s bool result. The `bema-main` sheet is an older copy and would drop that error path.

Append the two tests below to the manifest (the brand and search lines are already there from PRs 4 and 5). That completes the four lines from `bema-main`. Do not drop other manifest entries.

- `lib/src/features/reflections/presentation/threaded_discussion_sheet.dart`
- `test/features/bema_weekly/bema_demo_quickfixes_test.dart`
- `test/features/bema_weekly/bema_demo_red_flags_test.dart`
- `tool/ci_widget_test_manifest.txt`

Belong regression:

- `test/features/reflections/threaded_comments_widget_test.dart`
- `test/features/reflections/comment_save_errors_test.dart`
- `test/features/reflections/firestore_comment_sync_test.dart`

## Do not port

These are in the three-dot diff and must not be applied.

- `test/features/reflections/firestore_comment_sync_test.dart`
- `test/features/reflections/reaction_details_sheet_widget_test.dart`
- `test/features/reflections/reaction_toggle_and_attribution_test.dart`

The tips already match. The three-dot hunks are edits `main` has since taken.

- `lib/src/features/reflections/data/local_comment_repository.dart`
- `test/features/reflections/comment_save_errors_test.dart`

The remaining tip delta reverts the late non-Firebase comment error path (`#981`): `bema-main` returns early unless the error is a `FirebaseException`, and it deletes the tests for that case. Belong keeps `main`.

## PR 9 — `firebase.dev.json` only (last)

Do not include this file in any earlier PR.

`firebase.dev.json` is the Belong **dev** hosting config for site `dev-belongonthespectrum`. `bema-main` does not change `site`, `public`, `ignore`, or the `**` → `/index.html` rewrite.

Today the only header is `Cache-Control: no-cache` on `/flutter_service_worker.js`. The branch adds the same header on two more paths:

- `/index.html`
- `/main.dart.js`

That stops the dev host from keeping a stale app shell or a stale `main.dart.js`. It changes response headers for every visitor of the Belong dev site, which is why it is isolated and last.

`firebase.bema.json` (PR 1) is a different file. It targets site `bemademo` and already lists no-cache for the service worker, `index.html`, and `main.dart.js`. The BEMA host does not need this Belong dev change.
