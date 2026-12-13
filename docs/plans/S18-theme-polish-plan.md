# S18: Theme and polish

Status: Planned, manager-reviewed, engineer-reviewed (in-session), then built in same session.  
Rests on: S17 (Done), S16-S19-beta-plan.md, D-012, D-013.  
Scope source: Abhinav instruction 13 Dec 2026.

## Goal

Apply theme and polish through the whole Keeper app so it reads as one native Mac product, not grey. No behaviour change to chat, watcher, index, or window model.

## Scope (in)

- Theme tokens from the locked product colour (classic Facebook blue in a gradient, D-012 rule 6 / D-013 rule 4).
- Fixed glass sidebar in Settings, no collapse button, no top bar.
- Header clip fixed (full conversation window).
- Native buttons and menus only, native components only.
- Dark mode and Reduce Motion stay correct.
- Real screenshots of every themed surface under `docs/design/shots/s18/`.
- Board move to Review with proof in the same commit.

## Scope (out)

- No behaviour change to chat, watcher, index, or window model.
- No S11 manual check.
- No S19 release / Product Hunt.
- No S9 entitlement claim. Keeper stays level B and states that plainly.
- No new store migration, no new network, no new telemetry.

## Design

### 1. Theme tokens (`KeeperTheme`)
- Add `app/Keeper/KeeperTheme.swift` with centralized tokens:
  - `accent` = classic Facebook blue (brand).
  - `gradient` = blue gradient (top-leading to bottom-trailing) used for send action and brand accents (matches existing values, now named once).
  - `surface` helpers only where needed; prefer system materials/colors.
- Use `KeeperTheme.gradient` for the floating send button and floating user message bubble (existing behavior, now tokenized).
- Apply `.tint(KeeperTheme.accent)` to the Settings root, full window root, and floating panel root so native controls (toggles, pickers, buttons, selection, focus rings where system applies) carry the product color.
- Keep system materials (`.regularMaterial`, `.underWindowBackground`, `NSColor.windowBackgroundColor/controlBackgroundColor`) for surfaces; no custom painted grey chrome.

### 2. Settings: fixed glass sidebar, no collapse button, no top bar
- Keep `NavigationSplitView` + `List(.sidebar)` + `Form(.grouped)` (native, D-012/S14).
- Hide sidebar collapse toggle with `.toolbar(removing: .sidebarToggle)` (macOS 14, deployment target).
- Make window integrate titlebar into the sidebar (Mac Settings form): `window.titlebarAppearsTransparent = true`, `window.titleVisibility = .hidden`, `window.styleMask` includes `.fullSizeContentView`, `window.toolbarStyle = .unified`, transparent background allowed by system window. This removes the separate top bar and gives the glass sidebar/full-height feel.
- Keep window closable/miniaturizable/resizable; keep frame autosave.
- No custom sidebar drawing; system sidebar material provides the glass/vibrancy.

### 3. Full window header clip fixed
- Conversation window uses `NavigationSplitView` with sidebar + detail toolbars; the title can clip when duplicated.
- Fix by setting `window.toolbarStyle = .unified` and `window.titleVisibility = .hidden` only where safe; keep the window title "Keeper" at AppKit level for accessibility/menu identity but avoid double visible title clipping in the SwiftUI toolbar.
- Use one navigation title source: apply `.navigationTitle(...)` at the detail container and remove conflicting duplicate title treatment; ensure toolbar items have room (primaryAction group only).
- Keep sidebar "New conversation" toolbar action native.

### 4. Native buttons and menus only
- Audit touched surfaces: Buttons use `.buttonStyle(.borderedProminent/.bordered/.link/.plain/.borderless)` as appropriate, no custom button shapes except the existing floating message cards/input pill which are content surfaces (D-012 allows message cards / floating pill).
- Picker remains native (`.radioGroup` in grouped form).
- Menus remain native (`Menu`/context menu/status item menu).
- No custom toggle/slider/control replacements.

### 5. Dark mode and Reduce Motion
- No hard-coded light-only colors. Brand blue is used as accent/gradient; text uses `.primary/.secondary` and system fills/materials.
- Existing `OwlFace` already respects Reduce Motion (`accessibilityDisplayShouldReduceMotion`); no change.
- No new animation added. Existing S10 motion remains gated by Reduce Motion.

## Files expected to change

- `app/Keeper/KeeperTheme.swift` (new) — color/gradient tokens.
- `app/Keeper/SettingsView.swift` — tint, remove sidebar toggle, glass-sidebar friendly layout.
- `app/Keeper/SettingsWindowController.swift` — titlebar/full-size content style for glass sidebar/no top bar.
- `app/Keeper/ConversationWindowView.swift` — tint, header clip fix.
- `app/Keeper/ConversationWindowController.swift` — window toolbar/title style for header clip fix.
- `app/Keeper/ConversationView.swift` — use theme tokens; keep native controls.
- `app/Keeper/PanelController.swift` — tint root hosting view if needed.
- `app/Keeper/AppDelegate.swift` — no behavior change; only if tint wiring is required.
- `app/KeeperTests/S1AppShellTests.swift` or small S18 test — token sanity / no-regression compile-level checks where useful.
- `docs/BOARD.md` — S18 to Review with proof.
- `docs/plans/S18-theme-polish-plan.md` — this plan.

## Proof plan

- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/opencode/keeper-dd2 CODE_SIGNING_ALLOWED=NO build-for-testing` => BUILD SUCCEEDED.
- Full suite via S5 xcrun route (`Keeper.debug.dylib` symlinked into xctest bundle `Contents/Frameworks`) => report exact count.
- Install Release to `/Applications/Keeper.app` via `scripts/install-to-applications.sh`; `codesign --verify --deep --strict --verbose=2` valid; one app only.
- Real screenshots of every themed surface under `docs/design/shots/s18/` (settings, full window, floating mini, dark mode surface(s)).
- Board card moved in same commit with proof (build result, test count, screenshot paths).

## Manager review pass

Checklist:
- [x] Scope matches Abhinav instruction exactly: theme tokens from locked product blue gradient, fixed glass sidebar in Settings, no collapse button, no top bar, header clip fixed, native buttons/menus only, native components only, dark mode and Reduce Motion stay correct, no behaviour change to chat/watcher/index/window model.
- [x] No scope creep into S11 (manual check) or S19 (release/PH). No S9 claim.
- [x] D-012 respected (native controls, system materials/vibrancy, SF, HIG, blue gradient from classic Facebook blue, settings window form). D-013 respected (product colour matches icon blue gradient / accent).
- [x] Proof bar matches the instruction (build-for-testing, full suite count via S5 route, release install+codesign+one app, real screenshots under docs/design/shots/s18/, board move same commit).
- [x] Repo root stays clean (only README.md, heart.lock, .gitignore at root).

Risks accepted:
- "Glass sidebar / no top bar" is implemented with native AppKit/SwiftUI window style APIs; appearance depends on macOS version but uses standard system behavior (macOS 14 target).
- "Header clip fixed" targets the known NavigationSplitView title/toolbar clip; screenshot proof will confirm.

## Engineer review pass

Checklist:
- [x] Theme tokens are centralized; no behavior logic changed.
- [x] Sidebar toggle removal uses SwiftUI toolbar API (`.toolbar(removing: .sidebarToggle)`) available on macOS 14.
- [x] Settings window uses native titlebar/full-size-content configuration; no custom chrome.
- [x] No store/schema/migration changes. No watcher/index/chat code path changes.
- [x] No new animation; Reduce Motion behavior unchanged (OwlFace already gated).
- [x] Dark mode safe: system colors/materials for surfaces, brand accent used as tint/gradient only.
- [x] Tests: full suite run by S5 xcrun route after build-for-testing; no new flaky test.

Test plan:
- Build-for-testing succeeds.
- Existing tests pass unchanged (no behavior change).
- Add/adjust no test unless needed; prefer zero behavior delta.
- Manual/proof: install release, capture real screenshots of themed surfaces (settings light/dark, full window, mini floating) under `docs/design/shots/s18/`.
