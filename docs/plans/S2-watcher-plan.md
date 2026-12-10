# S2 plan: watcher at level B

| Field | Value |
|---|---|
| Card | S2 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-002, D-003, S1 (skeleton) |

## Goal

Add a root-scope file watcher that runs at D-002 level B: Full Disk Access plus FSEvents over the home folder and user temp folders. The watcher emits one full metadata record per user-file event and one count-only signal per noise-path event (D-003). S2 builds the watcher, record model, noise config, and an in-memory sink boundary. It does not add SQLite, indexing, chat, permission UI, or Endpoint Security.

## Scope (in)

- Level B watch scope only (D-002 first step): `NSHomeDirectory()` and the user's temp folders (resolved real paths, including `NSTemporaryDirectory()` and its parent user temp roots as needed so temp writes inside `/var/folders/...` are covered). No system-wide `/` watch.
- FSEvents stream configured for file-level events (`kFSEventStreamCreateFlagFileEvents`) with root paths from the scope above.
- One `ChangeRecord` per user-file event with: `path` (String), `eventTime` (Date), `sizeChange` (Int64, signed delta when a before size is known; see Limits), `sizeBytesAfter` (Int64?, nil when file is gone), `eventKind` (create/modify/delete/rename/other), `appName` (String?, always nil at B). No file content field.
- Noise classification by a named list in config (`app/Keeper/Config/noise-rules.json`, bundled resource). Each rule has a stable `id`, a human name, and a match rule (path prefix or glob pattern) so counts can be attributed to a named rule.
- Noise events produce count-only signals (`NoiseCount`) keyed by rule id; no path/content record is stored for noise.
- A `WatcherEventSink` protocol with two methods: accept a full `ChangeRecord` and accept/increment a noise count. S2 provides an in-memory sink for tests and app wiring; S3 replaces it with the SQLite sink.
- `FileWatcherService` owns stream lifecycle (start/stop), path normalization, noise classification, size lookup, and sink dispatch.
- Size is read via file metadata (`FileManager`/`stat` attributes) at event time. File text is never read at watch time (D-003).
- Unit tests for record model, noise-rule matching, size-delta calculation, and watcher event routing (using a fake sink / injected file-metadata provider; no real FSEvents dependency in unit tests).

## Scope (out)

- No SQLite store, WAL, batching, or backup (S3, D-004).
- No permission ask / Full Disk Access UI (S4). S2 assumes FDA may or may not be granted; watcher reports start/permission status but does not present the ask.
- No indexing, embeddings, FTS5, or sqlite-vec (S5, D-005).
- No chat, LLM, or query-time text read path (S6) — but the design must not block it: records keep path/time/size metadata only.
- No writing app name capture; `appName` stays nil at level B (D-002, D-003). Endpoint Security extension is S9.
- No system snapshot (RAM/CPU/disk/top apps every 5 min) — plan v1 phase 2 mentions snapshots; schedule as a small follow-on inside S2/S3 only if S3 store is ready, else defer (see Open questions).
- No git read (S8).
- No UI changes beyond optional debug/status wiring not required for proof. Panel/chat stay as S1.

## Layout

New code stays under `app/Keeper/`. Config lives as a bundled resource, not root-level clutter.

```
app/
  Keeper/
    Watcher/
      FileWatcherService.swift      # FSEventStream lifecycle, event dispatch
      FSEventsStream.swift          # thin wrapper around FSEventStream C API
      WatchScope.swift              # resolves level-B roots (home + user temp folders)
      ChangeRecord.swift            # record model (path, time, size change, appName=nil)
      ChangeEventKind.swift         # create/modify/delete/rename/other
      NoiseRules.swift              # rule model + JSON config loader
      NoiseRuleMatcher.swift        # normalizes paths, matches named rules
      NoiseCount.swift              # count-only signal (rule id/name, count delta, time window)
      WatcherEventSink.swift        # protocol boundary for S3 store
      InMemoryWatcherSink.swift     # test/dev sink (records + counts)
      FileMetadataReader.swift      # stat/attributes reader (protocol + FileManager impl)
    Config/
      noise-rules.json              # named noise list (config, not code guesses)
    ...existing S1 files...
  KeeperTests/
    ChangeRecordTests.swift
    NoiseRuleMatcherTests.swift
    FileWatcherServiceTests.swift
    WatchScopeTests.swift
    ...existing S1 tests...
```

## Files to create

| File | Responsibility |
|---|---|
| `app/Keeper/Watcher/ChangeRecord.swift` | Value type for one user-file event: `id`, `path`, `eventTime`, `eventKind`, `sizeBytesAfter`, `sizeChange`, `appName` (optional, nil at B). Equatable/Codable for testing. |
| `app/Keeper/Watcher/ChangeEventKind.swift` | Enum for event kind derived from FSEvents flags. |
| `app/Keeper/Watcher/WatchScope.swift` | Computes/resolves level-B roots: home + user temp folders. Returns canonicalized, deduped paths. Documents why these roots match D-002. |
| `app/Keeper/Watcher/NoiseRules.swift` | Codable config model (`NoiseRule`: `id`, `name`, `match` with prefix/glob) and loader from bundled `noise-rules.json`. |
| `app/Keeper/Watcher/NoiseRuleMatcher.swift` | Normalizes a path and returns the matching noise rule (or nil for user file). Pure logic, no FS side effects. |
| `app/Keeper/Watcher/NoiseCount.swift` | Value type for a noise signal: rule id, rule name, event time; sink decides aggregation. No file path/content. |
| `app/Keeper/Watcher/WatcherEventSink.swift` | Protocol: `receive(record: ChangeRecord)` and `receiveNoise(_ noise: NoiseCount)`. |
| `app/Keeper/Watcher/InMemoryWatcherSink.swift` | Thread-safe in-memory sink collecting records/counts for tests and smoke runs. |
| `app/Keeper/Watcher/FileMetadataReader.swift` | Protocol for size/exists lookup; `DefaultFileMetadataReader` uses `FileManager.attributesOfItem`. Enables deterministic tests without touching disk. |
| `app/Keeper/Watcher/FSEventsStream.swift` | Small wrapper around FSEventStream create/start/stop/callback. Isolates C API from service logic. |
| `app/Keeper/Watcher/FileWatcherService.swift` | Orchestrates scope, stream, matcher, metadata reader, and sink. Applies D-003 rule: user file => full record, noise => count only. Never reads file text. |
| `app/Keeper/Config/noise-rules.json` | Named noise list (e.g. browser caches, DerivedData/build, Logs, `.git` objects, Xcode temp, node_modules cache churn). Config, not code. |
| `app/KeeperTests/ChangeRecordTests.swift` | Record field/encoding tests; confirms `appName` is nil by default. |
| `app/KeeperTests/NoiseRuleMatcherTests.swift` | Rule matching, normalization, prefix/glob behavior, and "user file not matched" cases. |
| `app/KeeperTests/FileWatcherServiceTests.swift` | Routing tests with fake stream callbacks/metadata: user file emits record, noise emits count, no text read path exists. |
| `app/KeeperTests/WatchScopeTests.swift` | Scope includes home and temp roots; paths are canonicalized/deduped. |

Files to modify (minimal):

| File | Change |
|---|---|
| `app/Keeper.xcodeproj/project.pbxproj` | Add new source/resource/test files and `Config/noise-rules.json` to the right targets (explicit references, per S1 plan). |
| `app/Keeper/AppDelegate.swift` | Create and hold a `FileWatcherService` instance; start on launch, stop on terminate. No new UI. |

## Build and test commands

All commands run from repo root (`/Volumes/Bolt-SD/Projects/Labs/keeper`).

Build:

```sh
xcodebuild \
  -project app/Keeper.xcodeproj \
  -scheme Keeper \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run tests:

```sh
xcodebuild \
  -project app/Keeper.xcodeproj \
  -scheme Keeper \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  test
```

Focused S2 tests (once target exists):

```sh
xcodebuild \
  -project app/Keeper.xcodeproj \
  -scheme Keeper \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:KeeperTests/NoiseRuleMatcherTests \
  -only-testing:KeeperTests/ChangeRecordTests \
  -only-testing:KeeperTests/WatchScopeTests \
  -only-testing:KeeperTests/FileWatcherServiceTests \
  test
```

## Tests to write

| Test | What it proves |
|---|---|
| `ChangeRecordTests.testLevelBRecordHasNoAppName` | A B-scope record stores path/time/size change and `appName == nil` (D-002/D-003). |
| `ChangeRecordTests.testDeletedEventCarriesNilSizeAfter` | Delete/rename-away events can represent missing file size without crashing. |
| `NoiseRuleMatcherTests.testMatchesNamedCacheRule` | A known cache path matches a named rule from config (not ad hoc code). |
| `NoiseRuleMatcherTests.testUserFileDoesNotMatchNoiseRules` | A normal user document path returns no noise rule. |
| `NoiseRuleMatcherTests.testNormalizesPathBeforeMatch` | Equivalent paths (`~`, symlink-resolved/standardized form as defined) classify consistently. |
| `WatchScopeTests.testIncludesHomeAndTempRoots` | Scope contains home and user temp roots required by D-002. |
| `WatchScopeTests.testDedupesCanonicalRoots` | Overlapping/canonical-equivalent roots are not watched twice. |
| `FileWatcherServiceTests.testUserFileEventEmitsFullRecord` | A user-file event produces one full `ChangeRecord` sent to sink. |
| `FileWatcherServiceTests.testNoiseEventEmitsCountOnly` | A noise-path event increments/emits noise count and does not emit a full record. |
| `FileWatcherServiceTests.testNoFileTextReadAtWatchTime` | Service uses metadata reader only; no content-read API is called (fake reader proves boundary). |
| `FileWatcherServiceTests.testSizeChangeUsesPreviousKnownSize` | When a previous size is known, `sizeChange` is after-before; otherwise nil/defined fallback. |

## Steps in order

1. **Confirm base.** `git pull --ff-only` (done). Read board + D-002/D-003/plan-v1 (done).
2. **Add record/config types.** Create `ChangeEventKind`, `ChangeRecord`, `NoiseCount`, `NoiseRules`, and `Config/noise-rules.json` with an initial named list (cache/build/log/temp-churn paths) marked as config.
3. **Add pure classifiers.** Implement `NoiseRuleMatcher` and `WatchScope` with canonical path normalization.
4. **Add sink boundary.** Create `WatcherEventSink` and `InMemoryWatcherSink` so S2 is testable without S3 SQLite.
5. **Add metadata reader.** Create `FileMetadataReader` protocol + default FileManager implementation; no content-read method.
6. **Add FSEvents wrapper.** Implement `FSEventsStream` (file-events flag, create/start/stop, callback dispatch).
7. **Add service orchestration.** Implement `FileWatcherService`: resolve scope, subscribe to stream, classify each path, stat size metadata, emit record or noise count.
8. **Wire app lifecycle.** Start watcher in `AppDelegate` on launch; stop on terminate. Keep no UI changes.
9. **Register files in Xcode project.** Update `project.pbxproj` (and scheme if needed) for new sources/resources/tests.
10. **Write tests and run build/tests.** Run focused tests, then full `xcodebuild ... test`.
11. **Manual smoke (dev machine).** Run app; touch a file under home and confirm in-memory sink/debug log shows a full record; trigger a known noise path and confirm count-only signal. Confirm no file content reads in code path.
12. **Record proof.** Move S2 card with commit hash and test result when implemented (future step; not this plan step).

## Risks

- **FSEvents is directory-coalesced.** Even with file-events flags, bursts may coalesce or drop intermediate states. S2 records observed events, not a forensic guarantee; store layer (S3) must tolerate duplicates.
- **"Size change" needs a baseline.** For a first-seen path there is no prior size in memory. Plan defines `sizeChange` as `sizeBytesAfter - previousKnownSize` when known, else nil; `sizeBytesAfter` is always recorded when stat succeeds. S3 can compute richer deltas later from stored history.
- **Temp-folder scope is subtle.** macOS user temp paths live under `/var/folders/...` and can be symlinked. `WatchScope` must canonicalize and include the right roots without widening to all of `/var`.
- **Noise list correctness.** A wrong rule hides real user work (D-003 limit). Keep rules named, small, and reviewable in config; log rule id on noise counts for audit.
- **Permission absence.** Without Full Disk Access, some roots/events will be unavailable; S2 must fail gracefully and surface status for S4 UI, not crash.
- **Project file churn.** `project.pbxproj` edits are merge-conflict prone; keep changes minimal and explicit.

## Done proof (for the implementation step)

- Commit hash with S2 code + board move.
- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` passes.
- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test` passes, including the S2 tests listed above.
- Manual smoke note: user-file event => full record (path/time/size change, no app name); noise-path event => count only; no file text read at watch time.

## Open questions

- **System snapshots (plan v1 phase 2):** "every 5 minutes: RAM/CPU/disk/top apps" is in plan v1 but not in S2 card text. S2 should not silently expand; propose S2.1 or fold into S3/S4 depending on store readiness.
- **Noise rule seed set:** initial `noise-rules.json` needs Abhinav's review (browser cache paths, Xcode DerivedData, `~/Library/Caches`, `.git/objects`, `node_modules`, etc.) before implementation locks it.
- **Delete/rename size baseline:** confirm S3 will own historical before-size for accurate deltas across restarts; S2 keeps only in-memory previous size.
- **FSEvents latency/flags:** decide `kFSEventStreamCreateFlagFileEvents` + latency value (e.g. 1s) during implementation for 8 GB Mac cost (D-003 reason 3).
