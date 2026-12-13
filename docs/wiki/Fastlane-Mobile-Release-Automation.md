# Fastlane (Mobile Release Automation)

> **Evaluated**: December 12, 2026
> **Urgency**: **Low-Medium (P2 — Defer Until Triggered)**
> **Tracking**: `neiljaywarner/gtd-infrastructure#41` (Release Quality Checklist & Automation Evaluation)

---

## Where we are today

- Belong is **not in the App Store or Google Play yet**; members use the web app / PWA and the Android open beta ([Why No App Store App](Why-No-App-Store-App), [#765](https://github.com/neiljaywarner/refuge/issues/765)).
- The repo has **no `fastlane/` directory and no `Gemfile`**. Releases today are web-first: `.github/workflows/deploy.yml` deploys Firebase Hosting and can optionally build a release APK and upload it to **Firebase App Distribution** (`distribute_android`), via the Dart tool `tool/deploy_release.dart`.
- Quality gates already run in CI (`.github/workflows/ci.yml`): formatting, `dart analyze` including the custom **`belong_lints`** plugin, unit/widget tests, and a coverage floor. See also [CI/CD FAQ](CI-CD-FAQ) and [Ops / Deploy Readiness](Ops-Deploy-Readiness).

So Fastlane would only start to matter once we ship signed iOS/Android store builds on a regular cadence.

---

## What Fastlane gains us

- **Repeatable CLI/CI uploads**: `pilot` for TestFlight and `supply` for Google Play, instead of clicking through App Store Connect and Play Console.
- **Metadata sync**: store listing text, screenshots, and changelogs kept in the repo and pushed with the build.
- **Encrypted iOS signing**: `match` stores certificates and provisioning profiles in an encrypted repo so CI and any future teammate sign the same way.
- **Time saved**: roughly **30–60 minutes of portal click-ops per release**, once we ship weekly.

---

## Balanced rebuttal: why "canon best practice" isn't automatic for a solo Flutter founder

Fastlane is a well-established standard, but it is a delivery tool, not a quality tool, and it carries its own upkeep:

1. **Ruby/Bundler tax.** Fastlane brings an extra toolchain (`rbenv`, `Gemfile`, `bundle exec`) that drifts with macOS/Xcode upgrades and can break silently right when a release is due.
2. **It automates delivery, not quality.** Fastlane ships whatever binary it is given. What actually improves release quality is the pre-release gates: `dart analyze`, `belong_lints`, BDD/Patrol tests, and a real-device smoke test (Pixel 9a).
3. **Lighter 2026 alternatives.** Thin GitHub Actions upload steps, or **Codemagic** (500 free macOS M2 min/mo, built-in iOS signing), deliver most of the gain with zero Ruby upkeep. **Shorebird** can complement store releases later for urgent Dart-only hotfixes.

---

## Urgency: Low-Medium (P2 — Defer Until Triggered)

**Adopt when any of these is true:**
- We ship TestFlight / Play releases **at least once a week**.
- Manual store uploads and signing take **more than 1 hour per week**.
- A **second person** shares release duty.

**Until then:** prioritize pre-release quality gates and Wave 1/2 product work. Revisit alongside the release checklist tracked in `neiljaywarner/gtd-infrastructure#41`.
