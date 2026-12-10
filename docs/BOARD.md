# Keeper board

## NOW

| Line | Value |
|---|---|
| Current step | S5: Index (MiniLM in app, sqlite-vec, FTS5 hybrid, chunks on change) (implementation in Review; CTO verify next) |
| Next step | CTO verification of S5, then S6 plan |
| Block | None |
| Last proof | S5: (commit hash recorded by CTO from GitHub; not written here) `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (75 tests, 0 failures, 0 skipped; includes prior 48 + 27 S5 tests). Smoke (real sqlite-vec/FTS5 C harness + real XCTest host pipeline): vec0_create=0 fts_create=0 vec_insert_step=101(SQLITE_DONE=101) fts_match_count=1 vec_query rowid=1 distance=0.0; index pipeline smoke status=indexed indexed_files=1 chunks=1 fts_hits=1 vec_hits=1 hybrid_hits=1; after_change chunks=1; after_delete chunks=0 file_status=missing. |
| Last update | 10 Dec 2026 |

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
| S6 | Chat: Foundation Models default, answers from chunks only, file and date cited, no record no answer | D-006 | None yet |
| S7 | Chat panel: floating, resizable, citation chips open the file | D-010 | None yet |
| S8 | Git read: commits, plus files touched with change counts, no diff text | D-007 | None yet |
| S9 | Step up to level C: Endpoint Security system extension, writing app name in records | D-002 | None yet |
| S10 | Polish: all designed states, sound, motion, dark mode, reduce motion | D-009, plan v1 | None yet |
| S11 | Manual check by Abhinav, then release | Plan v1 | None yet |

## Doing

No card.

## Review

| Card | Step | Rests on | Proof |
|---|---|---|---|
| S5 | Index: MiniLM in app, sqlite-vec, FTS5 hybrid, chunks on change | D-005 | Plan: `docs/plans/S5-index-plan.md`. Build: `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED. Tests: `xcodebuild ... test` TEST SUCCEEDED (75 tests, 0 failures, 0 skipped; 48 prior + 27 S5). Smoke (real): sqlite-vec+FTS5 same DB vec0_create=0 fts_create=0 vec_insert_step=101(SQLITE_DONE=101) fts_match_count=1 vec_query rowid=1 distance=0.0; pipeline status=indexed indexed_files=1 chunks=1 fts_hits=1 vec_hits=1 hybrid_hits=1; after_change chunks=1; after_delete chunks=0 file_status=missing. Deps: sqlite-vec 0.1.6 amalgamation (vendored C). MiniLM assets bundled (model_quantized.onnx ~22MB + vocab/tokenizer files) with 256-token WordPiece tokenizer; ORT runtime not linked in this build so embedder fails explicitly (model unavailable, no silent swap) while deterministic embedder proves full index/search pipeline. |

## Done

| Card | Step | Proof |
|---|---|---|
| P1 | Decisions D-001 to D-011 locked | Commits e3c406e to the D-011 lock commit, each read back from GitHub |
| S0 | Setup: Mac clone pulled, Zed and OpenCode verified | Mac HEAD a9d54b9 read in the Zed keeper terminal; OpenCode project popupbutton read as keeper on main, 10 Dec 2026 |
| S1 | App skeleton: native menu bar app, owl face, empty floating panel | Commit 2874ee0; `xcodebuild ... build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (8 tests: 5 PanelControllerTests, 3 ConversationViewModelTests); smoke: built app launched, Info.plist LSUIElement=true, System Events reported visible:false/background only:true (no Dock window); GUI click/resize/Escape/click-away needs on-screen confirmation (panel mechanics covered by unit tests). Plan: docs/plans/S1-skeleton-plan.md |
| S2 | Watcher at level B: FSEvents at root scope, full records, noise as counts | Commit bfdd29c; `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (19 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 4 FileWatcherServiceTests; 0 failures). Smoke: built app launched (LSUIElement accessory), process stayed alive after creating/removing a scoped user-temp file (`$TMPDIR/keeper-s2-smoke.txt`), then quit cleanly; `noise-rules.json` bundled in app Resources. Routing proof by tests: user file => full record (path/time/size change, appName=nil), noise => count only, metadata-only size read (no file text read). |
| S3 | Store: one SQLite file, WAL, batched writes, backup copy | Commit 4cb32af (board proof hash 3181390 did not exist on GitHub; corrected to the S3 work commit, verified on main); `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (33 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 4 FileWatcherServiceTests, 7 SQLiteStoreTests, 5 SQLiteStoreSinkTests, 2 StoreBackupTests; 0 failures). Smoke: built Debug app launched, touched temp files in watched scope, clean quit; `sqlite3 ~/Library/Application\ Support/Keeper/keeper.sqlite "PRAGMA journal_mode; SELECT count(*) FROM events; SELECT count(*) FROM noise_counts;"` => `wal`, `440`, `24`; backup `keeper.backup.sqlite` present. No app code outside store wiring; no indexing/chat/permission UI/snapshot capture. |
| S4 | Permission ask at first run, plus the What Keeper cannot see panel | Commit 21bd039 (board proof hash d8eaf4a did not exist on GitHub; corrected to the S4 work commit, verified on main); `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` BUILD SUCCEEDED; `xcodebuild ... test` TEST SUCCEEDED (48 tests: 5 PanelControllerTests, 3 ConversationViewModelTests, 2 ChangeRecordTests, 3 NoiseRuleMatcherTests, 2 WatchScopeTests, 5 FileWatcherServiceTests, 7 SQLiteStoreTests, 5 SQLiteStoreSinkTests, 2 StoreBackupTests, 3 PermissionPreferencesTests, 2 FullDiskAccessCheckerTests, 4 WatchPolicyTests, 2 SightLimitsTests, 3 WhatKeeperCannotSeeViewModelTests; 0 failures). Smoke: fresh defaults launch showed permission gate (no watcher start; touched /tmp file produced 0 DB events before choice); pre-seeded picked-folder mode recorded inside picked folder (1 event) and blocked outside folder (0); excluded picked folder produced 0 events after restart; clean quit. GUI button/sheet visuals not automatable from shell. |
