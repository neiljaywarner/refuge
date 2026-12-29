# Belong preprod API

Preprod duplicate of the Appwrite pieces Belong uses today. Production builds
do not call this process. Appwrite Cloud stays in place until a later cutover.

This follows the RackNerd tenant layout in
[neiljaywarner/refuge-demo](https://github.com/neiljaywarner/refuge-demo)
`docs/wiki/ADRs.md`:

- ADR-001: Caddy terminates HTTPS and reverse-proxies `/api/*` and `/status`.
- ADR-002: one Serverpod container and one Postgres database per app. Belong
  gets `belong_preprod` / `belong_preprod_user`, not a shared `tenant_slug`.
- ADR-004: Serverpod 4, Redis off, future calls off.
- ADR-005: no PowerSync. The demo repo's later PowerSync proof is not part of
  this tenant.

Assumption: issue #1041 says "Auxano's ADR-001". Auxano's own repos do not
contain a Serverpod ADR-001 (the course POC ADR-0001 is about video hosting).
The working tenant pattern Auxano is meant to follow is the refuge-demo ADR
set above. This package copies that pattern for Belong.

## What it stores

| Appwrite piece | Preprod route | Postgres table |
| --- | --- | --- |
| `dm-mirror` function and the spare mailbox | `POST /api/v1/dm-mirror`, `GET /api/v1/mailbox` | `dm_messages` |
| `dm-push` function | `POST /api/v1/dm-push` | `push_devices`, `push_outbox` |
| Feature votes | `POST` and `GET /api/v1/feature-votes` | `feature_votes` |
| Feedback notes and `feedback-forward` | `POST /api/v1/feedback` | `member_feedback` |
| Client session audit | `POST /api/v1/session-audit` | `client_session_audits` |
| Firestore backup rows | `PUT` and `GET /api/v1/backup/rows` | `backup_rows` |
| Account-deletion prefs | `POST /api/v1/account-deletion` | `account_deletions` |

Reflections stay on Firestore. `reflection_posts` stays disabled. Firebase
Auth, Hosting, Functions, and FCM stay. This API does not replace them.

The phone still writes the live direct message to Firestore, then asks this
API to keep the spare copy. The preprod mirror trusts the message fields the
signed-in app already stored. It does not re-read Firestore, because this
process has no Firebase admin credential.

Push delivery calls FCM HTTP v1 only when `BELONG_PREPROD_FCM_ACCESS_TOKEN`
is set. Otherwise the decision is stored in `push_outbox` with status
`queued` and the response says the credential is not configured. The access
token is not refreshed here.

Feedback GitHub filing runs only when a caller injects a filer. The default
process stores the note and returns `forwarded: false`.

Account-deletion rows store the member id, flavor, and timestamps. They do
not store the email address. Production flavor is refused.

Session audit is unauthenticated, rate limited, and rejects email and IP
text, matching the phone's admission rules. When the direct peer is a
private address, as Caddy is on the Docker network, the rate-limit key is
the client address from `X-Forwarded-For`. A public peer cannot choose that
address. Other member routes require a Firebase ID token, checked with
Firebase Auth ID token signatures (JWKS) for project `belongonthespectrum`, and the
member id must match that token. They also require
`X-Belong-Preprod-Token` when `BELONG_PREPROD_API_TOKEN` is set. Backup
routes always require `BELONG_PREPROD_BACKUP_TOKEN`.

Browser calls are limited to the dev, staging, and QA Firebase Hosting
origins, plus loopback. The production site is refused. `OPTIONS` answers
the preflight for `Content-Type` and `X-Belong-Preprod-Token`.

## Direct-message push (#1240)

The Flutter client sends a Firebase ID token as \`Authorization: Bearer ...\` to
\`POST /api/push/register\` and \`POST /api/push/direct-message\` on the same
gateway origin as PowerSync. \`belong-dev.refugesite.com\` must proxy
\`/api/push/*\` to this server (see \`ops/Caddyfile.snippet\`). These two routes do
not use the shared preprod header. They always verify the Firebase ID token.

- \`register\` stores \`{enabled, schedule, fcmToken}\` for the authenticated uid.
  Turning alerts off or choosing \`muted\` clears the stored device token.
- \`direct-message\` accepts only \`{messageId}\`, reads that message from Firestore
  with the caller's token, and returns 403 unless the caller sent it.
- \`push_devices\` and \`push_deliveries\` are server-only. Do not add them to
  PowerSync sync streams or the \`/batch\` allowlist.
- Set \`FCM_SERVICE_ACCOUNT_JSON\` only in the preprod server environment. The
  server obtains and refreshes its own FCM access token. Without it, sending
  returns \`sent: 0\` and \`push credential is not configured\`.
- Back up the database and previous server image before deploying.
  Migration \`0003_push_devices_uid.sql\` renames \`push_devices.member_id\` to \`uid\`
  and preserves existing rows. To roll back the server, first run
  \`ALTER TABLE push_devices RENAME COLUMN uid TO member_id;\` and
  \`DELETE FROM schema_migrations WHERE filename = '0003_push_devices_uid.sql';\`.

## Client flag

Default builds do not set these, and `FLAVOR=prod` ignores them.

```bash
--dart-define=FLAVOR=dev
--dart-define=BELONG_PREPROD_SERVERPOD=true
--dart-define=BELONG_PREPROD_API_URL=https://belong-preprod.refugesite.com
--dart-define=BELONG_PREPROD_API_TOKEN=<same value as the server>
```

`CLIENT_SESSION_AUDIT_URL`, when set, still wins over the preprod session route.

The backup CLI in `tool/firestore_appwrite_backup` still targets Appwrite on
this branch. Preprod backup support (`BACKUP_DESTINATION=preprod` and the
`BELONG_PREPROD_*` env vars for sync) lands in
[pull request #1077](https://github.com/neiljaywarner/refuge/pull/1077), not
here. Do not run the CLI to fill preprod until that pull request merges.
With `APPWRITE_API_KEY` set, a `--write` sync stores rows in Appwrite.
Without that key, the command fails.

## Deploy on the RackNerd VPS

This repository does not have the VPS SSH key, the Postgres superuser
password, or the Caddy host. The operator runs these steps on the VPS. Do
not point production Firebase Hosting at this API.

1. Create the database on the existing Postgres 16 container. The first-boot
   script will not run again. Substitute the container name if it is not
   `refuge-demo-postgres`.

   ```bash
   docker exec -i refuge-demo-postgres \
     psql -v ON_ERROR_STOP=1 -U postgres \
     -v belong_pw="$BELONG_PREPROD_DB_PASSWORD" \
     -f - < server/belong_preprod/ops/create_role.sql
   ```

2. Build and start a container named `belong-preprod-server` on the same
   Docker networks as `refuge-demo-server` (the internal database network and
   the network Caddy uses). Publish nothing on the host. Pass:

   | Variable | Required | Purpose |
   | --- | --- | --- |
   | `SERVERPOD_DATABASE_HOST` | yes | Postgres service name, usually `postgres` |
   | `SERVERPOD_DATABASE_PORT` | no | Default `5432` |
   | `SERVERPOD_DATABASE_NAME` | yes | `belong_preprod` |
   | `SERVERPOD_DATABASE_USER` | yes | `belong_preprod_user` |
   | `SERVERPOD_DATABASE_PASSWORD` | yes | Role password. Not committed. |
   | `SERVERPOD_SERVICE_SECRET` | yes | At least 20 characters. Written into the gitignored `config/passwords.yaml` on first boot. |
   | `BELONG_PREPROD_API_TOKEN` | yes before the hostname is public | Shared request header. Empty leaves non-backup routes open. |
   | `BELONG_PREPROD_BACKUP_TOKEN` | yes before backup sync | Backup route only. |
   | `BELONG_PREPROD_FCM_ACCESS_TOKEN` | no | Short-lived Google access token for FCM HTTP v1. Unset queues push rows. |
   | `runmode` | yes | `production` |

   Redis stays off. The image is `server/belong_preprod/Dockerfile`. On start
   the process applies every `.sql` file in `migrations/`.

3. Add `server/belong_preprod/ops/Caddyfile.snippet` to the VPS Caddyfile and
   reload Caddy. Create a DNS A record for `belong-preprod.refugesite.com` to
   the VPS address. Caddy obtains the certificate.

4. Check `https://belong-preprod.refugesite.com/status`. The JSON `tenant`
   field is `belong`. Then build a dev client with the dart-defines above.
   Production hosting workflows must not pass `BELONG_PREPROD_SERVERPOD`.
