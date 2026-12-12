# S10 plan: Polish (states, face, motion, dark mode, sound, empty states)

| Field | Value |
|---|---|
| Card | S10 |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-001 (native Swift/SwiftUI/AppKit), D-005 (no cloud/telemetry), D-006 (FM default, no Ollama), D-009 (face/states/motion/sound/empty states), D-010 (panel form/states), S1 panel shell, S4 permission flow, S5 index, S6/S7 chat panel, S8 git read, S9 watch-level status line |
| D-009 lock | One owl face in menu bar. Still at rest. In motion while indexing or answering. Paused/no grant = dim. Error = still with badge. Click opens chat panel. Designed states: first run, permission ask, indexing, idle, answering, no result, error, paused. Motion obeys Reduce Motion (with Reduce Motion on: still form change, never motion). Sound only where a user expects it; face makes no sound at state change. Empty states carry one plain line and one clear action. |
| D-010 lock | One native floating panel under the owl. Resizable. Question at bottom, answers above. Citation chips open file. Escape/click away closes; in-flight answer not lost. Panel states: idle, answering, no result, error. |

## Goal

Make the existing Keeper surfaces feel finished and honest: one clear face state per real app state, final owl art (still + small/slow motion only when working), native dark mode and vibrancy, no surprise sounds, and every empty/error state giving one plain line and one clear action. Polish only — no new data sources, no new answer logic, no cloud, no telemetry.

## Scope (in)

- Define the face form and panel form for every D-009 designed state: first run, permission ask, indexing, idle, answering, no result, error, paused.
- Replace placeholder `OwlFace` asset with final owl face art (still rest asset + motion frames/assets for indexing/answering). Motion small, slow, only while indexing or answering; obey Reduce Motion.
- Dark mode and vibrancy for the panel and permission window using native materials/semantic colors only (no custom color palette, no web view).
- Sound audit: keep only sounds a user expects (none identified in current scope); add none at state change.
- Empty states: one plain line and one clear action (idle, no result, no permission / paused, permission-needed, index empty/not ready where surfaced, settings/save feedback where applicable).
- Wire real state signals (first run, permission missing/paused, indexing active, answering active, last answer no-record, last answer error) into one status model used by menu bar face + panel.
- Tests for state mapping, Reduce Motion behavior, empty-state copy presence, and "no sound at state change" guard.

## Scope (out)

- No new watcher/index/chat/Git retrieval behavior (S2-S8 own logic).
- No S9 entitlement/extension work and no claim of level C active.
- No history sidebar, no transcript persistence UI.
- No Ollama, no cloud sync, no telemetry, no analytics.
- No custom drawing engine / Lottie / web animation runtime. Use native AppKit/SwiftUI image animation (or `NSImage` frame animation) only.
- No system snapshot capture (see open item below).

## Open item (must be placed): 5-minute system snapshot

Plan v1 includes: "It takes a system snapshot every 5 minutes: RAM use, CPU use, disk free, top apps." This is **not built** and has **no card**.

**Decision: land as its own card before S11, not inside S10.**

| Option | Pick | Reason |
|---|---|---|
| Inside S10 | No | S10 is a polish pass (states, art, motion, dark mode, sound, empty states). Snapshot is new data capture + store schema/rows + scheduler + privacy boundary + chat/index surface. Mixing it into polish hides new behavior behind a visual card and gives no clean proof boundary. |
| Own card before S11 | **Yes** | It is a v1 plan-v1 promise (phase 2/3 data) with real design choices: what "top apps" means, where it is stored, retention, whether it is queryable in chat, and CPU/RAM sampling cost. It needs its own scope, schema decision, tests, and proof. It must land before S11 manual check because S11 validates the v1 promise. |

**Board impact (when planned):** add a snapshot card in Backlog before S11 (name/number chosen at planning time, e.g. "S10b System snapshot" or a dedicated card), move S11 after it. Do not start it in this S10 plan commit.

## Current state (facts from code)

| Area | Current value | S10 impact |
|---|---|---|
| Owl face asset | `Assets.xcassets/OwlFace.imageset` + `OwlFace.menuBarImage(paused:)` (static PNG, template when not paused, dimmed when paused) | Replace with final art; add motion form and error badge form. Keep template-friendly/menu-bar-safe rendering. |
| Status states | `StatusItemController` tracks `isPaused`, `isAnswering`, `levelStatusLine`; no indexing, no error badge, no first-run/permission-ask face state | Introduce a single `KeeperFaceState` (or equivalent) mapping real app signals. |
| Panel states | `ConversationView` has idle empty state, answering row, answer/no-record/failure/unavailable messages via `ConversationViewModel` | Keep; make copy/actions conform to "one plain line and one clear action" where missing; add explicit no-result empty-state treatment. |
| Permission flow | `PermissionAskView` shown in separate window at first run; status line exists; app sets paused when first run not complete | Map first run / permission ask / no-grant-paused to face+panel forms without changing D-008 rules. |
| Indexing signal | `IndexQueue` / `Indexer` run in background; no UI state surfaced | Add a narrow "indexing" signal (queue active / work in progress) for face motion only; no progress bar, no noisy counts. |
| Motion | No animation code; face is static | Add small/slow motion only for indexing/answering; gate by `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` (and SwiftUI `accessibilityReduceMotion` where applicable). |
| Sound | No `NSSound`/audio code in app | Keep none. Do not add state-change sounds. |
| Vibrancy / dark mode | `ConversationView` uses semantic colors (`windowBackgroundColor`, `controlBackgroundColor`, `secondary`); panel is borderless/clear/opaque=false but content has solid window background; no `NSVisualEffectView` | Use native vibrancy/material for panel background (e.g. `NSVisualEffectView`/SwiftUI `Material`) and semantic colors only; verify light/dark. |
| Empty states | Idle has one line but no action; no-result is a message (has line, no action); unavailable/error messages have no action | Normalize to one plain line + one clear action per state. |

## 1) Designed states (D-009): face form + panel form

The table below is the S10 source of truth. Every D-009 state has one face form and one panel form. "Panel form" means what the user sees when they open/click the panel in that state (or the permission window for first-run/permission ask).

| State | When it is true | Face form (menu bar) | Motion | Panel form | Empty/error copy (one plain line) | Clear action |
|---|---|---|---|---|---|---|
| First run | `hasCompletedFirstRun == false` before a choice is made | Dim owl, still. No badge. | None (still). | Permission window opens (existing S4 window) with plain explanation. | "Keeper needs your choice before it starts watching." (existing) | "Open System Settings" or "Use picked folders only" (existing). |
| Permission ask / no grant (paused) | First run completed as FDA mode but FDA not granted, or watcher paused because access missing | Dim owl, still. | None. | Panel shows a paused/no-access state above the conversation area (or a compact status card) when access is missing; "What Keeper cannot see" remains available. | "Keeper is paused because Full Disk Access is not granted." | "Open System Settings" (button) plus existing "I granted access" path via permission/settings flow as applicable. |
| Indexing | Watcher/index pipeline is active and index queue has work in progress (ingest/backfill running) and not paused/error-blocked | Final owl in motion (small, slow). | Yes, only when indexing; **still** when Reduce Motion is on. | Panel idle/chat remains usable. Small status line near top/footer: "Indexing recent changes..." (only while true). | No blocking empty state; if no messages: idle empty state. | "Ask Keeper" (normal input). |
| Idle | Permission granted/picked scope active, not indexing, not answering, no current error banner | Final owl at rest, still. | None. | Idle empty state when no messages. | "Ask about a file, a change, or a day." | Focus question field / "Ask" (existing). |
| Answering | A question is in flight (`isAnswering == true`) | Final owl in motion (small, slow). | Yes, only while answering; **still** when Reduce Motion is on. | User question visible + "Finding an answer..." row (existing). Input disabled. | N/A (progress row). | "Wait" is implicit; no extra button. Closing panel keeps answer (D-010). |
| No result | Last answer result is `noRecord` (or panel shows no-record answer state) | Resting owl (still) unless indexing/answering also active; no error badge. | None. | No-record message in conversation (existing S6/S7 text). | "I couldn't find a record for that on this Mac." | "Try a file name, folder, or date." (action: focus input + set placeholder/helper; no fake search). |
| Error | Last answer/result is unavailable/failure OR a visible app error state (store unavailable / index unavailable surfaced) that prevents a normal answer | Final owl still with a small error badge (dot/mark), not motion. | None. | Plain error/unavailable message (existing `ChatFailure.plainMessage` mapping). | Use the specific plain failure line (existing). | One clear action by case: "Open Settings" (BYOK/FM cases), "Try again" (transient failure), or "Open What Keeper cannot see" (scope/permission case). |
| Paused | User-paused or scope inactive by user choice (picked folders empty/paused as defined by policy), distinct from missing FDA revocation | Dim owl, still. | None. | Panel shows paused state card. | "Keeper is paused." | "Resume watching" (or "Open Settings"/scope action) — exact control follows existing S4 scope controls; no new scope model. |

State precedence (highest first), so the face is never ambiguous:
1. Permission ask / no grant / paused (blocked) -> dim still.
2. Error badge state -> still with badge (unless blocked; blocked wins).
3. Answering -> motion (or still-change if Reduce Motion).
4. Indexing -> motion (or still-change if Reduce Motion).
5. Idle/no result -> rest still.

No-result is a panel content state, not a persistent face error. Error badge is for real failures/unavailable states, not "no record".

## 2) Final owl face art and motion

| Item | Plan |
|---|---|
| Asset replacement | Replace `OwlFace.imageset` placeholder PNGs with final owl face art exported for menu bar (1x/2x). Keep asset name `OwlFace` to avoid code churn, or version with `OwlFaceRest` + `OwlFaceWork` set but one enum entry point. |
| Rest form | Still face, readable at 18pt menu bar size, template-friendly for dark/light menu bar when appropriate. |
| Motion form | Small, slow motion while indexing or answering. Implement as a short frame sequence (e.g. 3-6 frames) or two-state native animation; frame duration slow (>= 240ms) and amplitude small (blink/bob, not bounce). |
| Reduce Motion | If `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is true, never animate. Show a still "working" variant (subtle glyph change/badge) instead of motion. Same for "differentiate without color" where relevant. |
| Paused form | Dim/resting form as today, but using final art. |
| Error form | Still rest face plus small badge (native drawing or composed template image) indicating error; no red alarm animation; no sound. |
| Implementation seam | `OwlFace` becomes a small renderer/provider: `image(for state: KeeperFaceState, reduceMotion: Bool)`. `StatusItemController` owns a timer only when motion is allowed and state is indexing/answering. Timer stops on idle/paused/error/hidden. |
| Performance | No per-frame allocation storms; preloaded/cached images. No animation when menu bar is unavailable. |

## 3) Dark mode and vibrancy (native only)

| Surface | Plan |
|---|---|
| Panel background | Replace solid-only feel with native vibrancy/material behind content (`NSVisualEffectView` hosting or SwiftUI `.background(.ultraThinMaterial/.regularMaterial)` as appropriate for macOS target). Keep borderless floating panel style. |
| Colors | Semantic/system colors only (`.primary`, `.secondary`, `Color(nsColor: .labelColor/.secondaryLabelColor/.controlBackgroundColor/.windowBackgroundColor)` or SwiftUI material-aware equivalents). No hardcoded hex colors. |
| Dark mode | Verify all states in light and dark: text contrast, citation chips, settings sheet, permission window, paused/error banners, footer links. |
| Permission window | Use default AppKit/SwiftUI window background and semantic colors; no custom background. |
| Accessibility | Respect Increase Contrast / Reduce Transparency by falling back to solid semantic backgrounds when needed (native materials handle much of this; avoid custom opacity hacks). |

## 4) Sound

| Rule | Plan |
|---|---|
| State change | No sound on state change (D-009). No sound when indexing starts/stops, answering starts/stops, errors appear, panel opens/closes. |
| User-expected sound | None added by S10. The app has no send/receive chat sound convention today; adding one would be unexpected. If macOS plays a standard system beep for an invalid action (native behavior), do not suppress it globally. |
| Guard | Code review/test guard: no `NSSound`, `AVAudioPlayer`, `AudioServicesPlaySystemSound`, or custom beep calls in app target except an explicit allowlist (expected empty). |

## 5) Empty states (one plain line, one clear action)

| State | Plain line | Clear action |
|---|---|---|
| Idle (no messages) | "Ask about a file, a change, or a day." | Ask field focused / Ask button. |
| No result | "I couldn't find a record for that on this Mac." | "Try a file name, folder, or date" (focus input). |
| Index unavailable / not ready | "Keeper's index is not ready yet." (existing failure text) | "Try again" (resubmit) after indexing; keep message plain. |
| FM unavailable (default route) | Existing `ChatFailure.foundationModelsUnavailable.plainMessage` | "Open Settings" (switch/check BYOK) or follow message guidance. |
| BYOK missing key / disclosure / invalid endpoint | Existing plain failure messages | "Open Settings". |
| Store/search unavailable | Existing plain failure messages | "Try again". |
| Paused / no FDA grant | "Keeper is paused because Full Disk Access is not granted." | "Open System Settings". |
| Paused (user/scope) | "Keeper is paused." | "Resume watching" / scope control (existing control surface). |
| No picked folders (small scope) | "No folders are picked for Keeper to watch." | "Choose folders" (existing picker flow). |
| Citation file missing | "Keeper couldn't open that file. It may have moved." (existing) | "Ask another question" / pick another citation (implicit). |
| Git repo folder missing | "Keeper couldn't open that folder. It may have moved." (existing) | "Ask another question" (implicit). |

Rule: no empty panel/sheet without a next step. Buttons/links are native (`Button`, `.buttonStyle(.link)`), not custom banners.

## 6) Proposed files (implementation step S10)

| File | Responsibility |
|---|---|
| `app/Keeper/OwlFace.swift` | Final asset loading, state-to-image mapping, optional frame animation support, Reduce Motion still variant. |
| `app/Keeper/StatusItemController.swift` | Own `KeeperFaceState`, apply face frames/timer, error badge, paused dim, accessibility labels/tooltips. |
| `app/Keeper/KeeperFaceState.swift` (new) | Small enum/model for face states + precedence resolver from app signals. |
| `app/Keeper/AppDelegate.swift` | Provide indexing/permission/error signals; wire state updates. |
| `app/Keeper/ConversationView.swift` | Vibrancy/material background, empty/error action rows, consistent plain copy/actions. |
| `app/Keeper/ConversationViewModel.swift` | Expose enough state for no-result/error/idle rendering (already mostly present); add action hooks (focus input / open settings / retry). |
| `app/Keeper/PanelController.swift` | Panel material/vibrancy hookup if using NSVisualEffectView host; keep sizing/close behavior unchanged. |
| `app/Keeper/Permissions/PermissionAskView.swift` | Dark-mode/vibrancy-safe semantic styling check; keep copy/action structure. |
| `app/Keeper/Permissions/PermissionAskViewModel.swift` | Only if action/copy normalization needs it. |
| `app/Keeper/Index/IndexQueue.swift` or small observer | Expose "isIndexing/workInProgress" signal (minimal, thread-safe). |
| `app/Keeper/Assets.xcassets/OwlFace.imageset/*` | Final still assets. |
| `app/Keeper/Assets.xcassets/OwlFaceWorking*.imageset/*` (or equivalent) | Motion/still-working assets if frame-based. |
| `app/KeeperTests/KeeperFaceStateTests.swift` | Precedence mapping tests. |
| `app/KeeperTests/StatusItemControllerStateTests.swift` | Face state to image/tooltip/badge selection tests (no real animation timing). |
| `app/KeeperTests/ConversationViewModelEmptyStateTests.swift` (or extend existing) | No-result/error/idle action-copy expectations. |
| `app/KeeperTests/NoSoundGuardTests.swift` (small static guard) | Assert no sound API usage in app source paths. |

Files may be adjusted during implementation, but no new app subsystems outside polish/state wiring.

## 7) Test plan

### 7A. Unit tests (no entitlement, no network)

| # | Test | Pass condition |
|---:|---|---|
| 1 | Face-state precedence: paused beats answering/indexing/error | Resolver returns paused/dim state. |
| 2 | Face-state precedence: error badge beats idle/no-result but not blocked | Returns error-still state. |
| 3 | Face-state precedence: answering beats indexing | Returns answering motion-eligible state. |
| 4 | Face-state precedence: indexing beats idle | Returns indexing motion-eligible state. |
| 5 | Reduce Motion on => no animated frames selected | Motion-eligible states resolve to still working variant; animation timer not started. |
| 6 | Reduce Motion off + answering/indexing => motion allowed | Motion-eligible states resolve to animated form. |
| 7 | No-result message kind maps to no-result panel state, not error badge | Face remains idle/rest (unless other active state); panel shows no-record line/action. |
| 8 | Failure/unavailable maps to error panel state | Panel shows plain message and one action; face can show error badge only when appropriate. |
| 9 | Empty idle state has line + action | View model/view test confirms "Ask about a file, a change, or a day." and ask action is available. |
| 10 | Paused/no-grant state has line + action | "Keeper is paused..." / permission line and "Open System Settings" action present. |
| 11 | No sound APIs in app target | Static source scan finds no `NSSound` / `AVAudioPlayer` / `AudioServicesPlaySystemSound`. |
| 12 | Citation missing-file notice remains plain | Existing open-failure messages unchanged. |
| 13 | Dark-mode safety (snapshot/manual) | No hardcoded non-semantic colors introduced (static scan for hex/colorset misuse where practical). |

### 7B. Manual checks (Abhinav)

| # | Check | Pass condition |
|---:|---|---|
| M1 | Light/dark mode | Panel, permission window, settings, sight-limits read clearly in both modes. |
| M2 | Reduce Motion on | Face never animates; answering/indexing still show a still state change. |
| M3 | Reduce Motion off | Face moves only while indexing or answering; motion small and slow. |
| M4 | Paused/no grant | Face dim/still; panel gives one plain line and one clear action. |
| M5 | No record | Answer shows no-record line and a clear next action; no error badge. |
| M6 | Error/unavailable | Plain message + one clear action; face shows still error badge only for real error state. |
| M7 | Sound | No sound at state changes; no unexpected sound on open/close/index/answer. |
| M8 | Permission first run | First-run window appears with clear choice; no watcher before choice (S4 behavior preserved). |

## 8) Risks and controls

| Risk | Control |
|---|---|
| Motion becomes distracting | Only indexing/answering; small amplitude; slow frame rate; stop timer immediately on state exit; Reduce Motion => still. |
| Face state lies (e.g. shows indexing forever) | State comes from real signals; precedence resolver tested; indexing signal clears when queue drains. |
| Dark mode contrast bugs from vibrancy | Semantic colors/materials only; manual light/dark pass; avoid custom alpha text colors. |
| Sound creeps in via system API | No-sound static guard test + code review. |
| Snapshot work gets smuggled into polish | Explicitly out of scope; own card before S11 with reason recorded here. |
| Polish breaks S4 permission flow | Keep S4 window/actions; only visual/copy normalization; rerun existing permission tests. |

## 9) Manager review pass (gstack)

| Check | Result | Note |
|---|---|---|
| Serves heart.lock "why" | Pass | Polish makes the local Mac-memory tool legible and calm: users can tell what Keeper is doing without noise. |
| Scope fits one card | Pass with one placed exception | All visual/state polish fits S10. The plan-v1 5-minute system snapshot is explicitly excluded and placed as its own card before S11 (not hidden in S10). |
| D-009/D-010 compliance | Pass | Every D-009 designed state is mapped to face+panel form; D-010 panel states/close rules preserved. |
| Risk called out | Pass | Motion distraction, false state, vibrancy contrast, sound creep, and snapshot-scope creep are named with controls. |
| User control / honesty | Pass | Paused/no-grant/error states remain plain; no fake "working" animation without real signal; no sound tricks. |
| Ship size | Pass with caution | Implement in small commits: state model, final art+motion, panel vibrancy/dark mode, empty-state actions/copy, tests. |

Manager decision: **go to engineer review, then build S10.**

## 10) Engineer review pass (gstack)

| Check | Result | Note |
|---|---|---|
| State model is testable | Pass | A pure `KeeperFaceState` resolver can be unit-tested without AppKit animation/timers. |
| Motion + Reduce Motion feasibility | Pass | `NSStatusBarButton` image swap on a main-thread timer is native; Reduce Motion check gates timer/animation. No private API. |
| Vibrancy feasibility | Pass | `NSVisualEffectView` behind SwiftUI content or SwiftUI Material keeps native look; borderless panel already clear/opaque=false. |
| No behavior regression risk | Pass | No watcher/index/chat/store logic changes required; only signals and presentation. Existing S1-S9 tests remain the guard. |
| Sound constraint enforceable | Pass | No sound APIs exist today; static guard prevents accidental additions. |
| Snapshot boundary | Pass | Snapshot needs new capture model/storage/scheduler and product decisions; correctly separated from S10. |
| Performance | Pass with caution | Preload frame images; timer only during active indexing/answering; stop on hide/state change. |

Engineer decision: **buildable after this plan; keep commits small and run full xcodebuild tests after each code commit.**
