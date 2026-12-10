# S3 plan: Store (SQLite, WAL, batched writes, backup copy)

| Field | Value |
|---|---|
| Card | S3 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-004, S2 (watcher sink boundary) |

## Goal

Add a local SQLite store that persists watcher output (full `ChangeRecord` rows and noise `NoiseCount` rows) through the existing `WatcherEventSink` boundary. S3 delivers one SQLite file in WAL mode, batched transactional writes, a timer checkpoint, and one local backup copy made with the SQLite backup API. It does not add indexing, chat, permission UI, snapshots, or Endpoint Security.

## Scope (in)

- One SQLite database file owned by the app: `~/Library/Application Support/Keeper/keeper.sqlite` (created on first run). Tests use a temp directory.
- WAL mode enabled at open (`PRAGMA journal_mode=WAL`).
- Safe pragmas for this workload: `PRAGMA synchronous=NORMAL` (durable across app crash with WAL; last committed transaction stands), `PRAGMA foreign_keys=ON`, `PRAGMA busy_timeout=5000`.
- Schema for S3 data only: `schema_migrations` (or `meta`) plus `events` and `noise_counts`. The DB file is the single store named by D-004; future steps add `system_snapshots` (phase 2/S3 follow-on or S3.x only if scheduled) and index tables (S5) in the same file via migrations.
- `SQLiteStore` owns DB open/close, pragmas, migrations, transactions, checkpoint, and backup.
- `SQLiteStoreSink` conforms to `WatcherEventSink`: receives `ChangeRecord` / `NoiseCount` from the watcher and enqueues them for batched persistence.
- Batched writes: in-memory queue drained on a count threshold (default 200 items) or time interval (default 2 seconds), whichever comes first, in one short transaction per flush. Empty queue => no transaction.
- Checkpoint on a timer (default 60 seconds) using `PRAGMA wal_checkpoint(PASSIVE)` to keep the WAL small (D-004 rule 4). On graceful close, flush pending work then run `PRAGMA wal_checkpoint(TRUNCATE)` (best effort).
- One local backup copy at `~/Library/Application Support/Keeper/keeper.backup.sqlite`, created/updated by `sqlite3_backup_init` / `sqlite3_backup_step` / `sqlite3_backup_finish` (D-004 rule 5, no raw file copy). Backup runs after a successful checkpoint on the backup timer (default 5 minutes) and on graceful close after final flush/checkpoint. Backup failure is logged and does not corrupt or block the main store.
- Read/query methods needed for proof and later steps (internal, no UI): count/list recent events, count/list recent noise counts, store status (path, WAL mode, pending batch size, last flush/checkpoint/backup time, last error). No chat/index API.
- `AppDelegate` wiring: replace the current in-memory sink with a `SQLiteStoreSink` backed by the app-support store; start watcher as before; on terminate stop watcher, flush store, checkpoint, backup, close.
- Unit tests for schema/migrations, record/noise round-trip, batch flush behavior, WAL mode, backup creation, and crash-safety boundary (unflushed batch not committed; committed batch survives reopen).

## Scope (out)

- No indexing, embeddings, FTS5, or sqlite-vec (S5, D-005).
- No chat, LLM, query UI, or citation logic (S6/S7).
- No permission ask / "What Keeper cannot see" panel (S4).
- No Endpoint Security / app-name capture (S9); `app_name` column remains nullable and stores `nil` for level B.
- No system snapshot capture (plan v1 mentions 5-minute snapshots; D-004 reserves the table in the same DB file, but capture/scheduler is not part of S3 unless explicitly scheduled). S3 only ensures the store can host that table later.
- No migration framework beyond a tiny schema-version gate (no external deps).
- No cloud sync, no export UI, no raw file-content storage.

## D-004 rule mapping

| D-004 rule | Plan |
|---|---|
| 1. One SQLite file holds all tables: events, noise counts, system snapshots, and index tables from D-005 | One file `keeper.sqlite` in Application Support. S3 creates `events` + `noise_counts` + schema metadata; later steps add tables by migration in the same file. |
| 2. WAL mode | `PRAGMA journal_mode=WAL` at open; verified by test. |
| 3. Batched writes, short transactions | In-memory queue + threshold/timer flush; each flush wraps inserts in `BEGIN IMMEDIATE` / `COMMIT`. |
| 4. Checkpoint on a timer | Periodic `wal_checkpoint(PASSIVE)`; `TRUNCATE` on graceful close. |
| 5. One local backup copy by SQLite backup call | `sqlite3_backup_*` to `keeper.backup.sqlite`; no raw file copy. |

## Layout

New code stays under `app/Keeper/`. No new root files.

```text
app/
  Keeper/
    Store/
      SQLiteStore.swift           # DB open/close, pragmas, migrations, tx, checkpoint, backup
      SQLiteStoreSink.swift       # WatcherEventSink impl: queue + batched flush + timers
      StorePaths.swift            # resolves app-support DB/backup paths; test override
      StoreSchema.swift           # schema SQL + migration steps
      StoreRow.swift              # mapping helpers (ChangeRecord/NoiseCount <-> SQLite rows)
      StoreStatus.swift           # lightweight status snapshot for tests/diagnostics
    Watcher/
      ...existing S2 files unchanged...
    ...existing S1 files...
  KeeperTests/
    SQLiteStoreTests.swift        # schema, WAL, round-trip, batch, reopen
    SQLiteStoreSinkTests.swift    # sink queue/flush/timer behavior with fake clock
    StoreBackupTests.swift        # backup file created by sqlite3_backup API
    ...existing tests...
```

## Files to create

| File | Responsibility |
|---|---|
| `app/Keeper/Store/StorePaths.swift` | Resolve default store directory (`Application Support/Keeper`) and file names (`keeper.sqlite`, `keeper.backup.sqlite`). Allow explicit root URL for tests. Create directory if missing. |
| `app/Keeper/Store/StoreSchema.swift` | SQL for schema versioning and S3 tables. Keep migrations append-only and idempotent by version check. |
| `app/Keeper/Store/StoreRow.swift` | Pure mapping between `ChangeRecord`/`NoiseCount` and SQLite bind/read values (UUID/text, Date as unix seconds REAL, optional integers/text). No DB handle. |
| `app/Keeper/Store/StoreStatus.swift` | Value type exposing DB path, WAL enabled, queued count, counts written, last flush/checkpoint/backup/error timestamps for tests and future diagnostics. |
| `app/Keeper/Store/SQLiteStore.swift` | Low-level store owner. Opens SQLite3 handle, sets pragmas, runs migrations, inserts event/noise batches in one transaction, reads rows for tests, runs checkpoint, runs backup via `sqlite3_backup_*`, closes handle. Serial queue owns the DB handle. |
| `app/Keeper/Store/SQLiteStoreSink.swift` | `WatcherEventSink` implementation. Thread-safe enqueue; batches to `SQLiteStore` on threshold/timer; exposes `flush()`, `checkpoint()`, `backupNow()`, `close()` for lifecycle/tests. No file-content reads. |
| `app/KeeperTests/SQLiteStoreTests.swift` | Verifies WAL mode, schema tables exist, event/noise round-trip, transaction batch commit, and reopen after close. |
| `app/KeeperTests/SQLiteStoreSinkTests.swift` | Verifies sink batches (not one-row-per-write), flushes on threshold/timer/close, and preserves ChangeRecord/NoiseCount fields. Uses temp DB and controllable timer/clock hooks. |
| `app/KeeperTests/StoreBackupTests.swift` | Verifies backup file exists and is a valid SQLite DB produced through backup API path; main DB remains readable. |

Files to modify (minimal):

| File | Change |
|---|---|
| `app/Keeper/AppDelegate.swift` | Own a `SQLiteStoreSink` (or store + sink) pointed at app-support paths. Pass sink to `FileWatcherService`. On terminate: stop watcher, flush/checkpoint/backup/close store. Keep no UI changes. |
| `app/Keeper.xcodeproj/project.pbxproj` | Add new Store source files to Keeper target and new test files to KeeperTests target (explicit PBXFileReference/BuildFile/Group entries, same style as S1/S2). |
| `docs/BOARD.md` | Move S3 to Doing in this plan commit; mark plan proof. (Done in this step.) |

## Schema (planned)

```sql
CREATE TABLE IF NOT EXISTS schema_migrations (
    version INTEGER PRIMARY KEY,
    applied_at REAL NOT NULL
);

CREATE TABLE IF NOT EXISTS events (
    id TEXT PRIMARY KEY,
    path TEXT NOT NULL,
    event_time REAL NOT NULL,
    event_kind TEXT NOT NULL,
    size_bytes_after INTEGER NULL,
    size_change INTEGER NULL,
    app_name TEXT NULL,
    recorded_at REAL NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_events_event_time ON events(event_time);
CREATE INDEX IF NOT EXISTS idx_events_path ON events(path);

CREATE TABLE IF NOT EXISTS noise_counts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rule_id TEXT NOT NULL,
    rule_name TEXT NOT NULL,
    event_time REAL NOT NULL,
    count INTEGER NOT NULL,
    recorded_at REAL NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_noise_counts_event_time ON noise_counts(event_time);
CREATE INDEX IF NOT EXISTS idx_noise_counts_rule_id ON noise_counts(rule_id);
```

Notes:
- `event_time` / `recorded_at` stored as unix seconds (`REAL`) for simple ordering and SQLite math.
- `event_kind` stored as the existing `ChangeEventKind.rawValue` string.
- `app_name` stays nullable; S9 may populate it later without schema break.
- No file content/blob columns. Store holds metadata and counts only (D-003/D-004).

## Batched write flow

```mermaid
flowchart TD
    W[Watcher] -->|receive record/noise| Q[In-memory queue]
    Q -->|count >= 200 or 2s timer| F[Flush]
    F --> T[BEGIN IMMEDIATE]
    T --> I[Insert queued rows]
    I --> C[COMMIT]
    C --> M[Clear committed queue]
    M --> K[Checkpoint timer 60s]
    K --> P[PRAGMA wal_checkpoint PASSIVE]
    P --> B[Backup timer 5m / close]
    B --> S[sqlite3_backup_* to keeper.backup.sqlite]
    X[App terminate] --> F
    X --> P2[TRUNCATE checkpoint]
    X --> S
```

## Public API shape (planned)

```swift
protocol StoreWriting: WatcherEventSink {
    func flush() throws
    func checkpoint() throws
    func backupNow() throws
    func close() throws
}

final class SQLiteStoreSink: StoreWriting {
    init(paths: StorePaths = .default(), batchLimit: Int = 200, flushInterval: TimeInterval = 2, checkpointInterval: TimeInterval = 60, backupInterval: TimeInterval = 300)
    func receive(record: ChangeRecord)
    func receiveNoise(_ noise: NoiseCount)
    func flush() throws
    func checkpoint() throws
    func backupNow() throws
    func close() throws
    func status() -> StoreStatus
}
```

Names may shift slightly during implementation, but the sink must satisfy `WatcherEventSink` and the D-004 behaviors must remain explicit.

## Integration point

S2 already emits through `WatcherEventSink`:

```swift
// S2
let watcher = FileWatcherService(sink: watcherSink, bundle: .main)
```

S3 planned wiring:

```swift
let storeSink = try? SQLiteStoreSink(paths: .default())
let watcher = FileWatcherService(sink: storeSink ?? InMemoryWatcherSink(), bundle: .main)
```

If store open fails, Keeper still runs (S2 behavior preserved) and records are not persisted; status/error is available for diagnosis. The failure mode is explicit and safe (no crash, no fake success).

## Tests and proof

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

Planned test coverage:

| Test | Proves |
|---|---|
| `SQLiteStoreTests.testOpensInWALMode` | D-004 rule 2 (`journal_mode == wal`). |
| `SQLiteStoreTests.testMigratesSchema` | events/noise_counts/meta tables exist in one DB file. |
| `SQLiteStoreTests.testRoundTripChangeRecord` | ChangeRecord fields persist and read back unchanged (including nil appName/sizeChange). |
| `SQLiteStoreTests.testRoundTripNoiseCount` | NoiseCount fields persist and read back unchanged. |
| `SQLiteStoreTests.testBatchFlushWritesInTransaction` | multiple queued rows commit together; no one-row-at-a-time write path. |
| `SQLiteStoreTests.testUnflushedBatchIsNotDurable` | crash-safety boundary: pending queue lost, previously committed rows remain. |
| `SQLiteStoreSinkTests.testFlushOnThreshold` | queue flushes at batch limit. |
| `SQLiteStoreSinkTests.testFlushOnTimer` | queue flushes on timer even below limit. |
| `SQLiteStoreSinkTests.testCloseFlushesPending` | terminate path flushes pending work. |
| `StoreBackupTests.testBackupCopyCreatedBySQLiteBackupAPI` | backup file exists, is valid SQLite DB, and main DB remains readable. |

Smoke (manual, after implementation):

```sh
# Build, launch, touch a temp file in watched scope, quit, then inspect DB.
open -n <built-app-path>
touch "$TMPDIR/keeper-s3-smoke.txt"
# quit app
sqlite3 ~/Library/Application\ Support/Keeper/keeper.sqlite \
  "PRAGMA journal_mode; SELECT count(*) FROM events; SELECT count(*) FROM noise_counts;"
ls -lh ~/Library/Application\ Support/Keeper/keeper.sqlite ~/Library/Application\ Support/Keeper/keeper.backup.sqlite
```

Expected smoke proof: WAL mode reported as `wal`, events/noise rows present after flush/close, backup file exists.

## Risks and limits

- **Backup lag / consistency window:** backup runs on timer and close, so it can lag the main file (D-004 limit 3). It is a safety copy, not a live mirror.
- **WAL growth during floods:** handled by PASSIVE checkpoints on timer and TRUNCATE on close (D-004 limit 2). Very long floods may still grow WAL until checkpoint opportunity.
- **Batch-in-flight loss on crash/power cut:** accepted by D-004; only uncommitted batch is at risk.
- **App Support path availability:** sandbox/container path differs by signing mode; use `FileManager` API, not a hardcoded absolute path.
- **DB open failure:** must not crash app; watcher can continue with fallback sink, but persistence is unavailable until fixed.
- **No dedupe in S3:** watcher may emit repeated events for one save; store records what watcher sends. Dedupe/compaction is a later concern if it hurts size or query quality.
- **No migration of old DB:** no previous store exists; first schema version starts at 1.

## Review checklist (gstack/plan pass)

- [x] Serves the heart: persists Mac change memory locally so later chat can cite it. No cloud, no unrelated surface.
- [x] Matches D-004 all five rules.
- [x] Uses existing S2 sink boundary; no watcher rewrite.
- [x] No indexing/chat/permission UI/snapshot capture added.
- [x] Test plan covers WAL, batch, transaction boundary, backup, reopen.
- [x] Failure mode is explicit (store open failure does not crash app).
- [x] Repo root stays clean; plan lives in `docs/plans/`.

## Done when (for S3 implementation step)

- `SQLiteStoreSink` persists watcher records/noise into one WAL SQLite DB.
- Writes are batched in short transactions (no one-row-at-a-time path).
- Timer checkpoint runs; close performs final flush/checkpoint.
- Local backup copy is created by `sqlite3_backup_*`.
- Build and tests pass with proof recorded on the board.
- No app code/UI beyond store wiring needed for persistence.

## Suggested commit boundary

Commit 1 (this step): `docs/plans/S3-store-plan.md` + `docs/BOARD.md` move S3 to Doing. Plan only.

Commit 2 (next step): Store implementation + tests + xcodeproj wiring + AppDelegate sink wiring + board proof.
