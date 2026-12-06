# Belong QA — GetStream (video) skeleton

Belong already ships **GetStream Video** (`stream_video_flutter`) for preview group calls (#872 / #905). There is no `stream_chat` or activity-feed SDK in this repo; DMs use Appwrite/Firestore paths instead.

## QA flavor (`belong-beta`)

| Surface | SDK | QA notes |
| --- | --- | --- |
| Group video + guest invite links | `stream_video_flutter` | Mint at `https://belong-qa.refugesite.com/functions/v1/mint-stream-call-token` when `FLAVOR=qa`, preview compiled, and no `STREAM_TOKEN_ENDPOINT` override |
| Community feed / DMs | Not Stream | Unchanged in this skeleton |

Code lives in `lib/src/features/group_call/data/belong_qa_stream_environment.dart`. Token clients are still built through `buildLiveStreamTokenClient` in `group_call_flow.dart` — no second Stream client.

## Build flags (unchanged)

- `STREAM_VIDEO_PREVIEW=true` — compiles call UI
- `STREAM_TOKEN_ENDPOINT=https://…` — optional override; secrets stay off-device
- Never pass Stream API secrets as dart-defines

## Tests

`test/features/group_call/belong_qa_stream_environment_test.dart` — pure unit tests, no network.