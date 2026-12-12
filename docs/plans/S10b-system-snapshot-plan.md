# S10b plan: System snapshot (5-minute RAM, CPU, disk, top apps)

| Field | Value |
|---|---|
| Card | S10b |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-004 (one SQLite store, WAL, batched writes, backup copy), D-005 (light and fast, no cloud/telemetry), D-006 (answers from records with citations; no record = no answer), D-008 (What Keeper cannot see, honesty), D-009 (face states, no sound at state change, motion only while indexing/answering), D-010 (panel form/states), S3 store, S6/S7 chat, S10 polish |
| S10 handoff | S10 placed the 5-minute snapshot as its own card before S11 (not inside S10) because it is new data capture + store schema + scheduler + privacy boundary + chat/index surface. This plan owns that card. |

## Goal

Capture one local system snapshot every 5 minutes (RAM use, CPU use, disk free, top apps) into the same `keeper.sqlite`, so Keeper can answer "what was happening on my Mac?" from real records with date+time citations. Light and fast. No new watcher/index logic, no cloud, no telemetry, no S9 claim.

## Scope (in)

- Native macOS capture of RAM use, CPU use, disk free, top apps (no shell-out).
- 5-minute scheduler, first-snapshot timing, sleep/wake/restart/pause/no-grant behavior, missed-snapshot rule.
- `keeper.sqlite` schema migration (v4) for snapshot rows + retention/prune.
- Privacy/honesty rules and "What Keeper cannot see" line for snapshots.
- Chat evidence route for snapshot questions (citation with date and time) or an explicit plain "not yet" only if blocked (this plan chooses the route; see section 5).
- Panel surface (minimal, D-009/D-010 consistent) and failure states.
- Tests and build/smoke commands for the build step.

## Scope (out)

- No S11 manual check/release.
- No S9 Apple Endpoint Security entitlement gate work; Keeper stays at level B; no approval claim.
- No connectors, no Ollama changes, no new watcher/index logic, no Git logic changes.
- No snapshot code in this step.
- No window titles, no file contents, no per-process command lines/arguments, no diff text.
- No network, no cloud, no telemetry.

## 1) Capture method (native APIs only)

No shell-out to `top`, `ps`, `df`, `vm_stat`, `iostat`, or any other command. The implementation uses Darwin/Foundation APIs in-process. A source guard test bans `Process`/`NSTask`/`Pipe` shell execution in snapshot capture files (see section 8).

| Value | Exact API | Measure (locked) | Notes |
|---|---|---|---|
| RAM use | `host_statistics64(mach_host_self(), HOST_VM_INFO64, &vm_statistics64_data_t, &count)` (Mach). Page size from `host_page_size(mach_host_self(), &pageSize)` (Mach). Total physical bytes from `ProcessInfo.processInfo.physicalMemory` (Foundation). | `usedBytes = UInt64(active_count + wire_count + compressor_page_count) * UInt64(pageSize)`. `totalBytes = ProcessInfo.processInfo.physicalMemory`. Store both bytes as integers. | Formula is named in code comment and test. It measures active+wired+compressed pages (app + wired + compressed), not speculative/file-cache. No process list. |
| CPU use | `host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, &cpu_load_info_data_t, &count)` (Mach). | Read cumulative ticks (`cpu_ticks[CPU_STATE_USER/SYSTEM/IDLE/NICE]`). `usedTicks = user+system+nice`, `totalTicks = used+idle`. CPU percent = `deltaUsed / deltaTotal * 100`, clamped 0...100, rounded to one decimal for storage as Double. Delta is computed against the previous in-memory tick sample (not stored in DB). | No 1-second blocking sample. First row uses delta from baseline sample taken at service start (section 2). If deltaTotal == 0, skip row (failure state, not zero). |
| Disk free | `URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])` (Foundation URL resource values). | `availableBytes = values.volumeAvailableCapacityForImportantUsage` (Int64). `totalBytes = values.volumeTotalCapacity` (Int). Store both. | "Important usage" matches Finder available capacity and includes purgeable space the system can reclaim. No `df`. |
| Top apps | Candidate set: `NSWorkspace.shared.runningApplications` filtered to `activationPolicy == .regular` (GUI apps). For each PID, resident memory via `proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, &rusage_info_current)` (libproc) reading `ri_resident_size` (UInt64 bytes). Name via `NSRunningApplication.localizedName`, fallback `bundleIdentifier`, fallback `processIdentifier` string. Sort by `ri_resident_size` descending. | Top 5 apps by resident memory bytes (`RSS`). Store app name + `rssBytes` only. | Uses libproc (native C API), not shell. No command lines/arguments (`proc_pidinfo` args not read; `ri_resident_size` only). If `proc_pid_rusage` fails for a PID, skip that PID (no fake zero). If no apps readable, store empty top-app list and still store RAM/CPU/disk row (partial top-apps failure is recorded in row metadata flag, see section 7). |

**Why RSS for top apps:** RSS is a point-in-time native value available from libproc with no interval sample and low cost. CPU-per-app would require two samples per process and more work/cost; it is not needed for a v1 "what was happening" snapshot. The measure is named in the stored row (`measure = "rss_bytes"`) so the UI/chat can say "top apps by memory" plainly.

## 2) Cadence and cost

| Rule | Lock | Reason |
|---|---|---|
| Cadence | One snapshot every 5 minutes (300 seconds) while capture is active. | Matches plan v1 exactly. |
| Timer | `DispatchSourceTimer` (or equivalent main/queue timer) on a dedicated serial queue `keeper.snapshot`. No busy polling. | Fits existing queue patterns; no spin. |
| Baseline CPU sample | On service start (when capture becomes active), read CPU ticks once and hold in memory only. Do not write a DB row. | Gives a real delta for the first row without a 1-second blocking sample. |
| First snapshot timing | First row is written on the first 5-minute timer fire after an active baseline exists. (So ~5 minutes after start/activation.) | Honest interval; no fake zero; no special-case 1s probe. If the app quits before 5 minutes, no row is written (correct: no complete interval). |
| Sleep/wake | On macOS sleep/wake (observe `NSWorkspace.didWakeNotification` / session active notifications) reset the in-memory CPU baseline and skip the missed interval. Next timer fire after wake produces the next real row using delta from post-wake baseline; if no post-wake baseline exists yet, take baseline and wait one interval. | Sleep makes tick deltas span sleep time; skipping avoids a misleading CPU percent. No backfill. |
| App restart | Same as fresh start: new baseline in memory, first row at next 5-minute tick. No backfill of missed intervals. | No fake history. |
| Paused / no grant | When watcher is paused due to no FDA grant (`accessMissing`/paused state) or first run not complete, snapshot capture is paused (timer suspended/stopped). No rows written. On resume/allowed start, take fresh CPU baseline then wait for next 5-minute tick. | D-008: paused/no-grant means no watching; snapshots would imply active observation. Also keeps behavior simple and honest. |
| Picked-folders mode | Snapshot capture runs (it is system-level metadata, not folder content) only when the app has completed first run and is in an active state. It does NOT require Full Disk Access because it reads host stats/volume/running-app metadata, not protected files. | The data sources are not FDA-gated. Plan states this plainly (section 4). |
| Missed snapshots | Skip. Never backfill fake rows. Never write a "missed" placeholder row. | Honesty rule from prompt; avoids false timeline. |
| Manual trigger | None in v1. No debug button. (Tests may call capture method directly.) | Keeps scope small. |

### Light-and-fast budget (D-005)

| Budget | Value | How enforced |
|---|---:|---|
| CPU cost per capture | < 100 ms wall time on Apple Silicon for the capture+serialize+enqueue path (excluding DB busy wait). Target < 20 ms typical. | Implementation uses one `host_statistics64`, one `host_statistics`, one URL resource read, one `NSWorkspace.runningApplications` snapshot, and <= N `proc_pid_rusage` calls where N = number of regular running apps (typically < 30). No file reads, no directory scans. A test asserts capture completes with fake providers; a manual smoke logs capture duration in debug builds only (NSLog, no telemetry). |
| Memory cost | O(1) plus one small row object and top-5 app entries per capture (~< 2 KB). No history retained in memory except last CPU tick sample (a few integers). | No in-memory snapshot history buffer; rows go to batch writer and are released. |
| DB write cost | One transaction per snapshot (or batched with existing sink if active) — at most 1 row + up to 5 top-app rows every 5 minutes = 288 rows/day. | Negligible versus watcher event volume; same WAL/batched write discipline as D-004. |
| Timer overhead | One DispatchSourceTimer firing every 300s. | No per-second polling. |
| No main-thread work | Capture runs on `keeper.snapshot` queue; DB write uses existing store queue. UI reads use store queue snapshot/read methods. | Same concurrency rule as store/index. |

## 3) Store

Same `keeper.sqlite` per D-004. No new DB file. No diff text, no window titles, no file contents, no per-process command lines or arguments.

### Schema (migration v4)

Add `StoreSchema.currentVersion = 4` and migration 4:

```sql
CREATE TABLE IF NOT EXISTS system_snapshots (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    captured_at REAL NOT NULL,                -- Unix seconds (Date.timeIntervalSince1970)
    ram_used_bytes INTEGER NOT NULL,
    ram_total_bytes INTEGER NOT NULL,
    cpu_percent REAL NOT NULL,                -- 0..100, delta over interval
    cpu_sample_seconds REAL NOT NULL,         -- actual delta interval seconds, > 0
    disk_available_bytes INTEGER NOT NULL,
    disk_total_bytes INTEGER NOT NULL,
    top_apps_status TEXT NOT NULL DEFAULT 'ok' -- 'ok' | 'partial' | 'unavailable'
);

CREATE INDEX IF NOT EXISTS idx_system_snapshots_captured_at
    ON system_snapshots(captured_at);

CREATE TABLE IF NOT EXISTS system_snapshot_top_apps (
    snapshot_id INTEGER NOT NULL,
    rank INTEGER NOT NULL,                    -- 1..5
    app_name TEXT NOT NULL,
    measure TEXT NOT NULL,                    -- 'rss_bytes'
    measure_value_bytes INTEGER NOT NULL,
    PRIMARY KEY(snapshot_id, rank),
    FOREIGN KEY(snapshot_id) REFERENCES system_snapshots(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_system_snapshot_top_apps_snapshot_id
    ON system_snapshot_top_apps(snapshot_id);
```

Design reasons:
- Scalar metrics in `system_snapshots` keep queries simple ("latest snapshot", "snapshots around time X").
- `cpu_sample_seconds` records the real interval used for the delta so a long post-wake/reset interval is visible and not misread as a 5-minute sample.
- Top apps in a child table (not JSON) keeps schema explicit, queryable, and free of JSON1 dependency assumptions; 5 rows max per snapshot.
- `top_apps_status` makes partial failure explicit (e.g. could read RAM/CPU/disk but not app RSS) without storing a fake empty-as-success state.
- No process command line, no path, no window title, no bundle executable path stored — only app name and RSS bytes.

### Retention and pruning (size bound)

| Rule | Lock | Reason |
|---|---|---|
| Retention | Keep snapshots for 30 days. | Enough for "what was happening last week/this month" questions; bounds growth. |
| Size bound | Hard cap: max 9,000 `system_snapshots` rows (~31 days at 5-min cadence). Also cap top-app rows implicitly via cascade (<= 45,000). | Deterministic upper bound (~9k rows * small fixed columns = well under 5 MB data; indexes small). Prevents runaway growth if prune is missed. |
| Prune trigger | Run prune after each successful snapshot write (cheap DELETE by cutoff/index) and also on app launch store open (same pattern as opportunistic maintenance). | Keeps DB bounded without a separate scheduler. |
| Prune rule | `DELETE FROM system_snapshots WHERE captured_at < cutoff OR id NOT IN (SELECT id FROM system_snapshots ORDER BY captured_at DESC, id DESC LIMIT 9000)`. Child rows removed by `ON DELETE CASCADE` (requires `PRAGMA foreign_keys=ON`). | Time-based first, row-cap safety net second. |
| Backup fit | No change. Existing SQLite backup API (`SQLiteStore.backup()`) copies the DB including new tables. | D-004 rule 5. |
| WAL/checkpoint fit | Same as existing: WAL mode, short transactions, existing checkpoint timer. Snapshot writes are infrequent (1 txn / 5 min). | D-004 rules 2-4. |

### Store API (planned)

- `insertSystemSnapshot(_ row: SystemSnapshotRow, topApps: [SystemSnapshotTopAppRow]) throws` (single transaction).
- `fetchLatestSystemSnapshot() throws -> SystemSnapshotRecord?`
- `fetchSystemSnapshots(from:to:limit:) throws -> [SystemSnapshotRecord]` (for chat retrieval).
- `pruneSystemSnapshots(olderThan:keepLast:) throws -> Int` (deleted count).

Types are plain value types (no SQLite in call sites).

## 4) Privacy and honesty

| Topic | Lock |
|---|---|
| What a snapshot contains | RAM used/total bytes, CPU percent over a real interval, disk available/total bytes, top 5 running GUI app names + resident-memory bytes, capture timestamp. |
| What a snapshot does NOT contain | No file contents, no file paths, no window titles, no per-process command lines or arguments, no process executable paths, no browser tabs, no keystrokes, no screenshots, no diff text, no network data. |
| Permission needs | **No new permission grant.** RAM/CPU use Mach host statistics (no FDA). Disk free uses URL volume resource values (no FDA). Running app names/RSS use NSWorkspace + proc_pid_rusage (no FDA, no screen recording, no Accessibility). The plan states this plainly in code/UI copy. If a future change needs more access, it requires a new decision. |
| "What Keeper cannot see" line (snapshots) | Add a plain line in the sight-limits surface: "System snapshots record memory, CPU, disk free, and the names of up to 5 apps using the most memory. They do not include file contents, window titles, command lines, or what you typed." |
| No cloud / no telemetry / no new network | Snapshot capture and storage are local only. No HTTP, no analytics, no crash upload, no model call. Existing network rules remain unchanged (BYOK is the only user-enabled network path and is unrelated to snapshots). |
| Honesty | Panel/chat must say "snapshot" / "system snapshot" and show the capture time. Never present a snapshot as live real-time monitoring. Never claim FDA is required for snapshots. Never claim snapshots see app windows or documents. |

## 5) Chat use (D-006)

**Decision: include snapshot evidence in chat in the S10b build.** Reason: D-006 says "chat answers come from the records only" and snapshots are records in the same store. Deferring would make stored data invisible to the one-job question flow.

| Item | Lock |
|---|---|
| Retrieval route | Add a snapshot retrieval path in `HybridChunkRetriever` (or a dedicated `SnapshotRetriever` composed by it), same pattern as S8 git: additive, non-fatal if unavailable. Query strategy: detect time/system intent ("cpu", "memory", "ram", "disk", "top apps", "snapshot", "system", "how busy", "what was running") with simple keyword matching; fetch latest snapshot and/or snapshots in a requested time window from `IndexStore`/snapshot store read API. No embeddings for numeric rows. Return at most 3 snapshot evidence chunks (latest + nearest-to-time + optional previous for delta context), counted within the existing retrieval budget. |
| Evidence shape | `RetrievedChunk` gets a new kind `systemSnapshot` (same pattern as `gitCommit`). Text is a plain factual summary built from the row: capture time, RAM used/total, CPU %, disk available/total, top apps by memory (name + RSS). No command lines, no paths. |
| Citation form | Citation shows `System snapshot` + local date and time (`yyyy-MM-dd HH:mm`, existing formatter). Chip label example: `System snapshot · 2026-12-12 14:35`. Opening a snapshot citation has no file to open; chip action shows a plain detail line/popover or is a non-opening citation with visible time and values (lock in build: no broken "open file" action). |
| No record means no answer | If the user asks a snapshot/system question and there are no snapshot rows, return the normal no-record path (`ChatFailure.noRecord` / "I couldn't find a record for that on this Mac.") — not a guess, not "0% CPU". |
| Grounding rules | `PromptBuilder`/`AnswerContextBuilder` include snapshot chunks as `[cite: snapshot | <yyyy-MM-dd HH:mm>]` (exact token form locked in build). `AnswerCitationValidator` accepts snapshot citation tokens that match retrieved snapshot evidence dates/times. Model must not invent values not present in evidence. |
| Failure | Snapshot retrieval failure is non-fatal to file/git retrieval (log `NSLog`, continue). If snapshot was the only relevant evidence and retrieval failed, answer fails with existing plain search/store-unavailable message (not a fake no-record). |

## 6) Panel use (D-009 / D-010)

Minimal and honest. No new dashboard.

| Item | Lock |
|---|---|
| Where shown | A small "Latest system snapshot" line/card inside the existing panel (near status/footer area, above or below existing status lines) visible when a snapshot exists. Not a new window, not a sidebar. |
| Content | One plain line: `Last snapshot: 14:35 — RAM 9.8 GB / 16 GB, CPU 12%, Disk 82 GB free.` Second line only when expanded/available in detail: top apps by memory (up to 5 names + size). Keep it plain. |
| States | **Normal:** shows latest snapshot time + summary. **No snapshot yet:** `No system snapshot yet.` + action `Snapshots run every 5 minutes while Keeper is active.` (plain line + clear action/explanation; no button needed beyond existing active state). **Paused/no grant:** no fake "snapshotting"; show existing paused line; snapshot line says `Snapshots paused while Keeper is paused.` **Capture/store error:** `Keeper couldn't save the latest system snapshot.` + action `Try again later.` (no retry loop; next timer tick retries naturally). |
| D-009/D-010 rules | No sound at state change. No motion change for snapshots (motion remains only while indexing or answering). Respects Reduce Motion (no animation added). Semantic colors/materials only. |
| What it does NOT do | No live graphs, no CPU gauge animation, no per-second updates, no alerting, no "top apps" process manager. |

## 7) Failure states

Never write a zero/empty row that reads as a real snapshot.

| Failure | Detection | Behavior | User-visible |
|---|---|---|---|
| RAM/CPU host stats call fails | Mach API returns non-`KERN_SUCCESS` / invalid count. | Do not write a snapshot row. Log NSLog with API name + status. Keep previous baseline/timer state; retry next tick. | Panel snapshot line shows last good snapshot time (if any) or `No system snapshot yet.` No fake zeros. |
| Disk read fails | URL resource values throws or required keys missing. | Same as above: no row, log, retry next tick. | Same. |
| Top-apps read partially fails | Some PIDs unreadable via `proc_pid_rusage`. | Still write snapshot row if RAM/CPU/disk succeeded; store readable top apps; set `top_apps_status = "partial"`. | Panel/chat may show fewer than 5 apps; no fake app names. |
| Top-apps completely unavailable | NSWorkspace/proc listing fails entirely. | Still write row if RAM/CPU/disk succeeded; empty top-app rows; `top_apps_status = "unavailable"`. | Panel line omits top-apps detail; chat says "top apps unavailable for that snapshot" only if asked. |
| Store write fails | `insertSystemSnapshot` throws. | Do not advance "last good snapshot" state. Log error. Next timer tick retries (captures fresh values). | `Keeper couldn't save the latest system snapshot.` (plain). |
| Store read fails (panel/chat) | fetch throws. | Return nil/empty to caller; chat uses existing store-unavailable/no-record handling as appropriate. | Existing plain store-unavailable message in chat; panel shows no-snapshot-yet/error line. |
| CPU delta invalid | `deltaTotal == 0` or interval <= 0. | No row. Reset baseline to current sample. | No fake 0% row. |
| App inactive/paused | paused/no-grant/first-run incomplete. | Timer suspended; no capture. | `Snapshots paused while Keeper is paused.` |
| Low disk / DB full | SQLite write fails. | Treated as store write failure; no partial row. | Plain save error. |

## 8) Tests (build step)

No network. No real shell-outs. Deterministic fakes for clock/timer/host stats/running apps/store.

| # | Test | Pass condition |
|---:|---|---|
| 1 | RAM shaping | Fake `vm_statistics64` + page size + total bytes => expected `usedBytes`/`totalBytes` using locked formula. |
| 2 | CPU delta shaping | Two tick samples produce expected percent; clamp 0..100; deltaTotal==0 => nil/failure (no row). |
| 3 | Disk shaping | Fake URL resource values => expected available/total bytes; missing key => failure. |
| 4 | Top apps shaping | Fake running apps + rusage RSS values => top 5 by RSS, names resolved by fallback order, measure=`rss_bytes`. |
| 5 | Top apps excludes non-regular apps | Non-`.regular` activation policy apps are ignored. |
| 6 | No command-line leakage | Snapshot/top-app row types have no command-line/argument/window-title fields; stored values contain only allowed fields. |
| 7 | Cadence/first snapshot | Service start takes baseline only (no row). First timer tick writes one row. Second tick writes second row. |
| 8 | Missed/skip | Simulated missed interval (no tick while paused/sleep) produces no backfilled rows; next tick writes one real row. |
| 9 | Pause/no-grant | While paused/no grant, no rows written; resume resets baseline and next row comes at next tick. |
| 10 | Sleep/wake reset | Wake notification resets CPU baseline; no row written for sleep-spanning interval. |
| 11 | Store migration v4 | Fresh DB creates `system_snapshots` and `system_snapshot_top_apps`; existing v3 DB migrates to v4 without data loss. |
| 12 | Store write/read round trip | Insert snapshot + top apps, fetch latest/range, values match. |
| 13 | Prune by age | Rows older than 30 days deleted; recent rows remain. |
| 14 | Prune by row cap | >9000 rows prunes oldest beyond cap. |
| 15 | Cascade delete | Deleting/pruning snapshot removes top-app child rows. |
| 16 | No fake zero row on capture failure | Host-stat failure => no insert called; store unchanged. |
| 17 | Partial top-app failure | RAM/CPU/disk ok + app RSS failure => row written with `top_apps_status=unavailable/partial`, no fake app rows. |
| 18 | Chat retrieval returns snapshot evidence | Snapshot question returns `systemSnapshot` chunk with date+time citation fields. |
| 19 | Chat no-record for snapshots | Snapshot question with empty snapshot table => `ChatFailure.noRecord`. |
| 20 | Citation validator accepts snapshot citation | `[cite: snapshot | yyyy-MM-dd HH:mm]` accepted only when matching evidence. |
| 21 | Panel state: no snapshot yet | View model/panel state shows plain "No system snapshot yet" line. |
| 22 | Panel state: paused | Shows paused snapshot line, no fake values. |
| 23 | No shell-out guard | Static scan asserts snapshot source files do not contain `Process(`, `NSTask`, `/usr/bin/top`, `/usr/bin/ps`, `/bin/df`, `shellOut`. |
| 24 | No network/telemetry guard (scope) | Static scan asserts snapshot source files do not import/use URLSession/network clients. |

### Build / test / smoke commands (build step)

```bash
# Build
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test

# Smoke (manual/local)
# 1. Launch Debug app, wait >5 minutes active, quit.
# 2. Inspect DB:
sqlite3 ~/Library/Application\ Support/Keeper/keeper.sqlite \
  "SELECT name FROM sqlite_master WHERE name LIKE 'system_snapshot%'; \
   SELECT captured_at, ram_used_bytes, ram_total_bytes, cpu_percent, cpu_sample_seconds, disk_available_bytes, disk_total_bytes, top_apps_status FROM system_snapshots ORDER BY captured_at DESC LIMIT 3; \
   SELECT snapshot_id, rank, app_name, measure, measure_value_bytes FROM system_snapshot_top_apps ORDER BY snapshot_id DESC, rank ASC LIMIT 10;"
# 3. Confirm no rows written while paused/no-grant (fresh defaults gate) and first row appears only after first 5-min tick.
# 4. Ask chat a system question ("how busy was my Mac?") and confirm answer cites a snapshot date+time or says no record when none.
```

## 9) Open picks (CTO / Abhinav)

| # | Pick | Options | Recommendation | Who locks |
|---:|---|---|---|---|
| 1 | Top-apps measure | A) RSS (resident memory bytes) now. B) CPU% per app now. C) Both. | **A (RSS).** Native point-in-time read via `proc_pid_rusage`, low cost, no per-process sampling interval. CPU% per app needs two samples and more complexity/cost; can be a later card. The row stores `measure='rss_bytes'` so future cards can add measures without ambiguity. | CTO can lock. |
| 2 | Top apps count | A) 3. B) 5. C) 10. | **B (5).** Enough to answer "what was running", small storage/capture cost, fits panel line. | CTO can lock. |
| 3 | Retention window | A) 7 days. B) 30 days. C) 90 days. | **B (30 days)** with 9,000-row hard cap. Matches "what happened recently" without unbounded growth. | CTO can lock. |
| 4 | First snapshot timing | A) First row at first 5-min tick (baseline only at start). B) Immediate first row with 1-second CPU sample. | **A.** No special-case sampling path, no 1s startup delay, CPU percent represents a real interval. Honest "no record yet" until first tick. | CTO can lock. |
| 5 | Capture while in picked-folders mode | A) Capture (system metadata, no FDA needed). B) Capture only in FDA mode. | **A.** Data sources do not require FDA; picked-folders limits file watching scope, not system host stats. The panel states what snapshots contain. | CTO can lock. |
| 6 | Chat citation open action for snapshots | A) Non-opening chip showing date/time + detail popover/text. B) Chip opens a small "Snapshot details" sheet. C) No chip, inline text only. | **A for build simplicity.** Snapshot has no file path to open; a non-opening chip avoids a dead click. If B is preferred, it is a small UI addition. | CTO can lock (A or B); Abhinav if product wants a specific interaction. |
| 7 | Whether snapshot appears in panel by default | A) One summary line in panel footer/status area. B) Only in chat answers, no panel line. | **A.** Makes capture visible and honest (user can see it exists) without a dashboard. | Abhinav/product preference; CTO can default to A. |
| 8 | CPU percent meaning label | A) "CPU use (5 min average over interval)". B) "CPU use". | **A internally in code/docs; B in UI with time context shown by snapshot timestamp/interval.** Avoids misleading precision claims. | CTO can lock. |

No silent defaults: build step uses the CTO-locked picks from this table; any unresolved pick blocks that specific behavior.

## 10) Manager review pass (gstack)

| Check | Result | Note |
|---|---|---|
| Serves heart.lock "why" | Pass | Snapshots give the Mac memory of its own state over time, so "what was happening?" is answerable from local records with citations. |
| Scope fits one card | Pass | Capture + schema + scheduler + chat evidence + small panel line. No connectors, no S9 gate, no watcher/index redesign. |
| D-004/D-005/D-006/D-008/D-009/D-010 compliance | Pass | Same SQLite/WAL/batched/backup (D-004). Light and fast, no cloud/telemetry (D-005). Answers from records with citations, no record = no answer (D-006). What Keeper cannot see + no false claims (D-008). No sound/motion regression, panel states honest (D-009/D-010). |
| Privacy | Pass | No window titles, no command lines/args, no file contents, no paths, no network. Only app names + RSS measure + host totals. |
| No silent defaults | Pass | 8 picks listed with options and recommendation; owner named. |
| Risk called out | Pass | CPU delta across sleep, permission assumptions, partial app-read failure, and fake-zero rows are named with controls. |

Manager decision: **go to engineer review.**

## 11) Engineer review pass (gstack)

| Check | Result | Note |
|---|---|---|
| Native APIs exist (no shell-out) | Pass | RAM: `host_statistics64`/HOST_VM_INFO64 (Mach). CPU: `host_statistics`/HOST_CPU_LOAD_INFO (Mach). Disk: URLResourceValues volumeAvailableCapacityForImportantUsageKey. Top apps: NSWorkspace.runningApplications + `proc_pid_rusage` (libproc). All native. |
| CPU delta correctness | Pass with caution | Baseline in memory; delta on tick; reset on start/wake/resume. `cpu_sample_seconds` stored for honesty. Zero-delta => no row. |
| Store migration safety | Pass | v4 additive tables; existing v1-v3 data untouched. Foreign keys needed for cascade (enable/check pragma in store). |
| Performance | Pass | One timer/300s; small fixed API calls; no process scan beyond running GUI apps; no main-thread DB work. |
| Chat integration shape | Pass | Follows S8 additive retrieval pattern with a new citation kind; validator/prompt/context builder extended narrowly. Non-fatal when unavailable. |
| Failure honesty | Pass | No row on capture failure/invalid delta; partial top-app status explicit; no fake zeros. |
| Testability | Pass | All capture inputs behind small protocols/fakes (clock, host stats provider, disk provider, running-app provider). No real Mach calls needed in unit tests. |
| Scope creep guard | Pass | No S9 gate, no connectors, no Ollama, no watcher/index changes, no snapshot code now. |

Engineer decision: **plan is buildable. Build step should land in small commits: schema+store, capture+scheduler, chat retrieval/citation, panel line, tests. Run full xcodebuild build+test after each code commit.**
