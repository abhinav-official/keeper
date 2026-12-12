# S8 plan: Git read (commits + files touched, no diff text)

| Field | Value |
|---|---|
| Card | S8 |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-007, D-003, D-004, D-008/S4 policy, S2 watcher/scope, S3 store, S5 index/FTS, S6 chat/citations, S7 panel |
| D-007 lock | Read commit list (hash, message, author, date, branch). For each commit read files touched with change counts. No diff text, never indexed. `.git` folder stays on noise list (counts only). Git answers cite commit hash and date. No line-level answers. |
| D-003 lock | `.git` churn is noise (counts only), never full records. |
| D-008/S4 lock | Paused/excluded paths are not watched/read/indexed; picked-folder mode only allows picked roots. |

## Goal

Give Keeper a local git memory for watched projects: it finds git repos inside the allowed scope, reads commit metadata and files-touched change counts (never diff text), stores them in SQLite, makes them searchable for chat, and cites answers by commit hash and date. If a folder is not a git repo, has no commits, or git fails, Keeper says so plainly and does not guess.

## Scope (in)

- Find git repos inside the watched scope (S4 policy + scope roots), without full-disk walks.
- Read commit metadata: hash, short hash, message, author name, author date, branch (HEAD branch at scan time; recorded as repo context).
- Read files touched per commit with change counts (additions/deletions/status) via `git` metadata commands only.
- Never read, store, index, or log diff text / patch hunks.
- Store git repo/commit/file-touch rows in SQLite (D-004, new migration).
- Make git commits searchable and join them to chat retrieval with commit-hash+date citations.
- Respect S4 scope rules: paused folders, excluded paths, picked-folder mode, full-disk mode.
- Plain failure states: no git repo, no commits, git not available/command fails, repo outside allowed scope.
- Tests for each part.
- Move S8 card Next -> Doing on `docs/BOARD.md`; update NOW.

## Scope (out)

- No diff text, no patch view, no line-level blame, no code hunks.
- No S9 Endpoint Security / app-name capture.
- No S10 polish.
- No new UI panel features beyond what S8 needs for git citation display (reuse S7 citation chip row; only extend citation model/rendering minimally).
- No cloud sync, no telemetry.
- No indexing of `.git` internals as file chunks.
- No background daemon beyond existing app-lifetime queue.
- No GitHub/GitLab remote API calls.

## Existing seams S8 builds on

| Existing piece | Current state | S8 use |
|---|---|---|
| `WatchScope` / `WatchPolicy` / `PermissionPreferences` | S4 scope roots + allow/pause/exclude decisions. | Only scan/read repos that are allowed by policy; picked-folder mode limits to picked roots. |
| `FileWatcherService` + `IndexingEventSink` | Watcher emits full records for non-noise user files; sink enqueues index jobs. | Repo discovery trigger from allowed file events (walk up to find `.git`); never from `.git` noise events. |
| `NoiseRules` / `.git` noise | `.git` is noise (counts only). | Keep as-is. Git ingestion reads metadata via `git` CLI, not by indexing `.git` files. |
| `SQLiteStore` / `StoreSchema` migrations | v1 events/noise, v2 index tables/FTS/vec. | Add v3 git tables + git FTS migration. |
| `IndexQueue` / `Indexer` | Background file indexing queue. | Add a git scan job kind or a parallel `GitScanQueue` with same background/serial safety rules. |
| `HybridChunkRetriever` / `ChatService` | Retrieves file chunks and validates `[cite: <file path> | <date>]`. | Extend retrieval to include git commit hits and extend citation/validation for commit-hash citations. |
| `Citation` / `AnswerContextBuilder` / `PromptBuilder` / `AnswerCitationValidator` | File-path + date citations only. | Add commit citation support while keeping existing file citation behavior unchanged. |
| `ConversationView` citation chips | Opens local file path via `NSWorkspace`. | Git citation chip shows hash+date; open action opens repo folder (or shows plain "can't open" message) — no diff/file guess. |

## Architecture

```mermaid
flowchart TD
    W[Watcher file event\nallowed, non-noise] --> D[GitRepoDetector\nwalk up parents for .git]
    D -->|repo found + allowed| Q[GitScanQueue\nbackground, deduped]
    Q --> R[GitLogReader\n/usr/bin/env git ...]
    R -->|commits + numstat counts| S[(SQLiteStore v3)\n git_repos / git_commits / git_commit_files / git_commits_fts]
    R -->|no git/no repo/no commits/fail| F[Plain status row\nno guess]
    S --> X[Chat retrieval]
    I[Existing file chunks index] --> X
    X --> C[ChatService + prompt/validator]
    C --> A[Answer cites commit hash + date\nor file path + date]
```

## How Keeper finds git repos in the watched scope

1. **Primary trigger (event-driven, no root walk):** when `IndexingEventSink` receives an allowed non-noise file record, it asks `GitRepoDetector.repoRoot(forFilePath:)` to walk up parent directories from that file path looking for a `.git` directory or file (worktree). Walk is bounded (max 20 ancestors, stops at filesystem root / allowed root boundary). This uses path checks only (`FileManager.fileExists`), no file content reads.
2. **Allowed-scope gate:** a detected repo root is accepted only if `WatchPolicy.allows(path: repoRoot)` is true and the repo is not under a paused/excluded path. In picked-folder mode, repo root must be inside an allowed picked root.
3. **Backfill/launch scan (bounded):** on `IndexQueue.backfillFromEvents()` / app start after watcher start, `GitScanCoordinator` scans:
   - recent distinct event paths (already available from store) by running repo-root detection on them, and
   - the configured allowed roots themselves (and one level of immediate child directories only) for `.git` presence. No recursive walk of the whole home tree.
4. **Dedup + cooldown:** repos are keyed by normalized repo root path. Re-scan is skipped if HEAD commit hash unchanged since last successful scan (cheap `git rev-parse --verify HEAD`) unless forced by explicit backfill.
5. **No `.git` indexing:** `.git` remains noise. The detector may check for `.git` existence but never reads `.git` file contents into the index and never enqueues `.git` paths as file chunks.
6. **Store-internal path guard:** paths under `StorePaths.rootDirectory` remain excluded from indexing/scanning.

## How git commits are read (no diff text)

`GitLogReader` runs git as a local process with argument arrays (no shell):

- Repo check: `git -C <repo> rev-parse --is-inside-work-tree`
- Head branch: `git -C <repo> rev-parse --abbrev-ref HEAD` (best effort; "HEAD"/empty on detached). Stored as repo `head_branch` and included as branch context on commit records/evidence (D-007 asks for branch; git commits are not uniquely owned by one branch, so we record the scanned HEAD branch explicitly).
- Commits + files/counts: `git -C <repo> log --max-count=200 --date=iso-strict --pretty=format:%H%x1f%h%x1f%an%x1f%aI%x1f%s%x1e --numstat`
- Optional boundary for incremental scan: `--since=<iso>` or stop when seen known head (implementation chooses one; plan prefers known-head stop after newest-first read).

Rules:
- `--numstat` gives additions/deletions/path only. **Never** use `-p`, `--patch`, `-U`, `--cc`, `--raw` with patch, or `git show`.
- Output size capped (e.g. 2 MB stdout max); timeout (e.g. 10s per command); non-zero exit => plain failure status.
- Binary numstat lines (`-	-`) recorded as additions=nil/deletions=nil/status="binary" (count unknown), still no diff.
- Rename lines parsed safely; store new path and counts when available.
- Commit message stored as subject line from `%s` (no body) to keep records small; full body is out of scope.
- No remote commands (`fetch`, `pull`, `ls-remote`) ever.

## Data model / store schema (v3 migration)

Add `StoreSchema` migration v3 (currentVersion becomes 3):

```sql
CREATE TABLE IF NOT EXISTS git_repos (
  repo_path TEXT PRIMARY KEY,
  head_branch TEXT NULL,
  last_head_hash TEXT NULL,
  last_scanned_at REAL NULL,
  last_status TEXT NOT NULL,   -- ok | no_commits | not_a_repo | git_unavailable | failed
  last_error TEXT NULL
);

CREATE TABLE IF NOT EXISTS git_commits (
  repo_path TEXT NOT NULL,
  commit_hash TEXT NOT NULL,
  short_hash TEXT NOT NULL,
  author_name TEXT NOT NULL,
  author_date REAL NOT NULL,
  message_subject TEXT NOT NULL,
  head_branch TEXT NULL,
  files_changed INTEGER NOT NULL DEFAULT 0,
  additions INTEGER NULL,
  deletions INTEGER NULL,
  recorded_at REAL NOT NULL,
  PRIMARY KEY(repo_path, commit_hash)
);
CREATE INDEX IF NOT EXISTS idx_git_commits_repo_date ON git_commits(repo_path, author_date DESC);
CREATE INDEX IF NOT EXISTS idx_git_commits_date ON git_commits(author_date DESC);

CREATE TABLE IF NOT EXISTS git_commit_files (
  repo_path TEXT NOT NULL,
  commit_hash TEXT NOT NULL,
  file_path TEXT NOT NULL,
  additions INTEGER NULL,
  deletions INTEGER NULL,
  change_status TEXT NULL, -- A/M/D/R/etc or binary
  PRIMARY KEY(repo_path, commit_hash, file_path)
);
CREATE INDEX IF NOT EXISTS idx_git_commit_files_repo_hash ON git_commit_files(repo_path, commit_hash);

CREATE VIRTUAL TABLE IF NOT EXISTS git_commits_fts USING fts5(
  repo_path UNINDEXED,
  commit_hash UNINDEXED,
  short_hash UNINDEXED,
  author_name,
  message_subject,
  files_text,
  content=''
);
```

Notes:
- No diff text columns. No patch blobs.
- `files_text` in FTS is a compact joined string of file paths + counts (e.g. `Sources/A.swift +12 -3; README.md +1 -0`) capped to keep rows small.
- FTS rows are inserted/updated transactionally with commit rows (delete+insert by repo_path+commit_hash).
- Re-scan is idempotent (primary keys / replace semantics).

## How git records join store and index

| Layer | Responsibility |
|---|---|
| SQLite git tables | Source of truth for commit metadata and file-touch counts. |
| `git_commits_fts` | Search projection for chat retrieval (keyword/BM25). No embeddings in S8. |
| `GitCommitSearcher` | Queries `git_commits_fts` (and joins `git_commits` for date/hash/repo) returning git hits. |
| `HybridChunkRetriever` (extended) / `KeeperRetriever` | Merges file chunk hits (existing FTS+vec) with git commit hits. Applies policy filter to repo path and file paths. Returns unified `RetrievedChunk` results with source kind metadata. |
| `AnswerContextBuilder` / `PromptBuilder` | Formats git records as commit evidence lines including hash, date, repo, message, and files touched with counts (bounded). |
| `Citation` / validator | Supports commit citation markers so model must cite commit hash + date for git facts. |

Citation model extension (planned):
- Extend `Citation` with `kind` (`file` | `gitCommit`), optional `commitHash`, optional `repoPath`; keep existing file fields.
- File citation marker stays: `[cite: <file path> | <date>]`.
- Git citation marker: `[cite: commit <hash-or-short-hash> | <date>]` (hash must match a grounded commit record; date must match that record's formatted date).
- Validator accepts both marker forms. Git marker never opens diff text; it references stored metadata only.
- `CitationOpener`: file kind opens file path as today. Git kind opens repo folder (`repoPath`) in Finder when available; if missing, shows plain message "Keeper couldn't open that folder. It may have moved." No diff, no web.

This keeps D-007 citation rule ("commit hash and the date") visible in the answer and chip.

## Chat retrieval / citation behavior

- Git facts are answerable when a git commit record is in store and allowed by policy.
- Evidence context includes: `Commit: <short> (<hash>)`, `Repo: <repoPath>`, `Branch: <head_branch or unknown>`, `Date: <yyyy-MM-dd HH:mm>`, `Message: <subject>`, `Files touched: <path> (+a -d), ...`
- The prompt requires: for file facts cite `[cite: <file path> | <date>]`; for git facts cite `[cite: commit <hash> | <date>]`. Use only provided records.
- No line-level claims. If asked for line/diff, answer only from available metadata (file names/counts) or no-record.
- No-record still returned when neither file chunks nor git records support the question.

## S4 scope rules (must hold)

| Case | Expected behavior |
|---|---|
| Full Disk Access mode | Only repos under allowed scope roots and not paused/excluded are scanned/read. |
| Picked folders mode | Only repos inside picked roots are detected/scanned. A repo outside picked roots is ignored even if seen via path string. |
| Paused folder | Repo root/path under paused folder is not scanned; existing git rows are not returned by retrieval (policy filter). |
| Excluded path/file | Excluded repo/path is ignored by detector and filtered from retrieval/results. |
| Store internal paths | Ignored. |
| Revoked FDA / not started | No watcher/index/git scan starts; existing data remains local. |

Policy filter is applied both before scan/enqueue and again at retrieval/render time (defense in depth, same principle as S5).

## Plain failure states

| Condition | Internal status | User-visible/plain behavior |
|---|---|---|
| No `.git` repo found for context | `not_a_repo` / no row | No git evidence added; chat falls back to file evidence or no-record. Settings/debug status may show "No git repository found." |
| Repo has no commits | `no_commits` | Store repo status `no_commits`; no commit citations; chat answers "I couldn't find a record for that on this Mac." when only git evidence was requested and none exists. |
| `git` binary unavailable | `git_unavailable` | Record plain status; do not crash watcher/index/chat; chat unavailable only for git evidence, not for file evidence. |
| Git command fails / timeout / non-zero | `failed` | Store sanitized error code/message (no stdout diff, no secrets); continue app; retry on next eligible scan. |
| Repo outside allowed scope / paused / excluded | skipped by policy | No scan, no rows, no error surfaced to user. |
| Malformed git output | `failed` parse | Skip bad record, keep prior good rows; no crash. |

No raw stderr/stdout shown to users. Logs (if any) contain repo path basename/hash count only; never diff text.

## Proposed files (implementation step S8)

| File | Responsibility |
|---|---|
| `app/Keeper/Git/GitModels.swift` | `GitRepoStatus`, `GitCommitRecord`, `GitCommitFileChange`, `GitRepoRecord`, `GitScanJob`. |
| `app/Keeper/Git/GitRepoDetector.swift` | Walk up from file path to find `.git`; bounded depth; normalized paths. |
| `app/Keeper/Git/GitLogReader.swift` | Runs `git` commands (rev-parse/log numstat) with timeout/output cap; parses commits/files; never uses patch flags. |
| `app/Keeper/Git/GitStore.swift` | SQLite read/write for git_repos/git_commits/git_commit_files/git_commits_fts; transactional upsert/delete. |
| `app/Keeper/Git/GitScanCoordinator.swift` | Policy-aware scan decisions, dedupe/cooldown, bounded backfill from roots/event paths. |
| `app/Keeper/Git/GitScanQueue.swift` | Background serial queue for git scans (same non-blocking pattern as IndexQueue). |
| `app/Keeper/Git/GitCommitSearcher.swift` | FTS query over git commits; returns policy-filtered git evidence hits. |
| `app/Keeper/Store/StoreSchema.swift` | Add migration v3 git tables + git_commits_fts. |
| `app/Keeper/Store/SQLiteStore.swift` | Expose any needed helpers (no behavior change to existing paths). |
| `app/Keeper/Index/IndexingEventSink.swift` (or new `WatcherEventRouter`) | Also notify git coordinator of allowed file events (no .git events). |
| `app/Keeper/Chat/ChatModels.swift` | Extend `Citation`/`RetrievedChunk` for git commit citations (kind/hash/repoPath) while keeping file fields. |
| `app/Keeper/Chat/HybridChunkRetriever.swift` | Merge file hits + git commit hits; policy filter. |
| `app/Keeper/Chat/AnswerContextBuilder.swift` | Format git commit evidence lines. |
| `app/Keeper/Chat/PromptBuilder.swift` | Prompt rules for commit-hash citation marker. |
| `app/Keeper/Chat/AnswerCitationValidator.swift` | Validate both file and commit citation markers. |
| `app/Keeper/Chat/CitationOpener.swift` | Open repo folder for git citation; keep file-open behavior. |
| `app/Keeper/ConversationView.swift` / `ConversationViewModel.swift` | Render git citation chip label (`shortHash · date`) and tooltip (repo/message). Minimal change only. |
| `app/Keeper/AppDelegate.swift` | Wire git store/scanner/queue behind existing startup/policy flow; no UI blocking. |
| `app/KeeperTests/GitRepoDetectorTests.swift` | Repo detection walk-up, bounds, worktree `.git` file, no false positives. |
| `app/KeeperTests/GitLogReaderTests.swift` | Parses log+numstat, no-patch flags, rename/binary lines, timeout/failure mapping. |
| `app/KeeperTests/GitStoreTests.swift` | Migration v3, upsert/idempotent scan, no-diff columns, FTS rows. |
| `app/KeeperTests/GitScanCoordinatorTests.swift` | Policy gates (paused/excluded/picked), dedupe/cooldown, bounded root scan. |
| `app/KeeperTests/GitCommitSearcherTests.swift` | FTS finds commit by message/file path; policy filter. |
| `app/KeeperTests/ChatGitCitationTests.swift` | Context/prompt/validator accept commit-hash+date citation; reject unknown hash/date. |
| `app/KeeperTests/ConversationViewModelChatTests.swift` (extend) | Git citation chip/open behavior and no-record fallback. |
| `app/KeeperTests/SQLiteStoreTests.swift` / integration tests (extend) | Schema v3 present; existing v1/v2 unaffected. |

Files may be split/renamed during implementation, but no diff-text path, no S9/S10 features, and no network calls.

## Tests

| Part | Test |
|---|---|
| Repo detection | File inside repo returns repo root; file outside returns nil; walk-up bounded; `.git` file (worktree) accepted; nested repo resolves nearest root. |
| Policy/scope | Picked-folders mode ignores repo outside picked root; paused/excluded repo not scanned; store-internal path ignored; FDA/picked roots handled. |
| Git command construction | Uses arg array; includes `--numstat` and commit format; never includes `-p/--patch/-U/--cc/git show`. |
| Git log parsing | Parses hash/short/message/author/date/branch context; parses numstat additions/deletions/path; handles binary (`- -`) and renames; malformed line skipped safely. |
| No diff text | Stored records/FTS contain no patch markers/hunks; fixtures with diff-like text in message do not trigger patch reads; only metadata fields persisted. |
| Store migration v3 | Fresh DB creates git tables/indexes/FTS; existing v2 DB migrates; existing events/index tables intact. |
| Idempotent scan | Same repo/head rescanned does not duplicate commits/files; changed head adds new commits. |
| Search/retrieval join | Question matching commit message/file path returns git evidence; merged with file evidence; policy-filtered. |
| Citation by hash+date | Git answer validates `[cite: commit <hash> | <date>]`; wrong hash/date rejected; file citation still works. |
| No git / no commits / git fails | `not_a_repo`/`no_commits`/`git_unavailable`/`failed` produce plain statuses; no crash; chat returns no-record when no supporting evidence. |
| UI citation chip | Git chip shows short hash + date; tooltip shows repo/message; click opens repo folder; missing repo folder shows plain error. |
| Regression | Existing S1-S7 tests remain green. |

Test style: XCTest with temp git repos created via `FileManager` + `/usr/bin/env git` in test setup (local only), fake command runner for failure/timeout/no-git cases, in-memory/fake stores where appropriate. No network. No Apple Intelligence.

## Build and test commands (implementation step)

```bash
# Build (no signing, local debug)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

Run from repo root: `/Volumes/Bolt-SD/Projects/Labs/keeper`.

## Smoke check (manual, implementation step)

1. In a watched/picked repo with commits, change a tracked file and ask "what changed in this repo recently?" -> answer cites commit hash + date.
2. Ask about a touched file name -> answer includes commit with file/count and cites commit hash + date.
3. Confirm no diff text appears in UI, store rows, or logs.
4. Ask in a non-git folder -> no crash; plain no-record (or no git evidence).
5. Repo with no commits -> plain no-record / no-commits status.
6. Simulate git unavailable/failure -> plain failure status, file Q&A still works.
7. Paused/excluded/picked-folder-outside repo -> not scanned, not cited.
8. Existing file citation flow still opens files.

## Manager review pass

- **Product fit:** S8 answers the real "what changed in this project, where, when" question from D-007 without exposing code diffs.
- **Scope control:** Metadata + counts only. No diff/patch, no line blame, no GitHub remote, no S9/S10.
- **Trust/safety:** `.git` stays noise; git reads use local CLI metadata commands; no diff text stored/indexed/logged; policy gates before scan and before retrieval.
- **User clarity:** Commit-hash+date citation makes git answers auditable. Failures are plain and non-blocking.
- **Risk:** Git CLI variance and output parsing. Mitigated by arg-array commands, caps/timeouts, fixtures, and "fail plain" behavior.

Review fixes applied to this plan:
- Added explicit bounded root scan (no full home walk) and event-driven repo detection.
- Added policy defense-in-depth at scan and retrieval.
- Added git-unavailable/no-commits/not-a-repo/failed states as first-class.
- Kept citation change minimal but sufficient (file citations unchanged; git citations add hash).

## Engineer review pass

- **No diff text path:** command allowlist/arg construction excludes patch flags; store schema has no patch columns; tests assert absence.
- **Performance:** no recursive home scan; bounded ancestor walk; dedup by repo root/head; background queue; command/output caps.
- **Schema/migration:** v3 additive migration; idempotent upserts; FTS rows transactionally replaced per commit.
- **Join design:** git metadata is source of truth in SQL; FTS is search projection; retriever merges file and git evidence under policy filter.
- **Citation compatibility:** existing file citation marker remains valid; validator gains commit-marker branch; unknown hash/date still fails safe.
- **Concurrency:** git scan queue is serial/background; no watcher/UI blocking; store writes go through SQLiteStore serialized queue.
- **Failure isolation:** git errors recorded as repo status and do not break file indexing or chat.
- **Testability:** command runner protocol for GitLogReader allows deterministic timeout/failure tests; temp git repos cover real parsing.

Review fixes applied to this plan:
- Chose FTS-only git search in S8 (no embeddings) to keep S8 light and deterministic; can upgrade later without schema break.
- Specified commit citation marker format and opener behavior to avoid breaking S7 file chips.
- Added transactional FTS/upsert rule and capped `files_text` to avoid index bloat.
- Added "no raw stderr/stdout to user" and "never log diff text" guardrails.

## Open questions (confirm before implementation)

1. **Branch field meaning:** D-007 lists "branch" in commit list. Plan records current HEAD branch as repo context and includes it in evidence; commit rows may also carry head-branch-at-scan. Confirm this is acceptable (git commits are not intrinsically single-branch).
2. **Commit history depth:** plan caps to latest 200 commits per repo for v1 performance. Confirm cap.
3. **Git citation chip click:** plan opens repo folder in Finder (not a file, not diff). Confirm preferred behavior.
4. **Git search mode:** plan uses FTS5 keyword search for git commits (no embeddings) in S8. Confirm this is enough.

## Done when (implementation step)

- Keeper finds allowed-scope git repos and reads commit metadata + files touched with change counts.
- No diff text is read/stored/indexed/logged.
- Git records are stored in SQLite v3 and searchable for chat.
- Git answers cite commit hash and date; file answers still cite file path and date.
- Paused/excluded/picked-folder scope rules are enforced.
- No-git/no-commits/git-failure states are plain and non-crashing.
- Tests and smoke checks pass; board moved with proof.
