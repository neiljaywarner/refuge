# Analytics: what we measure and why

> A plain-English picture for organizers, partners, and anyone who is not living in the code. Technical details and links follow. This page is in the repo at `docs/wiki/Analytics-Overview.md` and on the [Wiki tab](https://github.com/neiljaywarner/refuge/wiki/Analytics-Overview).

Wiki pages live in [`docs/wiki/`](https://github.com/neiljaywarner/refuge/tree/main/docs/wiki) and are published to the [GitHub Wiki](https://github.com/neiljaywarner/refuge/wiki) when they land on `main`. In-wiki links below go to the Wiki tab (they also work from the repository). To open the Markdown source, use the `docs/wiki/` path.

## In one minute

Belong measures just enough to keep the app reliable and to see, in coarse terms, which kinds of clients are opening it. We do not build profiles of individual members. We do not store raw IP addresses, email addresses, user ids, display names, GPS, or device ids.

There are two separate buckets:

1. **Health and journeys**, in Firebase: crashes, and a short list of product events such as “opened a space,” “changed the sensory theme,” or “published a reflection.”
2. **Session audit**, in Appwrite on production: one small row when the app starts, covering platform (web, Android, or iOS), OS, app version, a coarse place, and the time.

[PowerSync](https://github.com/neiljaywarner/refuge-demo) is a demo in a different repo and server. It is not part of production analytics, and it does not replace Appwrite. Production stays on Appwrite until Bruce approves a change ([#1016](https://github.com/neiljaywarner/refuge/issues/1016)).

## What we measure

### Health and journeys (Firebase)

Used so we can tell if a release is crashing and whether the main paths still work.

- Crashes and handled errors. Before a crash or error payload leaves the app, Belong scrubs email addresses and some secret shapes (URLs with credentials, bearer tokens, JWT-shaped values, and invite-shaped strings). That is not a complete filter for every possible secret. Firebase Crashlytics also stores its own installation identifiers with crash reports.
- Product events already wired in the app, including: space viewed, sensory theme changed, bottom tab selected, screen viewed, feature vote, feedback intent, reflection published, event RSVP, call joined or failed, and a notification opened. These are counts and coarse labels (for example a space slug or a theme name), not the text of a post or a member’s name.
- A local ring buffer on the device so developers can inspect the same events offline.

PostHog is written up as a possible later collector for funnels. It is not live unless a build-time key is set, and product conversion analytics are not a current production system ([#410](https://github.com/neiljaywarner/refuge/issues/410)).

### Session audit (Appwrite, production)

Used so operators can see the mix of clients during soft launch: web vs phone, which app versions are in the wild, and a coarse place (a country code, or a timezone city such as `Chicago` when that is all we have — never GPS).

- The phone does **not** write the Appwrite table itself. When an admission URL is configured, it posts a sanitized snapshot to a small admission server, which is the only writer.
- City counts are weekly totals of those coarse place labels. An IP address is not a city. [#1015](https://github.com/neiljaywarner/refuge/pull/1015) drops IP-like values from new rows, including an address stuck to a word with an underscore. If an older weekly summary already has an IP-like city key, that key is folded into `unknown` the next time the weekly tool reads that week in order to prune raw rows. A stored week that is not being pruned is left as-is until then.
- This audit is **not** what keeps a Free Appwrite project from pausing. Runtime traffic does not count as Console activity. The weekly Console visit (or a paid plan) is still required. See the [session-audit runbook](https://github.com/neiljaywarner/refuge/wiki/Appwrite-Free-Tier-Inactivity-and-Session-Audit).

## Why we measure it

- Catch a crashing build before a Friday friendlies session.
- Know whether people are actually on the version we just shipped.
- See whether most sessions are on the website or on a phone, so we know where to test.
- Get a rough sense of region for “are people finding Belong,” not for marketing profiles.
- Keep a short, privacy-safe record we can fold into weekly totals instead of storing raw rows forever.

## Privacy and retention

**In the session audit we do not store:** email, user id, display name, raw IP address, precise GPS, device id, or advertising id. Crash reports are a separate path: they go through Firebase Crashlytics, which has its own installation identifiers, and Belong scrubs emails and the secret shapes listed above before a payload leaves the app.

**Session rows** are kept until about **2,000 rows** or **8 weeks**, whichever comes first, then folded into a weekly summary (session count plus counts by platform, OS, app version, and coarse city). Those limits are **best-effort**: a weekly tool checks them; nothing enforces them every minute, so the table can go over between runs.

A known follow-up: if that weekly tool writes a summary and then fails to delete the raw rows, a retry can double-count. That is documented today and tracked in [#1014](https://github.com/neiljaywarner/refuge/issues/1014).

## Where the data lives

| Kind | Lives in | Notes |
| --- | --- | --- |
| Crashes and product events | Firebase (Crashlytics and Analytics) | Production and dev flavors. Not Appwrite, not PowerSync. |
| Session audit raw rows and weekly city counts | Appwrite (production) | Until Bruce approves a change ([#1016](https://github.com/neiljaywarner/refuge/issues/1016)). |
| Local diagnostic buffer | On the device, and in developer consoles | Does not replace the two systems above. |
| PowerSync | refuge-demo only | Demo / sales experiment. Not connected to this data. |

## What decisions this supports

- Do we need a hotfix for this release?
- Is anyone still on an old build we should stop supporting in docs or tests?
- Are most people on web, Android, or iOS this week?
- Did a friendlies push actually bring new sessions, in coarse terms?

It does **not** support “who is this person” questions, advertising audiences, or precise location.

## Where pull request #1015 fits

[#1015](https://github.com/neiljaywarner/refuge/pull/1015) was a small production-side cleanup, not a new analytics product:

- Stop treating an IP address as a city in the weekly counts, including odd shapes such as an address after an underscore.
- Document the column types and sizes for both audit tables, and say clearly that the 2,000-row / 8-week limits are best-effort.
- Fix the Home page link to the session-audit guide so it opens from the repository (the `.md` suffix).

It does not change what we measure, and it has nothing to do with PowerSync. Two items remain for people, not for that PR: the Console **Lock the table** step in the [session-audit runbook](https://github.com/neiljaywarner/refuge/wiki/Appwrite-Free-Tier-Inactivity-and-Session-Audit) (turn off public create on the live table), and making the weekly prune safe to retry ([#1014](https://github.com/neiljaywarner/refuge/issues/1014)).

## Technical details and further reading

- Runbook, table schema, admission server, retention, and **Lock the table**: [Appwrite Free-tier inactivity and session audit](https://github.com/neiljaywarner/refuge/wiki/Appwrite-Free-Tier-Inactivity-and-Session-Audit) ([source](https://github.com/neiljaywarner/refuge/blob/main/docs/wiki/Appwrite-Free-Tier-Inactivity-and-Session-Audit.md))
- Crash reporting, Firebase events, and the local buffer: [Observability: Crashlytics, Analytics, and diagnostics](https://github.com/neiljaywarner/refuge/wiki/Observability-Crashlytics-Analytics-and-Diagnostics) ([source](https://github.com/neiljaywarner/refuge/blob/main/docs/wiki/Observability-Crashlytics-Analytics-and-Diagnostics.md)) and the engineering note [`docs/OBSERVABILITY_AND_ANALYTICS.md`](https://github.com/neiljaywarner/refuge/blob/main/docs/OBSERVABILITY_AND_ANALYTICS.md)
- Production vs demo backends: [#1016](https://github.com/neiljaywarner/refuge/issues/1016)
- Code: `lib/src/core/firebase/community_analytics_service.dart` (product events), `lib/src/core/appwrite/client_session_audit.dart` (session snapshot), `lib/src/core/appwrite/client_session_audit_retention.dart` (weekly counts and IP-safe city keys)
