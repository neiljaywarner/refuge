# Stream Video credentials (names only)

Operator notes for [#874](https://github.com/neiljaywarner/refuge/issues/874) and the off-client mint in [#875](https://github.com/neiljaywarner/refuge/issues/875), under preview [#872](https://github.com/neiljaywarner/refuge/issues/872) and epic [#871](https://github.com/neiljaywarner/refuge/issues/871). This page lists environment names. Token minting lives on the server. It does not open the call UI or roll the feature to production.

> *"I praise you because I am fearfully and wonderfully made; your works are wonderful, I know that full well."* — **Psalm 139:14**

> **Tiny Prayer:** Lord, keep every Stream secret off the public page, and keep our small-group calls gentle, private, and safe.

## Names

| Name | Who reads it | Where to set it |
| --- | --- | --- |
| `STREAM_API_KEY` | Mint function, and the client after a mint | Local process env, preview/CI secrets, Firebase or Supabase function secrets |
| `STREAM_API_SECRET` | Server / operator only | Same secret stores. Never a Flutter `--dart-define`, never a client bundle |
| `STREAM_APP_ID` | Optional | Only when the Stream dashboard shows an app id that is not the API key |

The client joins with `STREAM_API_KEY` plus a **server-minted** user token. `STREAM_API_SECRET` stays on the mint. If `STREAM_API_KEY` is missing or blank, `StreamVideoConfig.isConfigured` is false. That flag reports local presence only. It does not currently hide the preview call UI. Preview join still depends on `STREAM_VIDEO_PREVIEW` and a token endpoint, and the mint still refuses a token when its own `STREAM_API_KEY` or `STREAM_API_SECRET` is unset. The reader does not throw and does not log secret material.

[#875](https://github.com/neiljaywarner/refuge/issues/875) adds Firebase HTTPS `mintStreamUserToken`. A signed-in, non-anonymous member sends a Firebase ID token. The function returns `{ token, expiresAt }`. `HttpStreamCallTokenProvider` fetches that JWT and never holds `STREAM_API_SECRET`. Unauthenticated requests get HTTP 401. A missing secret gets HTTP 503 with a calm error and no secret text.

Copy [`.env.example`](https://github.com/neiljaywarner/refuge/blob/main/.env.example) to a local `.env` only on a machine you control, then fill values there. Git ignores `.env` and other real env files. Do not paste live values into issues, pull requests, screenshots, or this wiki.

## Local env

```bash
# Names only. Fill values in your shell or a gitignored .env — never in git.
export STREAM_API_KEY=
export STREAM_API_SECRET=
export STREAM_APP_ID=
```

A CLI or mint process may pass `Platform.environment` into `StreamVideoConfig.fromMap`. Flutter compile-time reads use `StreamVideoConfig.fromDefines()`, which loads `STREAM_API_KEY` and `STREAM_APP_ID` from `--dart-define` and **never** reads `STREAM_API_SECRET`.

## Preview and CI secrets

Store `STREAM_API_KEY` and `STREAM_API_SECRET` as preview or CI secrets, or as function secrets on the mint. Default CI runs with the names unset, so `flutter test` does not need live Stream credentials.

Do not pass `STREAM_API_SECRET` to `flutter build`, `flutter run`, or `tool/deploy_dev_web.dart`. Preview join still uses `STREAM_VIDEO_PREVIEW` and `STREAM_TOKEN_ENDPOINT` as described in [Stream video preview](https://github.com/neiljaywarner/refuge/blob/main/docs/wiki/Stream-Video-Preview.md).

## Code

`lib/src/features/group_call/data/stream_video_config.dart` is the typed reader. Tests inject a map of clearly fake values such as `test-key`. They never use dashboard credentials.
