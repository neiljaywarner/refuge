# Proactive QA & Test Automation Program (RedBot standing lane)

> **Linked artifacts:** 📄 [Google Doc: plan, rubric, weekly report log](https://docs.google.com/document/d/12CNAXwsYeIMAa7pE4lyqNSpMDexuwkttJ6XunNHHCo0/edit) · 🎯 [GitHub Epic #1109: tracked checklist](https://github.com/neiljaywarner/refuge/issues/1109)
>
> Weekly review: **Sundays 6:00 PM CT**. The Google Doc holds the rubric and report log; the Epic holds the checklist; this page is the developer reference.

## Why: the shift in Red's role

CodeRabbit already catches most line-level WTFs before merge. Red's standing lane is **proactive red-flag prevention**: structural guardrails and automated tests that catch whole classes of bugs **mechanically at test time** instead of reactively at review time. Red still clears real blockers when they show up.

## The 4-layer stack (BDD first)

| Layer | Tool | Use it for | Run |
|---|---|---|---|
| 1. Behavior spec | [`bdd_widget_test`](https://pub.dev/packages/bdd_widget_test) | Plain-English `.feature` Gherkin as executable specs; fast, deterministic, in CI. Patrol-compatible (`@testMethodName:patrolTest`). Shared steps follow the `refuge_bdd_steps` pattern from `refuge-demo#149`. | `bdd_widget_test` and `build_runner` are not in `pubspec.yaml` yet; the generate-from-`.feature` workflow (`dart run build_runner build`) is planned. Until then, run existing generated `*_test.dart` files directly (see workflow below). |
| 2. Fast web feedback | Chrome-first | Quick visual/routing/copy checks on Flutter web before heavier native runs. `--dart-define=BACKEND=local` switches only the post repository to the in-memory `LocalPostRepository`; it does not isolate auth or the rest of Firestore. Discussion replies can still read and write Firestore through `LocalCommentRepository`, which ignores `BACKEND`. Any scenario that posts discussion replies or touches other Firestore-backed data must use a Firestore emulator or an isolated repository, and any scenario that signs up or writes through live Belong Firebase Auth must use an isolated auth harness or emulator, never production. It also leaves Firebase Analytics enabled—`lib/src/core/firebase/firebase_initializer.dart` initializes the Belong Firebase project and calls `setAnalyticsCollectionEnabled(true)` on web—so Chrome QA runs can send test events to production analytics unless you use an isolated Firebase project or a telemetry-disabled test harness. | `flutter test` / `flutter run -d chrome --dart-define=BACKEND=local` |
| 3. Native E2E | [Patrol](https://patrol.leancode.co/) | Permissions, notifications, system dialogs; hot restart while authoring (`patrol develop` resets Dart state, unlike hot reload); line coverage. Official `patrol-migrate-from-maestro` skill graduates Maestro flows to Dart. | `patrol develop --target <test_file>`, `patrol test --coverage` |
| 4. Black-box flows | [Maestro](https://docs.maestro.dev/) | Human-readable English YAML flows, exploration and smoke tests via Maestro's MCP server; multi-app flows Patrol can't reach | `maestro test <flow_file_or_dir>` |

Workflow: write the `.feature` file → reuse existing steps → generate (never edit generated `*_test.dart`) when tooling lands. For pass/fail today, use `flutter test path/to/file_test.dart` for widget/BDD tests and files that use `patrolWidgetTest` from `patrol_finders`; native `patrolTest` integration files require `patrol test`—`flutter test` on those only runs discovery, not the body (see [Patrol UI Tests](Patrol-UI-Tests)). Or run the set listed in `tool/ci_widget_test_manifest.txt` (what CI runs). After #1165 that manifest covers every `test/**/*_test.dart` file, or a documented quarantine entry. Device Patrol and Maestro stay outside it. Promote a whole feature file to Patrol only when it needs a real device or native UI; never mix Patrol and widget features in one file. Device runs (Patrol, Maestro) happen on a Mac or phone; the shared box has no emulator.

See also: [Patrol UI Tests](Patrol-UI-Tests) · [Maestro UI Tests](Maestro-UI-Tests) · [Test Cases](Test-Cases) · [CI/CD FAQ](CI-CD-FAQ)

## Proactive red-flag guardrails

- **Brand isolation:** `BRAND` unset MUST stay Belong; Bema-only copy and flows are gated and tested both ways.
- **Fail closed:** `-placeholder` tenant IDs return 503, never fail open.
- **CI manifest:** every widget/BDD test file must have an **uncommented** path line in `tool/ci_widget_test_manifest.txt` or CI won't run it. CI strips comment lines, so a name that appears only in a comment does not count. A file that still fails belongs in `tool/ci_widget_test_quarantine.txt` with an issue number and a reason. `dart run tool/check_ci_test_manifest.dart` fails when a `test/**/*_test.dart` file is in neither list.
- **Privacy scan:** `dart run tool/refuge_cli.dart privacy-scan`. Zero secrets, PII, or private partner details in public repos.
- **CodeRabbit catch → permanent guardrail:** every real bug class CodeRabbit catches becomes a regression test, lint/check, or reusable pattern. Seeds: unanchored regex (#1105), Firebase Hosting pre-rewrite header ordering (#1107), client-side revision counters (#1080).

## Roadmap

**Phase 1 (Week 1): Tooling & baseline**
- Install Maestro CLI + MCP on the box/Mac (box MCP currently fails with `spawn /usr/local/bin/maestro ENOENT`).
- ~~Fix the failing `bema_weekly_study_test`~~ **Done** ([#1108](https://github.com/neiljaywarner/refuge/pull/1108), squash-merged).
- Align `refuge` with the `refuge_bdd_steps` shared-steps pattern from `refuge-demo#149`.
- ~~Audit `tool/ci_widget_test_manifest.txt` and add a completeness check.~~ Tracked in [#1165](https://github.com/neiljaywarner/refuge/issues/1165).

**Phase 2 (Weeks 2–3): Core BDD + Patrol flows**
- Highest-risk Belong and Bema journeys: auth/error states, weekly study, threaded discussion, call lobby, brand isolation.
- Patrol hot-reload authoring loop and a Maestro → Patrol migration workflow.

**Phase 3 (Ongoing):** Sunday 6:00 PM CT review and iteration.

## PostHog signals + Product & Business PM coordination

Listening to our users through observability is part of our DNA. Real user behavior and friction shape both product priorities and our BDD / Patrol / Maestro tests.

- **Cadence:** spaced **one-off** reminders tied to milestones, releases, or every few weeks. No noisy, frequent polling.
- **Review with Product & Business PM:** top errors, funnel drop-offs (sign-in, weekly study, discussion, call lobby), UX friction signals.
- **Output:** one GitHub issue per new test or guardrail, linked to Epic #1109, plus a findings note in the Google Doc log.
- **Rule:** a journey with a real PostHog error or drop-off signal and no BDD/Patrol coverage goes to the top of the next phase.
- **Privacy:** aggregate, anonymized metrics only. Never member PII, session recordings, or project keys.

## Weekly report (Sundays 6:00 PM CT)

Each week, post a comment on Epic #1109 and add a row to the Google Doc log with:

- **Grade (A–F)** against the rubric in the Google Doc.
- **Effectiveness:** tests/guardrails added, pre-review catches vs. escaped regressions, CI flake rate, CodeRabbit catches converted.
- **Cost:** CodeRabbit PR + hourly CLI slot use, approximate token spend, lean-usage discipline.
- **Estimated savings:** hours/tokens saved vs. reactive debugging and review churn.
- **Next steps**, then update this page if the stack or guardrails changed.

| Grade | Short version |
|---|---|
| A | Plan shipped, zero escapes, flake rate under 2%, all catches converted, within budget |
| B | Most shipped, at most 1 minor escape, flake rate under 5% |
| C | About half shipped, some escapes or flaky tests |
| D | Little shipped, repeat bug classes, over budget |
| F | No progress, ignored blocker, or privacy/security guardrail violated |

## Safety

No secrets, tokens, `.env` contents, private emails, member PII, or private partner details in tests, docs, or issues. No deploys and no Belong production changes as part of this program.
