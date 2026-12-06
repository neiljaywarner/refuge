# Belong QA parity

Host: `https://belong-qa.refugesite.com`  
Build label: `belong-beta` (`flutter run -t lib/main_qa.dart`)  
Compared with: `https://belongonthespectrum.web.app`

Feature parity is **not** done. This file only maps what production does today to this QA shell. The designated QA approver approves the QA site before any promotion to prod. Promotion also waits on the data-migration checklist (Firestore feed, Firebase Auth users, Appwrite DMs, feedback, and session audit).

`live` means the current production behavior is in this binary. `skeleton` means a pointer or preview exists and is not the feature. `missing` means this shell does not include it.

| Prod feature | QA status | Notes |
| :--- | :--- | :--- |
| Feed and spaces (Firestore) | live | Same app code. This shell does not copy prod data and does not deploy the host. |
| Search | live | Same app code. |
| Firebase Auth sign-in | live | Same app code. Accounts are not migrated here. |
| Direct messages | live | Still the Appwrite path. Not moved. |
| Feedback and voting | live | Still the current Appwrite / Firestore path. Not moved. |
| Session audit | live | Still Appwrite. Not moved. |
| Notifications | live | Existing FCM path. Unchanged. |
| Sensory themes, profile, memes, events | live | Present in this binary. |
| Group call (Stream Video preview) | skeleton | Existing compile-time preview flag. Not a QA product pass. |
| PowerSync (Postgres storage) | skeleton | `BelongQaPowerSyncConfig.endpoint` only. No sync client. |
| Mux | missing | Not in this shell. |
| GetStream product pass | missing | Not in this shell. |
