# Belong environments, branches, and release state

Canonical reference for which site runs which code, how branches are protected, and how releases,
hotfixes, promotion, and rollback work in `neiljaywarner/refuge`. Verified on Mon Dec 28, 2026
(about 11:30 PM CT).

> "The Lord is my refuge and my fortress, my God, in whom I trust." (Psalm 91:2)
>
> **Tiny Prayer:** Lord, keep what is live safe and steady, and make the path from pre-production to
> production clear for everyone who cares for this community.

## 1. Environments

| Site | Role | Branch or commit served | Backend | Deploy trigger | Owner |
| --- | --- | --- | --- | --- | --- |
| `belongonthespectrum.web.app` | Live Belong 1.0 production | `3abfa99c` (Dec 4, 2026), tag `belong-1.0-prod-appwrite-baseline-2026-12-28` | Firebase Auth + Firestore, Appwrite for some functions | `v*` tag or manual Deploy run with `production=true` (after this PR merges to `main`: commit must be on `main` and the `production` environment needs approval) | Repository owner |
| `dev-belongonthespectrum.web.app` | Firebase pre-production, Appwrite era | `a679f76a` (`main` tip, built Dec 27, 2026), tag `belong-1.0-firebase-preprod-appwrite-baseline-2026-12-28` | Firebase Auth + Firestore, Appwrite | Push to `main` (Deploy workflow) | Repository owner |
| `belong-dev.refugesite.com` | RackNerd pre-production for Belong 1.1 | `develop` (last known `3b706750`) | PowerSync + the preprod API + Postgres | Manual redeploy of merged `develop` only | Green |

Evidence for the served commits:

- Production `version.json` has no git SHA, but the served `main.dart.js` embeds
  `3abfa99ca11928572fbcbfc6b97cd0e40268571d`, release label `prod-ship-1051`, and build time
  `1796364038000` ms = 2026-12-04 06:01:35 UTC. The HTTP `Last-Modified` of every production asset is
  the same second. No GitHub Actions run published production Hosting after the `v0.9.9` tag run on
  Nov 4, 2026, so this production build was published outside the Deploy workflow.
- Firebase pre-production `version.json` reports `"git_sha": "a679f76a71563920661094dca8cbc0d7a77abb02"`,
  `"release_tag": "ci-a679f76"`, built 2026-12-27 05:15:59 UTC, matching Deploy run 52061521556.
- Both Firebase bundles contain the Appwrite endpoint strings. The RackNerd bundle contains PowerSync.

### Firebase pre-production is frozen at the Dec 27 build

By decision of Dec 29, 2026 (12:24 AM CT), Firebase pre-production
`dev-belongonthespectrum.web.app` stays on the Dec 27 `main` build `a679f76a`, tagged
`belong-1.0-firebase-preprod-appwrite-baseline-2026-12-28`: frozen at the Dec 27 Appwrite-era build,
no redeploys without Neil's approval.

The Deploy workflow currently still deploys Firebase pre-production on every push to `main`. Before
merging a hotfix to `main`, get Neil's approval for that redeployment or confirm that the workflow
will not redeploy this site.

## 2. Branch policy

- `main` is the Belong 1.0 production line and stays the GitHub default branch (owner decision,
  Dec 28, 2026). Only Belong 1.0 hotfixes land on `main`, through a PR.
- `develop` is the Belong 1.1 integration branch (PowerSync + the preprod API + Postgres). It exists so
  1.1 work can never reach `main` or either Firebase site by accident. All 1.1 PRs target
  `develop` with an explicit `--base develop`.
- `develop` was deliberately not made the default branch: the default branch is what `gh` and the
  GitHub UI pick when no base is given, and changing it would also change which branch scheduled
  workflows and integrations treat as primary. Use `--base develop` instead.

### Why `develop` exists

On Dec 26, 2026 the owner approved building the PowerSync + preprod API work on a separate branch so
`main`, live Belong, and the Firebase pre-production site stay untouched. Pushes to `main` deploy
Firebase pre-production, and `v*` tags deploy production, so `develop` keeps 1.1 work away from both.

## 3. Defaults and protection

| Setting | Value |
| --- | --- |
| Default branch | `main` |
| PR base for Belong 1.1 work | `develop` (pass `--base develop`) |
| PR base for Belong 1.0 hotfixes | `main` |
| Ruleset `basic` (id 26742444) | Targets `refs/heads/main` and `refs/heads/develop`: no deletion, no force-push, PR required, squash merges only, required check `analyze-and-test` (strict), Copilot code review, no bypass actors |
| CI | Runs on PRs, and (after this PR merges) on pushes to `main` and `develop` |
| Deploy workflow | Push to `main` deploys Firebase pre-production; `v*` tag or manual `production=true` deploys production |
| `production` environment | Required reviewer: the repository owner |
| belong-dev redeploy | Manual only |

Baseline tags intentionally do not start with `v`, because `v*` tags trigger a production deploy.

## 4. Baseline tags

| Tag | Commit | Marks |
| --- | --- | --- |
| `belong-1.0-prod-appwrite-baseline-2026-12-28` | `3abfa99ca11928572fbcbfc6b97cd0e40268571d` | Live production Belong 1.0 (Appwrite era) |
| `belong-1.0-firebase-preprod-appwrite-baseline-2026-12-28` | `a679f76a71563920661094dca8cbc0d7a77abb02` | Firebase pre-production (Appwrite era), `main` tip |

Pushing these annotated tags started no workflow runs.

## 5. `main` hotfix procedure (Belong 1.0)

1. Open an issue in milestone **Belong 1.0 maintenance (main)** describing the live bug.
2. Branch from `main`, keep the fix minimal, and open a PR into `main`.
3. CI `analyze-and-test` must pass, and the PR needs one clean review.
4. Squash-merge only with Neil's approval for redeploying Firebase pre-production, unless the workflow will not redeploy it. The merge pushes `main`, which currently redeploys Firebase pre-production.
5. Production changes only through a `v*` tag on a `main` commit or a manual Deploy run with
   `production=true`, and only with the owner's approval on the `production` environment.
6. Mobile or web releases follow the existing release steps in `DEPLOYMENT.md`.
7. Cherry-pick or merge the hotfix into `develop` so 1.1 keeps it.

Live Belong 1.0 still calls Appwrite for direct-message mirroring, direct-message push, and account
deletion and restore. Whether to hotfix `main` or backport the `develop` Appwrite removal is tracked
as a decision issue in **Belong 1.0 maintenance (main)**.

## 6. Promotion bar (Belong 1.1 to production)

Belong 1.1 promotes only when it is at least as good as Belong 1.0 everywhere, better where it
counts, and nothing significant is worse. In most cases a member should not be able to tell the
difference, except that a bug they used to hit is gone.

The full screen-by-screen parity checklist lives in the tracking issue
[#1263 Belong 1.0 -> 1.1 parity checklist (develop)](https://github.com/neiljaywarner/refuge/issues/1263).
Milestones: **Belong v1.1 - Pre-Prod Demo & Parity Gate** (#18) for pre-production and parity
blockers, **Belong v1.1 - Production Cutover** (#19) for cutover-only work, and
**Belong v1.2 / Post-v1.1** (#20) for later work.

## 7. Rollback

- **Production Hosting:** roll back to the previous Hosting release in the Firebase console, or
  redeploy the baseline tag `belong-1.0-prod-appwrite-baseline-2026-12-28` through the release
  procedure with owner approval. Never move or delete the baseline tags.
  To restore Hosting without deploying Android, run the Deploy workflow with `production=true`
  and `deploy_android=false`.
- **Firebase pre-production:** only with Neil's approval, redeploy a known-good `main` commit, or roll back the Hosting release
  in the Firebase console.
- **belong-dev (RackNerd):** restore the previous web build from the backup recorded at the last
  redeploy, then re-run the smoke checks (`version.json`, `/`, sign-in, PowerSync).
- **Code:** revert through a PR into the affected branch. No force-push to `main` or `develop`.

## 8. Cross-check checklist

- [ ] Red: `develop` and belong-dev compared with live Belong 1.0; user-visible gaps filed or fixed.
- [ ] Red: baseline tag SHAs match the commits the live sites serve.
- [ ] Orange: procedures, ruleset, CI triggers, and deploy guard reviewed.
- [ ] Orange: confirm no workflow deploys on a non-`v*` tag.
- [ ] Product: parity checklist #1263 covers every screen and flow, marked same, better, or gap.
- [ ] Product: every open Belong 1.1 issue has one milestone (#18, #19, or #20) and one size label.
- [x] Owner: decide whether Firebase pre-production should stay on `main` or be frozen. Decided Dec 29, 2026: frozen at the Dec 27 Appwrite-era build, no redeploys without Neil's approval.
- [ ] Owner: decide the live 1.0 Appwrite path (hotfix `main` or backport the `develop` removal).
