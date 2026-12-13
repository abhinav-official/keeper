# S17: Window model (full and mini)

Status: Proposed, then reviewed in-session (manager + engineer passes).  
Rests on: S16 (review), D-012, S16-S19-beta-plan.md.  
Scope source: Abhinav instruction 13 Dec 2026.

## Goal

One Keeper surface with two forms: **full** (conversation history + chat window) and **mini** (floating Siri/Eney message surface). Switch both ways. State stays in one shared `ConversationViewModel`. Mini is transparent but owns its clicks (no tap-through). Owl character sits beside floating messages (Eney form). Dock icon and menu bar owl both stand. Native components only. No S9 claim; level B plain.

## Diagnosis (from S16-S19 plan)

- Clicks pass through mini window: borderless transparent panel lets hits fall through transparent pixels.
- Switch both ways missing: floating -> full exists (expand); full -> mini missing.
- Eney look missing: no owl character beside floating messages.

## Design

### 1. One state, two forms
- Keep one `ConversationViewModel` owned by `PanelController` and passed into both surfaces (already true).
- **Mini** = existing `KeeperPanel` (borderless, transparent, floating, bottom-right) hosting `ConversationView(mode: .floating)`.
- **Full** = existing `ConversationWindowController` hosting `ConversationWindowView` / `ConversationView(mode: .full)`.
- No duplicated conversation state. No new store.

### 2. Switch both ways
- **Mini -> Full** (existing): expand button posts `keeperExpandRequested`; `AppDelegate` shows full window and hides mini.
- **Full -> Mini** (new): add a "Show Mini" control in the full window toolbar/menu area that hides full window and shows mini panel at the bottom corner. Same state, no reset. 
- Add `PanelController.showMini()` (positions + shows panel) and wire `ConversationWindowController` callback `onShowMini`.
- The mini panel is positioned at bottom-right of the active screen (existing behavior).

### 3. Mini owns clicks (no tap-through)
- Root cause: transparent borderless NSPanel + SwiftUI clear background means hit-testing can fall through.
- Fix: use a `HitOwningHostingView<Content>` (NSHostingView subclass) as the panel content view. Override `hitTest(_:)` to return `super.hitTest(point) ?? self` when the point is inside bounds, so the panel owns every click in its frame. Override `acceptsFirstMouse` to return true.
- Keep `isOpaque = false`, `backgroundColor = .clear` for visual transparency. The view owns hits, not visual opacity.
- Do not add a visible backing card behind the whole surface; the floating message cards/input pill remain the visible elements (D-012 rule 1).

### 4. Owl beside floating messages (Eney form)
- In `ConversationView.floatingBody`, render a horizontal layout: owl character on the leading side, message stack + input on the trailing side.
- Use existing `Image("OwlFace")` asset (native image) at a small character size (48x48), aligned to top/leading of the message area. Falls back to the drawn menu-bar eyes only if asset missing (defensive; asset exists).
- Owl is decorative (`accessibilityHidden(true)`) because the window already announces Keeper.
- Blue gradient remains on the user send bubble / accent (existing `keeperBlueGradient`); no new color system (S18 owns theme tokens).

### 5. Dock + menu bar both stand
- Already satisfied: `NSApp.setActivationPolicy(.regular)` in `AppDelegate`; `StatusItemController` owns menu bar owl; `applicationShouldTerminateAfterLastWindowClosed` returns false.
- S17 does not change activation policy or status item behavior. Verify by test/smoke.

### 6. Constraints
- Native components only (AppKit + SwiftUI). No custom window chrome library.
- No S9 claim. Level B remains plain.
- No new telemetry, no new store migration, no answer-logic changes.
- Repo root stays clean (README.md, heart.lock, .gitignore only).

## Files expected to change

- `app/Keeper/PanelController.swift` — hit-owning hosting view; `showMini()` helper.
- `app/Keeper/ConversationView.swift` — owl beside floating messages; mini layout; optional compact/full switch affordance hook.
- `app/Keeper/ConversationWindowController.swift` / `ConversationWindowView.swift` — "Show mini" action back to floating form.
- `app/Keeper/AppDelegate.swift` — wire full->mini callback.
- `app/KeeperTests/S1AppShellTests.swift` (or new S17 tests) — cover hit-owning view, switch callbacks/state retention, no tap-through contract where unit-testable.
- `docs/BOARD.md` — move S17 Doing -> Review with proof.
- `docs/plans/S17-window-model-plan.md` — this plan.

## Manager review pass

Checklist:
- [x] Scope matches Abhinav instruction exactly: full/mini switch both ways, state kept, mini owns clicks, owl beside floating messages, Dock+menu bar both stand, native only, no S9 claim, level B plain.
- [x] No scope creep into S18 (theme tokens/polish across every surface) or S19 (release/PH). Blue gradient use is limited to existing accent/send and is not a new theme system.
- [x] D-012 respected: shared state, floating surface transparent/cards/input pill, Escape/click-away closes mini without losing in-flight question, settings remain native window.
- [x] Proof plan is concrete: build, full suite count, Release install + codesign + one app only, real screenshots of full/mini/switch.
- [x] Board move happens in same commit as work.

Risks accepted:
- "One window, two forms" is implemented as two native window objects sharing one state/controller model; this preserves state perfectly and keeps native behavior. The user-visible behavior is one Keeper with two forms and two-way switch.
- Screenshot capture is environment-dependent; we will capture real running-app screenshots and record exact files.

## Engineer review pass

Checklist:
- [x] Click-through fix is in the AppKit hosting layer (`hitTest`), not by faking opaque pixels.
- [x] Shared `ConversationViewModel` remains the single conversation state; no new source of truth.
- [x] Full->mini switch only changes window visibility/position; it must not clear draft/messages/in-flight task.
- [x] Escape/click-away behavior for mini remains (NSPanel resign-key/escape handlers unchanged).
- [x] No watcher/store/index/chat behavior changes. No schema migration.
- [x] New tests must be deterministic (no timing flake, no real network/model dependency).
- [x] Release install uses existing `scripts/install-to-applications.sh`; verify codesign and single app path.

Test plan:
- Unit: `HitOwningHostingView.hitTest` returns self for in-bounds transparent point when no subview claims it (proves no tap-through ownership).
- Unit: switching callbacks wire (expand requests full, show-mini requests panel show) without mutating view-model messages.
- Unit: panel controller `showPanel`/`hidePanel` state does not touch view model; view model keeps in-flight/messages.
- Regression: existing S1/S7/S12/S13 tests still pass.
- Manual/proof: build, full suite, Release install/codesign, real screenshots full/mini/switch.

## Out of scope

- S18 theme tokens, fixed glass sidebar changes, popup/button polish across every surface.
- S11 manual check.
- S19 release/PH.
- S9 entitlement/signing/notarization.
