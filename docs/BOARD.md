# Keeper board

## NOW

| Line | Value |
|---|---|
| Current step | S10b in Review (code committed). Await CTO review. |
| Next step | CTO reviews S10b proof; then S11 manual check by Abhinav (release gate). |
| Block | External gate (not bypassed, S9): Apple must approve Endpoint Security entitlement for Keeper. After approval: signing+profiles, notarization, and System Settings extension approval by Abhinav on a test Mac. If refused, Keeper stays at level B and states that fact plainly. No block on S10b review/S11 manual check. |
| Last proof | S10b (commit 49835ec): `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. `xcodebuild ... test` TEST SUCCEEDED (205 tests passed, 0 failed, 0 skipped; xcresult totalTestCount 205, result Passed). Smoke: Debug app launched and quit cleanly via AppleScript (`QUIT_CONFIRMED`). Real ~/Library/Application Support/Keeper/keeper.sqlite on this Mac was pre-v3 (events/noise_counts/schema_migrations only); v4 migration proven by tests (fresh DB + v3->v4 data-preserving migration). Did not wait the full 5-minute live interval for a snapshot row; no row faked. No window titles/command lines/file contents/network/telemetry. No S11 work. No S9 entitlement claim; Keeper stays at level B. |
| Last update | 12 Dec 2026 |

## Rules

1. Read heart.lock first, then this board, then the decision file for your card.
2. One card in Doing at a time.
3. Move your card in the same commit as your work.
4. A card is Done only with proof in it: the commit hash and the test result.
5. A blocked card names its block here and in the NOW block.

## Flow

```mermaid
flowchart LR
    B[Backlog] --> N[Next] --> D[Doing] --> R[Review] --> DN[Done]
    D -->|Block| BL[Blocked]
    BL --> D
```

## Next

No card.

## Backlog

| Card | Step | Rests on | Proof |
|---|---|---|---|
| S11 | Manual check by Abhinav, then release | S10b, plan v1 | None yet |

## Doing

No card.

## Review

| Card | Step | Rests on | Proof |
|---|---|---|---|
| S10b | System snapshot (5-minute RAM, CPU, disk free, top apps by RSS) | S10, plan v1 (CTO locked picks 1-8 as recommended) | Commit 49835ec. Build: `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. Tests: `xcodebuild ... test` TEST SUCCEEDED (205 passed, 0 failed, 0 skipped; xcresult totalTestCount 205). Smoke: Debug app launched and quit cleanly via AppleScript (`QUIT_CONFIRMED`); v4 migration proven by tests (fresh + v3->v4). Full 5-minute live wait not performed; no row faked. Native capture only (Mach host stats, URL volume values, NSWorkspace+proc_pid_rusage); no shell-out; no window titles/command lines/file contents/network/telemetry. S9 gate unchanged (no entitlement claim; level B). |

## Done

| Card | Step | Proof |
|---|---|---|
| P1 | Decisions D-001 to D-011 locked | Commits e3c406e to the D-011 lock commit, each read back from GitHub |
| S0 | Setup: Mac clone pulled, Zed and OpenCode verified | Mac HEAD a9d54b9 read in the Zed keeper terminal; OpenCode project popupbutton read as keeper on main, 10 Dec 2026 |
| S1 | App skeleton: native menu bar app, owl face, empty floating panel | Commit 2874ee0; `xcodebuild ... build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (8 tests: 5 PanelControllerTests, 3 ConversationViewModelTests); smoke: built app launched, Info.plist LSUIElement=true, System Events reported visible:false/background only:true (no Dock window); GUI click/resize/Escape/click-away needs on-screen confirmation (panel mechanics covered by unit tests). Plan: docs/plans/S1-skeleton-plan.md |
| S2 | Watcher at level B: FSEvents at root scope, full records, noise as counts | Commit bfdd29c; `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (19 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 4 FileWatcherServiceTests; 0 failures). Smoke: built app launched (LSUIElement accessory), process stayed alive after creating/removing a scoped user-temp file (`$TMPDIR/keeper-s2-smoke.txt`), then quit cleanly; `noise-rules.json` bundled in app Resources. Routing proof by tests: user file => full record (path/time/size change, appName=nil), noise => count only, metadata-only size read (no file text read). |
| S3 | Store: one SQLite file, WAL, batched writes, backup copy | Commit 4cb32af (board proof hash 3181390 did not exist on GitHub; corrected to the S3 work commit, verified on main); `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (33 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 4 FileWatcherServiceTests, 7 SQLiteStoreTests, 5 SQLiteStoreSinkTests, 2 StoreBackupTests; 0 failures). Smoke: built Debug app launched, touched temp files in watched scope, clean quit; `sqlite3 ~/Library/Application\ Support/Keeper/keeper.sqlite "PRAGMA journal_mode; SELECT count(*) FROM events; SELECT count(*) FROM noise_counts;"` => `wal`, `440`, `24`; backup `keeper.backup.sqlite` present. No app code outside store wiring; no indexing/chat/permission UI/snapshot capture. |
| S4 | Permission ask at first run, plus the What Keeper cannot see panel | Commit 21bd039 (board proof hash d8eaf4a did not exist on GitHub; corrected to the S4 work commit, verified on main); `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (48 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 5 FileWatcherServiceTests, 7 SQLiteStoreTests, 5 SQLiteStoreSinkTests, 2 StoreBackupTests, 3 PermissionPreferencesTests, 2 FullDiskAccessCheckerTests, 4 WatchPolicyTests, 2 SightLimitsTests, 3 WhatKeeperCannotSeeViewModelTests; 0 failures). Smoke: fresh defaults launch showed permission gate (no watcher start; touched /tmp file produced 0 DB events before choice); pre-seeded picked-folder mode recorded inside picked folder (1 event) and blocked outside folder (0); excluded picked folder produced 0 events after restart; clean quit. GUI button/sheet visuals not automatable from shell. |
| S5 | Index: MiniLM in app, sqlite-vec, FTS5 hybrid, chunks on change | Commit 916de78 (verified on main by CTO, 10 Dec 2026); Plan: `docs/plans/S5-index-plan.md`. Build: `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. Tests: full suite 76 tests, 0 failures, 0 skipped (`xcrun xctest` on built KeeperTests.xctest; `xcodebuild test` runner hung before connecting on this Mac, env issue). Real MiniLM smoke (vendored ONNX Runtime 1.20.1 macOS arm64, pinned, in-process, no model server, no network at run time): dim=384 similar(cat/kitten)=0.388340 different(cat/quantum)=1.055770 different(kitten/quantum)=1.025010 (similar nearer=true). Missing-model-file path fails explicitly with `EmbeddingProviderError.modelUnavailable`. sqlite-vec 0.1.6 vendored C remains the index store; MiniLM assets bundled (model_quantized.onnx + vocab/tokenizer files). |
| S6 | Chat: Foundation Models default, answers from chunks only, file and date cited, no record no answer | Commit d4de7f1 (verified on main by CTO, 10 Dec 2026); Plan: `docs/plans/S6-chat-plan.md`. Build BUILD SUCCEEDED. Tests 105 passed, 0 failed, 0 skipped. Smoke: Debug app launched/quit cleanly. FM available=true on this Mac; no fake model answer. FM-unavailable path proven by tests. BYOK optional/off default, Keychain key, plain disclosure, HTTPS-only; no Ollama. |
| S7 | Chat panel: floating, resizable, citation chips open the file | Commit 76e07e5 (verified on main by CTO, 12 Dec 2026); Plan: `docs/plans/S7-panel-plan.md`. Manager+engineer review passes run against plan (scope, state ownership, in-flight close, citation safety, BYOK seam, no-guess failures). Code: `ConversationViewModel` state machine wired to `ChatService` (ChatAnswering seam), conversation UI states idle/asking/answered/no-record/error, citation chips (file name + date, tooltip path) open file via WorkspaceCitationOpener (missing-file plain notice), Escape/click-away close keeps in-flight answer (view-model-owned task), panel resizable/size persisted (S1 behavior kept), StatusItemController answering-state hook, BYOK settings sheet with disclosure-first flow + non-secret ChatSettingsStore + Keychain key store (BYOK off by default). Build: `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. Tests: `xcodebuild ... test` TEST SUCCEEDED (131 tests passed, 0 failed, 0 skipped; xcresult 131 Passed). Smoke: Debug app launched and quit cleanly (no regression). No history sidebar, no Ollama, no new answer logic, no S8/S9/telemetry. |
| S8 | Git read: commits, plus files touched with change counts, no diff text | Commit ddb0af4 (board proof hash e7f3fb3 did not exist on GitHub; corrected to the S8 work commit, verified on main by CTO, 12 Dec 2026). Plan: `docs/plans/S8-git-read-plan.md`. Code+tests: StoreSchema v3 git metadata/FTS (no diff cols), `GitRepoDetector` bounded walk-up, `GitLogReader` arg-array git metadata commands only (`rev-parse`, `log --max-count=200 --date=iso-strict --pretty=format:%x1e%H%x1f%h%x1f%an%x1f%aI%x1f%s --numstat`; no `-p/--patch/-U/--cc/show`), timeout/output cap, parse numstat counts/binary/rename; `GitStore` idempotent upsert/replace + FTS keyword search (no embeddings); `GitScanCoordinator`/`GitScanQueue` policy-gated scan (allowed roots+1 child level, event-driven), cooldown/head-hash dedupe, `.git`/store-internal ignored; `IndexingEventSink` notifies git queue for non-noise records only; chat merges git evidence, prompt/validator accept `[cite: commit <hash> | <date>]`; git citation chip opens repo folder in Finder (plain missing-folder notice). `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. `xcodebuild ... test` TEST SUCCEEDED (147 tests passed, 0 failed, 0 skipped; xcresult totalTestCount 147). Smoke: Debug app launched and quit cleanly. |
| S9 | Step up to level C: Endpoint Security system extension, writing app name in records (core build) | Commit bd4dcdb (board proof hash 5a39a8b did not exist on GitHub; corrected to the S9 work commit, verified on main by CTO, 12 Dec 2026). Build BUILD SUCCEEDED (`xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build`). Tests TEST SUCCEEDED (167 passed, 0 failed, 0 skipped). Smoke: Debug app launched and quit cleanly (AppleScript quit, `QUIT_CONFIRMED`). Real C code: pure ES mapper + handler (policy->noise->record, dedup 1s/path+kind+appName, close-modified-false dropped, app name display>executable>nil, metadata-only, no file text read), watch-level state (C only when extension installed+user approved+FDA+ES client started no error; else B; no fake approval), XPC handoff shape (`com.keeper.endpoint-security.xpc`, payload/protocol), panel Level row + status line + C-not-active app-name limit + never-claims-full-sight. No v4 migration; app_name NULL rows remain valid. B fallback still only active runtime source. Extension Xcode target not added (needs Apple-approved entitlement/profile/signing values); placeholder shell at `app/KeeperEndpointSecurity/main.swift` not wired. External gate still standing: Apple entitlement request by Abhinav, then signing/profiles, notarization, System Settings approval. No Apple approval claimed. |
| S10 | Polish: all designed states, final owl face art + small/slow motion with Reduce Motion, dark mode/vibrancy native-only, no state-change sound, empty states with one plain line + one clear action | Commit 3020582 (verified on main by CTO, 12 Dec 2026). `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. `xcodebuild ... test` TEST SUCCEEDED (184 tests passed, 0 failed, 0 skipped; xcresult totalTestCount 184). Smoke: Debug app launched and quit cleanly via AppleScript (`QUIT_CONFIRMED`). Plan: `docs/plans/S10-polish-plan.md`. |
