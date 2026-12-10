# S4 plan: Permission ask and "What Keeper cannot see" panel

| Field | Value |
|---|---|
| Card | S4 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-008, D-009 (paused face state), D-002 (level B scope / FDA), S2 (watcher start/stop), S3 (store lifecycle) |

## Goal

Add a first-run permission ask and a standing "What Keeper cannot see" surface. S4 gates watcher start on an explicit user choice, shows a plain-language Full Disk Access ask before any watch begins, and gives the user a live view of closed paths, per-folder pause switches, and an exclude list. Paused/excluded folders write no records. If Full Disk Access is revoked after a full-scope grant, watching stops and the menu bar face shows the paused (dim) state.

## Scope (in)

- First-run gate: on first launch, show one plain permission screen before starting `FileWatcherService`.
- Full Disk Access (FDA) path: explain what the grant gives, what stays closed (SIP/protected paths), and that the grant can be taken back at any time; offer "Open System Settings" (FDA pane) and "I granted access" (recheck) actions.
- Small-scope fallback: if the user refuses FDA, offer picked folders as a small-scope start and state clearly that the scope is small (D-008 limit 2). Picked folders use `NSOpenPanel`; selected folders become the watch scope.
- Persisted permission choice/scope in `UserDefaults` (first-run completed, scope mode, picked folders, paused folders, excluded paths).
- FDA status check via an injectable file-probe (no private API): probe a known protected path (default: `~/Library/Mail` then `~/Library/Safari` as fallback probe set) with `FileManager.isReadableFile`; treat readable as granted. The checker is protocol-backed for tests.
- "What Keeper cannot see" view inside the existing floating panel (not a new menu-bar surface; D-009 rule 2 keeps menu-bar click opening the chat panel only). A visible control in `ConversationView` opens it as a sheet/subview in the same panel.
- Panel contents: plain statement that Keeper never claims full sight; live list of closed paths (SIP/protected roots first), current grant/scope status, per-folder pause switches, and an exclude list with add/remove.
- Pause/exclude enforcement: a `WatchPolicy` supplied to `FileWatcherService`; any event path covered by a paused or excluded folder is ignored (no full record, no noise count).
- Watch-scope change handling: changing picked folders, pause state, excludes, or revoking FDA stops/restarts the watcher as needed through `AppDelegate`.
- Revocation handling: when scope mode is full and FDA probe fails (checked on launch, on app activation, and when the sight-limits view appears), stop watcher, mark state revoked, and show paused face.
- Minimal paused face: `StatusItemController` renders the owl dimmed (reduced alpha/template variant) when state is paused/revoked; no animation/polish beyond this state signal (polish out of scope).

## Scope (out)

- No indexing, embeddings, FTS5, or sqlite-vec (S5).
- No chat/LLM answers, citations, or "answer states limit" logic (S6/S7) beyond the static/plain copy in the permission UI.
- No git read (S8).
- No Endpoint Security, no process-name capture, no system extension (S9).
- No polish pass: no custom animation, no sound, no dark-mode tuning beyond system defaults, no reduce-motion-specific motion (S10). Paused face is a minimal dim state only.
- No new SQLite tables/migrations (store schema unchanged).
- No system snapshot capture.

## D-008 rule mapping

| D-008 rule | Plan |
|---|---|
| 1. Ask at first run, one plain screen, before watch starts; state what grant gives, what stays closed, can be taken back | `PermissionWindowController` presents `PermissionAskView` before `FileWatcherService.start()`; copy includes grant gives / stays closed / take back any time. |
| 2. Standing "What Keeper cannot see" panel with live list of closed paths, SIP paths first | `WhatKeeperCannotSeeView` lists `SightLimits` closed paths (SIP/protected) and current grant status; reachable from existing panel. |
| 3. Per-folder pause switches and exclude list; paused/excluded writes no records | `PermissionPreferences` stores paused/excluded paths; `WatchPolicy` filters in watcher; UI exposes toggles and add/remove. |
| 4. Never claim full sight | All permission/sight-limit copy uses "cannot see / may miss / small scope" language; no "full sight" claim. |
| 5. Grant taken back => watch stops and face shows paused state (D-009) | `PermissionService` recheck + `AppDelegate` stops watcher and sets `StatusItemController` paused/dim. |

## D-009 constraint resolution

D-009 rule 2 states "A click on the face opens the chat panel. No other surface opens from the menu bar in v1." D-008 requires a standing "What Keeper cannot see" panel. S4 resolves this by keeping one menu-bar surface (the existing panel) and adding a "What Keeper cannot see" control inside `ConversationView` that presents the sight-limits view as a sheet in the same panel. No new menu-bar item or second menu-bar window.

## Files to create

| File | Responsibility |
|---|---|
| `app/Keeper/Permissions/PermissionState.swift` | Value types/enums for permission state (`needsFirstRun`, `grantedFull`, `pickedFolders`, `revoked`, `pausedByUser` as needed), scope mode, and a small status snapshot for UI/tests. |
| `app/Keeper/Permissions/PermissionPreferences.swift` | UserDefaults-backed store for `hasCompletedFirstRun`, scope mode, picked folder paths, paused folder paths, excluded paths. Normalizes paths. No watcher logic. |
| `app/Keeper/Permissions/FullDiskAccessChecker.swift` | Protocol + default implementation that checks FDA by probing protected paths via injectable `FileManager`/probe closure. Returns granted/denied with probe evidence for tests. |
| `app/Keeper/Permissions/SightLimits.swift` | Pure model for "cannot see" entries: SIP/protected system paths (static list, SIP first), grant-required areas, and user-excluded/paused entries. Produces display rows; never claims full sight. |
| `app/Keeper/Permissions/WatchPolicy.swift` | Pure path policy: decides whether a path is allowed given scope roots, paused folders, and excluded folders. Used by watcher; "paused or excluded => no record". |
| `app/Keeper/Permissions/PermissionAskViewModel.swift` | First-run screen state/actions: open System Settings FDA pane, recheck grant, choose picked folders, confirm small scope, expose plain-language copy/state. |
| `app/Keeper/Permissions/PermissionAskView.swift` | One plain first-run screen. States what grant gives, what stays closed, and that grant can be taken back. Actions: Open System Settings, I've granted access, Use picked folders only. No watch starts here. |
| `app/Keeper/Permissions/PermissionWindowController.swift` | Owns the first-run NSWindow/hosting controller; presents ask screen modally/on launch and returns/dispatches the user's choice. |
| `app/Keeper/Permissions/WhatKeeperCannotSeeViewModel.swift` | Loads live sight-limit rows, grant status, picked/paused/excluded folders; supports toggle pause, add/remove exclude, add/remove picked folder (small scope), and recheck access. |
| `app/Keeper/Permissions/WhatKeeperCannotSeeView.swift` | SwiftUI view/sheet showing "What Keeper cannot see", closed-path list, scope status, pause switches, exclude list editor. Plain language, no full-sight claim. |
| `app/KeeperTests/PermissionPreferencesTests.swift` | Round-trip defaults, path normalization, default first-run state. |
| `app/KeeperTests/FullDiskAccessCheckerTests.swift` | Probe-based grant/denied results using injectable readable-path probe; no real system-settings dependency. |
| `app/KeeperTests/WatchPolicyTests.swift` | Paused/excluded paths are blocked; non-paused watched paths allowed; picked-scope root enforcement; normalized path matching. |
| `app/KeeperTests/SightLimitsTests.swift` | SIP/protected paths present first; rows include "closed by macOS" reason; never-empty cannot-see list. |
| `app/KeeperTests/WhatKeeperCannotSeeViewModelTests.swift` | Pause/exclude mutations update preferences and exposed rows; revoked/granted status reflected; small-scope copy/state exposed. |

## Files to change

| File | Change |
|---|---|
| `app/Keeper/AppDelegate.swift` | Load `PermissionPreferences`; if first run needed show `PermissionWindowController` before watcher start. Start watcher only after completed choice. Build `WatchScope` from full FDA (`.levelB`) or picked folders. Wire `WatchPolicy` and store sink. Observe app-activation/revocation checks; stop/restart watcher on scope/permission changes; close store cleanly. |
| `app/Keeper/StatusItemController.swift` | Accept/update a paused-state input; dim owl image when paused/revoked; keep normal template image when active/idle. |
| `app/Keeper/PanelController.swift` | Provide access for presenting the sight-limits sheet from the existing panel (pass dependencies or a view-model factory) without adding a new menu-bar surface. |
| `app/Keeper/ConversationView.swift` | Add a small "What Keeper cannot see" control (footer/button) that opens `WhatKeeperCannotSeeView` as a sheet in the same panel. Keep existing empty state/input behavior. |
| `app/Keeper/ConversationViewModel.swift` | Minimal additions only if needed for sheet presentation state; no chat/index logic. |
| `app/Keeper/Watcher/FileWatcherService.swift` | Accept optional `WatchPolicy` (or closure) and consult it before noise/record handling; blocked paths produce no sink calls. Keep existing size/kind behavior unchanged. |
| `app/Keeper/Watcher/WatchScope.swift` | Add `static func pickedFolders(_ paths:[String], fileManager:) -> WatchScope` (normalized, deduped, existing/valid paths only) for small-scope mode. |
| `app/Keeper/OwlFace.swift` | Add a dim/paused menu-bar image variant (or alpha helper) used by `StatusItemController`. No new animation assets. |
| `app/Keeper.xcodeproj/project.pbxproj` | Add new `Permissions/` sources to Keeper target and new test files to KeeperTests target. |
| `docs/BOARD.md` | Move S3 to Done, move S4 to Doing, keep S5 in Backlog, update NOW block. |

## Tests to add

| Test | Proves |
|---|---|
| `PermissionPreferencesTests.testDefaultsToFirstRunIncomplete` | Fresh defaults require first-run ask. |
| `PermissionPreferencesTests.testRoundTripScopePauseExclude` | Scope mode, picked folders, paused folders, excluded paths persist and normalize. |
| `FullDiskAccessCheckerTests.testGrantedWhenProtectedProbeReadable` | Readable protected probe => granted. |
| `FullDiskAccessCheckerTests.testDeniedWhenProtectedProbeUnreadable` | Unreadable probe => denied/revoked. |
| `WatchPolicyTests.testExcludedPathWritesNoRecord` | Excluded path is blocked. |
| `WatchPolicyTests.testPausedFolderBlocksDescendantPath` | Paused folder blocks descendant paths. |
| `WatchPolicyTests.testAllowedPathPasses` | Normal watched path passes. |
| `WatchPolicyTests.testPickedScopeBlocksOutsideRoot` | Small-scope mode blocks paths outside picked roots. |
| `SightLimitsTests.testIncludesSIPPathsFirst` | SIP/protected paths appear and are ordered/present as closed. |
| `SightLimitsTests.testNeverClaimsFullSightCopyKeys` | View model/copy inputs include limit language (no "full sight"). |
| `WhatKeeperCannotSeeViewModelTests.testTogglePauseUpdatesPreference` | Pause switch updates stored policy. |
| `WhatKeeperCannotSeeViewModelTests.testExcludeAddRemoveUpdatesRows` | Exclude list edits update rows/preferences. |
| `WhatKeeperCannotSeeViewModelTests.testRevokedStateStopsWatchSignal` | Revoked FDA exposes paused/revoked status for AppDelegate/UI. |
| `FileWatcherService` existing tests remain green | Watcher behavior unchanged when no policy blocks paths. |
| `FileWatcherService` new test (in existing or new test file): `testPausedOrExcludedPathProducesNoSinkEvents` | Policy-blocked path emits neither record nor noise count. |

## Build and test commands

```bash
# Build (no signing, local debug)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

Run from repo root: `/Volumes/Bolt-SD/Projects/Labs/keeper`.

## Smoke check (manual, on-screen)

1. Launch built Debug app with fresh preferences (`defaults delete <bundle-id>` or clean user defaults domain) — first-run permission screen appears before watching starts; no watcher-start side effects until choice made.
2. Confirm ask screen states: what FDA gives, what stays closed, grant can be taken back; has "Open System Settings", "I've granted access", "Use picked folders only".
3. Choose "Use picked folders only", pick one temp folder, confirm app continues in small-scope mode and states scope is small.
4. Open panel (menu-bar owl click) → open "What Keeper cannot see" → verify SIP/protected closed paths listed, pause switches and exclude list visible/editable.
5. Add/pause the picked folder or exclude it; create a file inside it; verify no new event record is written for that path (`sqlite3 ~/Library/Application\ Support/Keeper/keeper.sqlite "SELECT path FROM events ORDER BY event_time DESC LIMIT 20;"`).
6. For FDA mode (manual): grant FDA, relaunch, confirm watcher starts; then remove Keeper from FDA and reactivate app / reopen sight-limits view — watcher stops and owl appears dim/paused.
7. Quit app cleanly; confirm no crash and store closes.

## Manager review pass

- **Product fit:** Matches D-008 exactly: first-run ask, plain language, standing cannot-see surface, pause/exclude controls, no full-sight claim, revoke => stop + paused face.
- **Scope control:** No indexing/chat/git/ES/polish. No schema changes. Minimal face-state work only where D-008/D-009 require it.
- **Risk:** FDA detection is probe-based (macOS gives no direct FDA API). Plan uses injectable probe and conservative UI copy ("Keeper may not have access") to avoid false certainty.
- **UX constraint:** D-009 menu-bar rule is respected by placing sight limits inside existing panel.
- **Small-scope fallback:** Explicitly included per D-008 limit 2.

## Engineer review pass

- **Lifecycle:** Watcher must not start before first-run completion; AppDelegate becomes the single lifecycle coordinator for permission state + watcher + store.
- **No-record guarantee:** Enforcement lives in `FileWatcherService` policy check before sink calls, so blocked paths produce neither `ChangeRecord` nor `NoiseCount` (D-008 rule 3).
- **Path normalization:** Reuse/align with `WatchScope.canonicalPath` / `NoiseRuleMatcher.normalize` to avoid `/var` vs `/private/var` mismatches.
- **Revocation detection:** Probe on launch, `applicationDidBecomeActive`, and sight-limits refresh; stop watcher idempotently.
- **Concurrency:** Policy reads/writes are on main/preferences + service lock discipline; watcher already serializes event handling on its queue.
- **Testability:** Probe and preferences injected; no System Settings or real FDA dependency in unit tests.
- **Project file:** New Swift files must be added to `project.pbxproj` (Keeper target) and tests to KeeperTests target; missing pbxproj entries are a common build failure.
- **Out of scope guard:** No attempt to read file contents for FDA probe beyond readability/metadata-safe checks.

## Done when

- First-run ask appears before watcher start and records the user's choice.
- FDA mode starts level-B watch only after grant/choice; picked-folder mode starts small-scope watch and states scope is small.
- "What Keeper cannot see" is reachable from the existing panel and shows SIP/protected closed paths, grant/scope status, pause switches, and exclude list.
- Paused/excluded folders produce no event/noise records.
- FDA revocation stops watching and dims the menu-bar owl face.
- New unit tests pass; existing S1-S3 tests remain green.
- `xcodebuild ... build` and `xcodebuild ... test` pass with the commands above.
- Smoke check passes.
- S4 card moved with proof (commit hash + test result) after implementation; this plan step commits plan + board move only.
