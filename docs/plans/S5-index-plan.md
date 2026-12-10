# S5 plan: Index (MiniLM in app, sqlite-vec, FTS5 hybrid, chunks on change)

| Field | Value |
|---|---|
| Card | S5 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-005, D-003, D-004, D-008, S3 store, S4 WatchPolicy/permission scope |

## Goal

Add a local, background index over watched file text so S6 can answer from Keeper's own records. S5 indexes only in-scope, non-noise files; chunks their text; stores chunk rows, FTS5 keywords, and 384-dimension MiniLM vectors in the same SQLite file; and exposes a hybrid search path (FTS5 + vector) for later chat use. Watch and UI never wait on indexing.

## Scope (in)

- Embedding model: `all-MiniLM-L6-v2` (quantized) bundled in the app; runs in-process on a background queue; no model server.
- sqlite-vec vec0 virtual table in the same `keeper.sqlite` file (D-004/D-005), pinned version.
- FTS5 keyword index in the same file.
- Hybrid search function: run keyword + vector search and merge ranks (for S6; no chat UI in S5).
- Chunking rules (~256-token model limit, small overlap), chunk storage linked to file path and event/date.
- Re-chunk/re-index on file change.
- Backfill/index of existing eligible event paths.
- S4 scope enforcement: only index paths allowed by current `WatchPolicy` (scope mode roots, not paused, not excluded). Noise paths never indexed.
- Failure states, status/logging, and tests for each part.
- Store schema migration v2 for index tables.

## Scope (out)

- No chat answers, no Foundation Models prompt/answer flow, no citation UI (S6/S7).
- No Endpoint Security, no process-name capture (S9).
- No system snapshots (plan v1 phase 2 item, not S5 card).
- No cloud sync, no network calls for indexing.
- No snapshot/content-copy feature for temp files (D-003 limit remains).
- No fallback to Apple NLEmbedding / option C in this card; fallback requires its own lock before use (D-005 rule 6).
- No new permission UI; S4 UI remains the source of scope controls.
- No polish/sound/animation work.

## Existing code this plan fits

| Existing piece | How S5 uses it |
|---|---|
| `SQLiteStore` / `StoreSchema` / `StorePaths` | Add schema v2 migration in same DB file; keep WAL/batched writes/checkpoint/backup. Index writes go through store-owned DB queue. |
| `SQLiteStoreSink` | Remains the watcher-event sink. After a user-file event row is written, S5 queues index work by path (separate queue), never inside watcher callback. |
| `FileWatcherService` + `WatchPolicy` | Watcher already drops paused/excluded paths before sink. S5 reuses `WatchPolicy` for backfill scans and for search-result filtering so paused/excluded paths produce no new index work. |
| `PermissionPreferences` / `WatchPolicy` / `WatchScope` | Source of allowed roots, paused folders, excluded folders. Indexer takes a policy snapshot/input; it does not read UI state. |
| `ChangeRecord` / `EventRow` | Index jobs are keyed by normalized file path; latest event time/size comes from events table. `appName` remains nil at level B. |
| `NoiseRuleMatcher` / noise rules | Files classified as noise are never indexed (they have no full-text record path in watcher flow; backfill also excludes noise-matched paths). |

## D-005 rule mapping

| D-005 rule | S5 plan |
|---|---|
| 1. all-MiniLM-L6-v2, quantized, in app; 384-dim vectors; no model server | Bundled quantized ONNX model; ONNX Runtime runs in app process; embedding dimension asserted as 384. |
| 2. Chunks ~512 tokens, small overlap; one chunk row per chunk linked to file and date | Chunker produces ~256-token chunks (model max) with overlap; chunk rows store path, chunk index, offsets, text, event/source date. D-005 text/limit tension noted below. |
| 3. Vectors in sqlite-vec vec0 tables, same SQLite file; version pinned | `chunks_vec` vec0 virtual table in `keeper.sqlite`; sqlite-vec version pinned in code/docs. |
| 4. FTS5 keyword search in same file; query runs both and merges ranks; hybrid in all cases | `chunks_fts` FTS5 table; `IndexSearch` runs vector + FTS queries and merges by reciprocal-rank fusion (RRF). |
| 5. Index work background, low priority, small batches; watch/chat never wait | Dedicated serial background queue `.utility`; small batch sizes; watcher/sink only enqueue work. |
| 6. Fallback to option C needs own lock before use | Not implemented. Build/runtime fallback is "index unavailable" with clear status, not a silent model swap. |

## Architecture

```mermaid
flowchart TD
    W[FileWatcherService] --> S[SQLiteStoreSink]
    S --> DB[(keeper.sqlite events/noise)]
    S -. enqueue path .-> Q[IndexQueue background, utility]
    B[Backfill scan] -. enqueue path .-> Q
    Q --> P[WatchPolicy + indexability check]
    P -->|allowed text file| R[Text reader]
    P -->|blocked/noise/binary/too large| X[Skip with reason]
    R --> C[Chunker]
    C --> E[MiniLM embedder, 384 dims]
    C --> FTS[FTS5 chunk rows]
    E --> VEC[sqlite-vec vec0 rows]
    FTS --> DB
    VEC --> DB
    QRY[Hybrid query] --> FTS
    QRY --> VEC
    QRY --> M[Merged ranked chunks]
```

## Files to create (implementation step S5)

| File | Responsibility |
|---|---|
| `app/Keeper/Index/MiniLMEmbedder.swift` | Loads bundled quantized MiniLM model lazily on background queue; tokenizes input; returns normalized 384-float vectors; reports load/inference errors. No UI/main-thread load. |
| `app/Keeper/Index/Chunker.swift` | Pure text chunker: normalizes whitespace minimally, splits to model-safe token/character budget with overlap, returns chunk records with offsets/index. Deterministic for same input. |
| `app/Keeper/Index/IndexableFilePolicy.swift` | Pure policy: decides if a path is indexable (allowed by `WatchPolicy`, not noise, supported text extension/UTType, under size cap, not Keeper DB/backup path). Returns skip reason. |
| `app/Keeper/Index/TextFileReader.swift` | Reads file text on demand with size cap and encoding fallback (UTF-8 then UTF-16). Returns text or typed failure (missing, too large, binary/unreadable). Never reads beyond cap. |
| `app/Keeper/Index/IndexJob.swift` | Small value types: `IndexJob(path, reason, eventTime)`, `IndexSkipReason`, `IndexFileState`. |
| `app/Keeper/Index/IndexQueue.swift` | Background serial queue (`DispatchQueue`, `.utility` QoS). Dedupes pending paths, coalesces rapid changes, runs small batches, exposes status/counters. No watcher blocking. |
| `app/Keeper/Index/Indexer.swift` | Orchestrates one path: policy check -> read text -> chunk -> embed -> store replace transaction. Handles delete/missing-file cleanup. |
| `app/Keeper/Index/IndexStore.swift` | Store-facing index operations on the same DB connection/queue: upsert indexed file state, replace chunks for path, delete path index, FTS insert/delete, vec insert/delete, hybrid search query. |
| `app/Keeper/Index/IndexSearch.swift` | Hybrid query: FTS5 BM25 + vec0 KNN, merge with RRF (k configurable constant), filter by current `WatchPolicy`, return ranked chunk hits with path/date/snippet/score. |
| `app/Keeper/Index/IndexStatus.swift` | Snapshot for tests/debug: model loaded, queue depth, indexed file/chunk counts, last error, last indexed at, sqlite-vec available. |
| `app/Keeper/Resources/Models/all-MiniLM-L6-v2/` (bundled assets) | Quantized model + tokenizer vocab/config files required by runtime. Exact file set pinned in plan/README comment in code. |
| `app/KeeperTests/MiniLMEmbedderTests.swift` | Model loads, embedding dimension is 384, same input stable shape, empty/oversize input handled. |
| `app/KeeperTests/ChunkerTests.swift` | Chunk size/overlap boundaries, deterministic output, offsets/map back to source, empty text, large text. |
| `app/KeeperTests/IndexableFilePolicyTests.swift` | Allowed/blocked by WatchPolicy, paused/excluded blocked, noise path blocked, binary/unsupported extension blocked, too-large blocked, Keeper DB path blocked. |
| `app/KeeperTests/TextFileReaderTests.swift` | UTF-8 read, missing file, too-large file, binary/unreadable failure. |
| `app/KeeperTests/IndexStoreTests.swift` | Schema v2 tables exist, chunk replace is atomic per path, delete removes FTS+vec+chunk rows, hybrid query returns ranked results. |
| `app/KeeperTests/IndexerTests.swift` | Change event indexes file, unchanged hash skips re-embed, changed file re-chunks/replaces, deleted file removes index rows. |
| `app/KeeperTests/IndexQueueTests.swift` | Coalesces duplicate paths, background processing, does not block caller, small-batch behavior. |
| `app/KeeperTests/IndexBackfillTests.swift` | Backfill indexes eligible event paths only; paused/excluded/noise/binary/too-large skipped. |

## Files to change (implementation step S5)

| File | Change |
|---|---|
| `app/Keeper/Store/StoreSchema.swift` | Bump schema version to 2; add migration creating `indexed_files`, `chunks`, `chunks_fts` (FTS5), and `chunks_vec` (vec0). Migration must be additive/idempotent where possible. |
| `app/Keeper/Store/SQLiteStore.swift` | Register/load sqlite-vec before schema use; add index store helpers or expose safe DB access for `IndexStore` on the store queue. Keep existing event/noise APIs unchanged. |
| `app/Keeper/Store/SQLiteStoreSink.swift` | After successful flush of event rows, enqueue candidate file paths for indexing (path + event time). No embedding/chunking in sink. |
| `app/Keeper/AppDelegate.swift` | Construct index components with store + current policy/provider; start index queue after store opens; pass policy updates on pause/exclude/scope changes; stop index queue on terminate. |
| `app/Keeper/Permissions/WatchPolicy.swift` (or small protocol extraction) | Reused as-is if sufficient; optionally expose protocol for index tests. No behavior change. |
| `app/Keeper/Permissions/WhatKeeperCannotSeeViewModel.swift` / sight-limits rows | Only if needed to surface "index unavailable" / excluded-from-index status later; not required for S5 core. Prefer no S4 UI expansion. |
| `app/Keeper.xcodeproj/project.pbxproj` | Add new Index sources/resources/tests and sqlite-vec/ONNX runtime dependency references. |
| `README.md` (only if needed for local build note) | Not required by S5 plan; avoid root edits unless implementation proves necessary. |
| `docs/BOARD.md` | S5 moved to Doing for this plan step; proof updated after implementation step. |

## Schema plan (same SQLite file)

Migration v2 (same `keeper.sqlite`, WAL mode unchanged):

```sql
CREATE TABLE IF NOT EXISTS indexed_files (
    path TEXT PRIMARY KEY,
    last_event_time REAL NULL,
    last_indexed_at REAL NULL,
    content_hash TEXT NULL,
    file_size INTEGER NULL,
    chunk_count INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL,          -- indexed | skipped | missing | failed
    skip_reason TEXT NULL,
    error_message TEXT NULL
);

CREATE INDEX IF NOT EXISTS idx_indexed_files_status ON indexed_files(status);
CREATE INDEX IF NOT EXISTS idx_indexed_files_last_indexed_at ON indexed_files(last_indexed_at);

CREATE TABLE IF NOT EXISTS chunks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    path TEXT NOT NULL,
    chunk_index INTEGER NOT NULL,
    start_offset INTEGER NOT NULL,
    end_offset INTEGER NOT NULL,
    text TEXT NOT NULL,
    text_hash TEXT NOT NULL,
    event_time REAL NULL,
    indexed_at REAL NOT NULL,
    UNIQUE(path, chunk_index)
);

CREATE INDEX IF NOT EXISTS idx_chunks_path ON chunks(path);
CREATE INDEX IF NOT EXISTS idx_chunks_event_time ON chunks(event_time);

-- FTS5 keyword index (same file). Content rows map to chunks.
CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
    path UNINDEXED,
    chunk_index UNINDEXED,
    text,
    content='chunks',
    content_rowid='id'
);

-- sqlite-vec vector index (same file). 384 dims pinned to MiniLM-L6-v2.
CREATE VIRTUAL TABLE IF NOT EXISTS chunks_vec USING vec0(
    chunk_rowid INTEGER PRIMARY KEY,
    embedding float[384]
);
```

Notes:
- `chunks_fts` and `chunks_vec` are created only when sqlite-vec/FTS5 support is available; migration records a clear failure status if vec0 cannot be created.
- Delete/replace for a path removes rows from `chunks_vec`, `chunks_fts`, then `chunks` in one transaction.
- No file-content copies beyond chunk text needed for search/snippet; source remains the file on disk.

## MiniLM model in app (size, load, light and fast)

| Item | Plan |
|---|---|
| Model | `sentence-transformers/all-MiniLM-L6-v2`, quantized (int8 ONNX) for app bundle. |
| Size | Target ~23 MB quantized model artifact (+ small tokenizer files). Do not bundle fp32 (~86 MB) unless quantized runtime proves incompatible. Record actual bundled size in S5 implementation proof. |
| Vector size | 384 dimensions (asserted at load and at first embedding). |
| Runtime | ONNX Runtime for macOS, pinned version, linked into app target. No Python, no background server, no Ollama. |
| Load | Lazy: load model on first index job or first search request, on the index background queue. App launch and watcher start do not wait for model load. |
| Warm state | Keep model in memory after first successful load for session (23 MB class). If load fails, mark index unavailable and keep watcher/store running. |
| Inference | Background queue only (`.utility` QoS). Batch small groups (initial default 8 chunks per inference call; tune by test). Mean-pool/token-pool per model spec and L2-normalize vectors before storage/search. |
| Light and fast rule | No UI blocking, no watch blocking, no per-keystroke indexing, no large batch on main queue. Skip files over size cap; cap chunk count per file in v1 (default 200 chunks, configurable constant) to avoid runaway indexing. |
| Fallback | If model/runtime cannot load, indexing/search reports unavailable; watcher and store continue. No silent fallback to NLEmbedding (D-005 rule 6). |

## Chunk rules

- Source text is read on demand at index time (D-003). The watcher does not read file text.
- Chunk target: 256 tokenizer tokens max per chunk (all-MiniLM-L6-v2 max sequence length). Small overlap: 32 tokens.
- D-005 text says "about 512 tokens" - implementation must respect actual model max (256) first. This is called out as an open question; do not exceed model max.
- Chunking uses tokenizer-aware boundaries when tokenizer is available; fallback character/window chunking is allowed only if it also enforces max token limit after tokenization.
- Each chunk row stores: `path`, `chunk_index` (0-based), `start_offset`, `end_offset` (UTF-8/NSString-compatible offsets defined in code), `text`, `text_hash`, `event_time` (latest known event time for the source path at index time), `indexed_at`.
- One chunk row per chunk, linked to file and date (`path` + `event_time`/source event context). 
- Empty/whitespace-only chunks are not stored.
- Re-chunking a file replaces all prior chunks for that path atomically.

## Which files get indexed (S4 permission scope)

A file is indexed only when all checks pass:

1. **Permission/scope check:** `WatchPolicy.allows(path:)` returns true for the current policy snapshot. This enforces:
   - full FDA mode: inside allowed roots and not paused/excluded.
   - picked-folders mode: inside picked roots only and not paused/excluded.
2. **Not noise:** path does not match `NoiseRuleMatcher` noise rules.
3. **Not internal Keeper data:** exclude `StorePaths.databaseURL`, backup URL, WAL/SHM sidecar paths, and app support `Keeper/` store files.
4. **Supported text file:** allowlist by extension/UTType for v1 text-like files (md, txt, swift, js, ts, tsx, json, yaml/yml, toml, xml, html, css, sh, py, rb, go, rs, java, kt, c, cpp, h, m, sql, csv, log, plist text where readable). Unknown/binary types are skipped.
5. **Size cap:** default max 1 MB per file for v1 indexing (config constant). Larger files skipped as `too_large` (can be revisited later; keeps index light).
6. **Readable text:** file exists and can be decoded as text.

Not indexed: noise paths, paused/excluded paths, out-of-scope paths, binaries/images/media/archives, too-large files, unreadable files, Keeper DB files.

## Pause and exclude effect

- **Watcher path:** already enforced by S4. `FileWatcherService` checks `WatchPolicy` before emitting record/noise; paused/excluded paths produce no sink events and therefore no new index jobs from live events.
- **Backfill path:** backfill enumerates candidate paths from stored `events` (and optionally known roots only where safe) but filters every candidate through current `WatchPolicy` and `IndexableFilePolicy` before reading text.
- **Search path:** hybrid search filters results through current `WatchPolicy` before returning; this prevents stale indexed content from paused/excluded folders appearing in answers.
- **Existing indexed data when paused/excluded later:** keep existing rows on disk (non-destructive, reversible) but mark/query-filter as excluded from results. No new re-index jobs are scheduled for those paths while blocked.
- **Unpause/unexclude:** next change event re-indexes normally; backfill/reconcile pass can also pick up eligible paths missing/outdated index state.
- **Revocation (FDA mode):** watcher stops (S4 behavior). Index queue stops accepting new jobs; existing indexed data remains local; search can still query existing allowed local rows only if a valid policy says so, but S5 implementation should default to no new indexing while revoked/paused.

## Re-chunk on change

Trigger conditions for a path:
- New eligible watcher event for path arrives (create/modify/rename/delete/metadata as applicable).
- Backfill finds path with no `indexed_files` row.
- Backfill finds `indexed_files` row whose `content_hash`/`file_size` differs from current file.
- Previous status was `missing`/`failed` and file is now readable (retry with bounded backoff).

Flow:
1. Coalesce duplicate queued paths (latest wins).
2. Check policy/indexability.
3. If deleted/missing: remove path chunks from FTS/vec/chunks and set `indexed_files.status = missing`.
4. Read text (size-capped). Compute content hash (SHA-256 of text bytes).
5. If hash unchanged and chunk count exists: update `last_event_time`/status only; skip embedding work.
6. Else chunk text, embed chunks in small batches, then in one DB transaction: delete old chunk rows for path, insert new chunks, rebuild FTS rows for those chunks, insert vec rows (rowid-aligned), upsert `indexed_files`.
7. On failure: store `status = failed` and `error_message`; do not crash watcher/store.

## Backfill

- Backfill runs as a background job after store/index startup when policy allows.
- Source set v1: distinct file paths from `events` table, newest first, filtered by current `WatchPolicy` and indexability rules.
- For picked-folders mode, optional bounded root walk can be added later; v1 backfill uses known event paths to avoid surprising scans outside observed files.
- Backfill uses same `IndexQueue` with lower pressure (small batch, yield between batches).
- Progress/status: indexed count, skipped count, failed count, last backfill time.
- Backfill is idempotent: unchanged content hash skips re-embedding.

## Failure states and handling

| Failure | Detection | Handling |
|---|---|---|
| sqlite-vec unavailable / cannot load extension | DB init / migration v2 vec0 creation fails | Mark index unavailable; keep watcher/store/events working; log clear error; no fallback model swap. |
| Model files missing/corrupt | Model load throws | `indexed_files`/status reports model unavailable; jobs fail as `model_unavailable`; watcher/store unaffected. |
| Model load OOM / runtime init failure | ONNX runtime load error | Same as above; do not retry in tight loop (backoff). |
| Embedding dimension mismatch | Runtime assert (not 384) | Fail startup/load of embedder; mark unavailable. |
| File missing/temp file vanished | Read returns missing | Remove stale index rows for path; mark `missing`. Metadata event remains (D-003 limit). |
| File too large | Size check before read | Skip with `too_large`; no read/embedding. |
| Binary/unreadable/decoding failure | Read/type check fails | Skip with reason; record status. |
| Permission denied / outside policy | WatchPolicy/indexability rejects | Skip with reason; no read. |
| Tokenization/chunking failure | Chunker error | Mark file `failed`; continue queue. |
| DB write failure | SQLite error | Transaction rollback for that path; keep queue alive; surface last error in status. |
| App quit during indexing | Termination | Next launch backfill/reconcile picks up missing/outdated paths; committed transactions remain valid (WAL). |

## Tests for each part

| Part | Tests |
|---|---|
| Schema/migration | v2 migration creates `indexed_files`, `chunks`, `chunks_fts`, `chunks_vec`; existing v1 DB upgrades without losing events/noise rows. |
| sqlite-vec integration | vec0 table accepts insert/query for 384-dim vector; pinned-version smoke test; graceful failure path surfaced when extension unavailable (inject/fake where possible). |
| MiniLM embedder | Loads quantized model; returns 384-dim normalized vector; deterministic shape for same input; rejects empty input safely; batch embedding returns one vector per chunk. |
| Chunker | 256-token max respected; overlap applied; deterministic chunk boundaries; offsets map to source; unicode/text boundaries handled; empty/whitespace input yields no chunks. |
| Indexable file policy | Allows in-scope text file; blocks paused path; blocks excluded path; blocks out-of-scope picked mode; blocks noise path; blocks Keeper DB paths; blocks binary/unsupported; blocks too-large file. |
| Text reader | Reads UTF-8 text; handles missing file; enforces size cap; reports binary/undecodable as failure. |
| Index store | Replace path chunks is atomic; old vectors/FTS rows removed before/with new rows; delete missing file cleans up; hybrid query returns expected top chunk. |
| Hybrid search | FTS-only match found; vector-only semantic match found; merged RRF ranking stable; policy-filtered paths excluded from results. |
| Re-chunk on change | Modified file gets new chunk set and new hash; unchanged hash skips re-embed; deleted file removes indexed rows. |
| Queue/coalescing | Multiple rapid events for same path coalesce to one indexing run; queue runs on background queue; caller returns immediately. |
| Backfill | Indexes eligible existing event paths; skips paused/excluded/noise/too-large; idempotent rerun. |
| Failure states | Missing model => unavailable status, watcher still works; unreadable file => failed/missing status; DB error does not crash queue. |
| Regression | Existing S1-S4 tests remain green (`xcodebuild ... test`). |

## Build and test commands (implementation step)

```bash
# Build (no signing, local debug)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

Run from repo root: `/Volumes/Bolt-SD/Projects/Labs/keeper`.

## Smoke check (manual, implementation step)

1. Launch app with FDA/picked-folder scope already configured; create/edit a small `.md` file in scope.
2. Confirm watcher still records event (events table grows) and app UI remains responsive.
3. After background delay, verify index tables populated (`indexed_files`, `chunks`, `chunks_fts`, `chunks_vec` row counts > 0 for the file).
4. Edit the same file; confirm chunk rows are replaced (not duplicated) and hash/status updates.
5. Pause/exclude the folder; change file again; confirm no new index update for that path and search excludes it.
6. Delete file; confirm index rows for path are removed/marked missing.
7. Run hybrid search test harness/query path for a known term and a semantic query; confirm both return the expected chunk.

## Manager review pass

- **Product fit:** Delivers D-005 substrate (local model, chunking, sqlite-vec, FTS5 hybrid, background indexing) without crossing into S6 chat UI.
- **Scope control:** No chat, no Endpoint Security, no snapshots, no cloud sync. Store remains one SQLite file.
- **Trust/scope:** Indexing obeys S4 permission scope and pause/exclude; no new hidden scanning behavior in v1 beyond event-path backfill.
- **Risk surfaced:** sqlite-vec build integration and model token limit mismatch are explicit.

## Engineer review pass

- **No blocking:** Watcher and sink remain append-only/fast; indexing is queued background work.
- **Atomicity:** Per-path reindex is transactional (delete old + insert new + update status).
- **Idempotency:** content hash prevents unnecessary re-embedding.
- **Reversibility:** pause/exclude does not destructively delete source events; search filters by policy.
- **Migration safety:** additive v2 migration; existing v1 data preserved.
- **Build risk:** sqlite-vec + ONNX runtime integration may require Xcode project/package changes; isolate behind `IndexStore`/`MiniLMEmbedder` so fallback/unavailable state is contained.

## Open questions (need confirmation before/during implementation)

1. **D-005 chunk size text vs model limit:** D-005 states "about 512 tokens" but `all-MiniLM-L6-v2` max sequence is 256 tokens. Plan recommends 256-token chunks + 32-token overlap to respect model limit. Confirm.
2. **sqlite-vec integration mode:** prefer vendoring pinned `sqlite-vec.c/h` and registering auto-extension; if system SQLite blocks extension registration, bundle/pin a SQLite amalgamation with extension support. Confirm preferred packaging.
3. **ONNX runtime packaging:** prefer pinned `onnxruntime` Swift package/xcframework for macOS arm64/x86_64. Confirm acceptable dependency.
4. **Backfill source:** v1 uses distinct paths from existing `events` (safe, scoped by known records). Do we also want a one-time bounded walk of picked roots? (recommend no for S5; keep small).

## Done when (implementation step)

- Schema v2 adds chunk/FTS/vector/index-state tables in the same SQLite file.
- Quantized MiniLM loads in app on background queue and produces 384-dim embeddings.
- Eligible in-scope text file changes are chunked and indexed in background; unchanged content is not re-embedded.
- Paused/excluded/out-of-scope/noise/binary/too-large files are not indexed.
- Hybrid search returns merged FTS+vector results and excludes policy-blocked paths.
- Failure states are visible in status/logs and do not break watcher/store.
- Tests and smoke checks pass; board moved with proof.
