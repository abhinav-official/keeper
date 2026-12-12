# S13 plan: Dock icon + menu bar + transparent floating message surface

| Field | Value |
|---|---|
| Card | S13 |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-001 (native Swift/SwiftUI/AppKit), D-005 (no cloud/telemetry), D-006 (FM default, no Ollama), D-008 (permission/picked folders/cannot-see), D-009 (face/states/motion/sound/empty states), D-012 as amended by f0ec662 (Siri/Eney form + dock+menu bar rule), D-013 (icon), S1 shell, S6/S7 chat engine + in-flight ownership, S10 polish, S12 Siri-form surfaces/state/history, Abhinav correction 12 Dec 2026 |
| Abhinav correction (verbatim) | "the app should be a dock icon app as well as a menu bar one, so the dock can work from the full view and the menu bar on launch stays there. And floating does not mean a chat box: it means a full native message box floating, transparent UI, with messages floating as well." |
| Inspiration | MacPaw Eney and Siri on macOS: a character at the bottom corner, message cards floating above it on soft material, no window chrome. |

## Goal

Make Keeper feel like a real Mac app and like the Siri/Eney form Abhinav asked for: Dock icon and menu bar owl both present on launch, Dock click opens the full history window, menu bar click opens the floating message surface, closing the full window leaves both standing. Replace the current bordered/boxed floating chat with a transparent, borderless floating message surface where messages float as separate cards on system material, the input is a floating pill, citation chips live inside the answer card, and the blue gradient accent carries the action. Prove the Settings window paints its content (or name the blank cause and fix). Capture screenshots of every surface after the build.

## Current state (facts from code)

| Area | Current value | S13 impact |
|---|---|---|
| Activation policy | `AppDelegate.applicationDidFinishLaunching` sets `NSApp.setActivationPolicy(.accessory)`. | This hides the Dock icon. S13 must switch to `.regular` so Dock icon stands on launch while menu bar item remains. |
| Menu bar | `StatusItemController` owns `NSStatusItem` with left click => toggle floating panel, right click => menu (Open Keeper Chat / Open Keeper Window / Settings / Quit). | Keep menu bar owl standing on launch. Left click opens floating surface (not the old boxed panel). Right click menu stays. |
| Floating surface | `PanelController` creates a borderless `NSPanel` but hosts one `ConversationView` with a visible header, banner area, divider-separated message list, footer, divider, and a normal input bar inside a single material-backed rounded container (`VisualEffectBackground` + `Color(nsColor: .windowBackgroundColor).opacity(0.72)`). It reads as a chat box/panel, not floating message cards. | Replace with a transparent borderless panel where the window background is clear; only the message cards, input pill, and minimal controls are material-backed floating elements. No single enclosing chat-box chrome. |
| Message rendering | `ConversationView.messageRow` renders keeper messages as one rounded rect on `controlBackgroundColor` and user messages as one rounded rect on accent tint, inside a shared scroll/list area. Citations are a separate VStack below the message row (outside the answer card). | Make each message its own floating card on system material (soft, translucent). Put citation chips inside the keeper answer card. Keep user/keeper distinction but both float. |
| Input | `ConversationView.inputBar` is a plain `HStack` text field + button pinned at the bottom of the shared panel with divider/footer above it. | Make the input a floating pill (rounded capsule/material) visually separate from messages, anchored near bottom of the floating surface. |
| Full window | `ConversationWindowController` shows a standard titled `NSWindow` with `ConversationWindowView` (sidebar + detail). `StatusItemController` menu and AppDelegate menu open it. | Dock click must open this full window. Closing it must not quit app and must not remove Dock icon or menu bar owl (`applicationShouldTerminateAfterLastWindowClosed` returns false / default for regular app; confirm). |
| Settings window | `SettingsWindowController` creates `NSWindow` and sets `window.contentView = NSHostingView(rootView: SettingsView(...))` but does not set hosting view frame or `autoresizingMask`. `ConversationWindowController` sets `hostingView.frame = ...`; `PermissionWindowController` does not. `SettingsView` uses a fixed `.frame(width: 680, height: 560)` inside a 720x600 window. | Name likely blank cause and fix (below). S13 build must prove the window paints. |
| State ownership | `AppDelegate` owns one `ConversationViewModel`, one `PanelController`, one `ConversationWindowController`, one `SettingsWindowController`. Panel and full window share the same view model. In-flight answer is view-model owned. | Preserve one shared state/engine. No duplicate view models. |
| D-012 rule 8 (amended) | "Keeper is a Dock app and a menu bar app at once..." | S13 implements this rule and the floating-surface clarification. |

## Scope (in)

- Switch app to regular activation policy so Dock icon is present at launch, while keeping the menu bar status item.
- Dock click opens/focuses the full history window (`ConversationWindowController`) without creating a second window.
- Menu bar owl click opens the floating message surface at bottom corner (Siri/Eney form); right-click menu remains.
- Closing the full window leaves Dock icon and menu bar owl standing; app keeps running.
- Floating surface redesign: transparent borderless panel, no enclosing chat-box chrome.
- Messages rendered as separate floating cards on soft system material (native vibrancy/material), with spacing between cards; no single message-list sheet look.
- Blue gradient accent (classic Facebook blue direction, existing product colour) carried on the send action / active accent; no new non-native control style.
- Input rendered as a floating pill (capsule/material) separated from message cards.
- Citation chips rendered inside the answer card (not a detached block below the card).
- Keep in-flight answer safe across hide/show/expand (existing S7/S12 invariant).
- Keep Escape and click-away close for the floating surface.
- Settings window paint diagnosis + fix in implementation; plan names likely cause and fix.
- After build: screenshots of every surface (floating messages, full window, Settings, Dock and menu bar) saved under `docs/design/shots/` and committed.
- Tests for activation-policy/window behavior where automatable; manual visual proof for look/shots.

## Scope (out)

- No new answer/retrieval/indexing/git/snapshot logic.
- No cloud sync, no telemetry, no account, no Ollama.
- No S9 entitlement/extension work and no claim of level C active.
- No new persistence schema unless a trivial UI-default key is needed (prefer UserDefaults key only).
- No changes to S6/S8 evidence/validator rules.
- No fake screenshots; if a screenshot cannot be captured in this environment, record that as a block with exact missing proof (but the plan requires screenshots after build).

## 1) Dock + menu bar lifecycle (D-012 rule 8)

### 1.1 Activation policy and standing presence

| Item | Plan |
|---|---|
| Activation policy | Change `NSApp.setActivationPolicy(.accessory)` to `.regular` in `AppDelegate.applicationDidFinishLaunching`. Keep `LSUIElement` out of the "hide dock" role (do not set `LSUIElement=true`; if present today, remove/override in target settings so Dock icon shows for a regular app). |
| Menu bar owl | Keep `StatusItemController` creation on launch. Menu bar owl stands regardless of Dock/full-window state. |
| Dock icon | Provided by app bundle icon (D-013 asset catalog) once activation policy is regular. No extra runtime code needed beyond correct bundle/icon setup. |
| First-run permission window | Still shows when first run not completed (existing flow). Regular activation policy is compatible. |
| Quit behavior | Keep explicit Quit from menu bar menu and app menu. Do **not** quit when last window closes. |

### 1.2 Click routing

| Input | Result |
|---|---|
| Menu bar left click | Toggle/show floating message surface (bottom corner). Existing `StatusItemController` action, but target is the redesigned floating surface. |
| Menu bar right click | Existing menu: Open Keeper Chat, Open Keeper Window, Settings…, Quit Keeper. |
| Dock icon click when no full window visible | Open/focus full history window. |
| Dock icon click when full window already visible | Bring full window to front/focus it (no duplicate). |
| Floating surface "Open full window" control | Open/focus full window and hide floating surface (existing S12 expand behavior), preserving shared in-flight state. |
| Cmd+, / Settings menu | Open Settings window. |

Implementation note (planned): implement `applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool` in `AppDelegate` to show/focus the full conversation window when Dock icon is clicked and there is no visible main window to reopen. Also ensure closing full window only orders it out/closes window object as today (`isReleasedWhenClosed = false` on full window) and does not terminate app.

### 1.3 Closing full window leaves both standing

Acceptance checks:
- Close full window via red close button / Cmd+W.
- Dock icon remains.
- Menu bar owl remains.
- Menu bar click still opens floating surface.
- Dock click reopens full window.
- In-flight answer (if any) is not lost.

## 2) Floating message surface (Eney/Siri form)

This is the main visual/interaction correction. "Floating" means the messages float; the surface is not a boxed chat panel.

### 2.1 Window/panel shell

| Item | Plan |
|---|---|
| Type | Borderless `NSPanel` (or equivalent) kept above normal windows, `isFloatingPanel=true`, `level=.floating`, `isOpaque=false`, `backgroundColor=.clear`, `hasShadow=false` (shadow comes from cards/pill themselves; avoid one giant panel shadow that reads as a box). |
| Chrome | No title bar, no divider stack, no enclosing opaque/material panel behind the whole content. The panel's content view background is clear. |
| Position | Bottom corner of active/menu-bar screen, inset from visible frame (same S12 rule; keep clamped). |
| Size | Resizable within min/max; persists size key (reuse `keeper.floating.frame` / migrate default only if needed). |
| Motion/accessibility | No new decorative animation. Existing owl motion rules remain unchanged. Respect Reduce Motion; do not add parallax/bouncy card animation. |
| Close | Escape closes (`cancelOperation`) and click-away resign-key closes (existing). Hide only; no state loss. |

### 2.2 Layout (floating composition)

The floating surface is composed as vertically stacked floating elements over clear background:

```
[optional tiny top control row: expand / close affordance, visually light]

   [Keeper answer card - floating material]
   [User question card - floating material]
   [Keeper answer card - floating material, contains citation chips]

                 [floating input pill]
                 [tiny status hint / error line only when needed]
```

Rules:
- No full-width solid header bar.
- No footer divider block.
- No single backdrop behind all rows except the transparent panel itself.
- Spacing between cards lets desktop/background show through around them (Siri/Eney feel).
- Scroll area is transparent; cards float within it.

### 2.3 Message cards

| Item | Plan |
|---|---|
| Keeper answer card | Separate rounded-rect card per keeper message. Soft system material (e.g. `NSVisualEffectView` material via SwiftUI background / `.ultraThinMaterial` or `.thinMaterial` used natively as appropriate for macOS target) with subtle border/stroke only if needed for contrast. Text inside card. |
| User card | Separate floating card per user message, aligned trailing or visually distinct. Uses blue gradient accent tint/material treatment consistent with product colour; remains readable in light/dark mode. |
| Card separation | Each message is its own card view with vertical spacing; no grouped transcript sheet. |
| Citations | Citation chips render **inside the answer card**, below the answer text, as small native chips/buttons. Tooltip/accessibility label/path-open behavior unchanged. |
| Empty state | When no messages, show one floating hint card (or one plain line + one clear action) — not a big empty box. |
| Answering state | "Finding an answer..." appears as its own floating keeper card / status card, not a row inside a boxed panel. |
| Errors/no-record | Existing plain-language states remain; rendered as floating cards with the same no-state-loss rules. |

### 2.4 Input pill

| Item | Plan |
|---|---|
| Shape | Floating capsule/pill with system material background, subtle shadow/border for legibility, separate from cards. |
| Contents | Text field + send button. Send button uses blue gradient accent when enabled; disabled state is neutral/secondary. |
| Placement | Bottom of floating surface, centered/leading within floating layout with inset; does not sit inside a full-width footer bar. |
| Keyboard | Return submits (existing). Escape closes surface (existing). Focus behavior preserved (`Ask a question` action focuses field). |

### 2.5 Blue gradient accent

- Use the existing product blue gradient direction (classic Facebook blue family, per D-012/D-013) for send action and small active accents.
- Apply as native SwiftUI gradient/tint where appropriate (no custom non-native controls).
- Do not repaint every surface; keep native materials/labels primary. Accent carries action/identity, not full backgrounds.
- Verify contrast in light and dark mode.

## 3) Full window behavior

No major redesign required beyond S13 lifecycle rules and visual consistency.

- Keep `NavigationSplitView` sidebar + chat detail (S12).
- Dock click opens it (`applicationShouldHandleReopen` / Dock reopen path).
- Menu item "Open Keeper Window" opens it.
- Closing window leaves app running (regular activation policy + no terminate-on-last-window-close).
- Window may be reopened repeatedly; same controller instance reused (existing pattern).
- Full window keeps standard window chrome (title/toolbar/sidebar) — it is the "full native" window, not the transparent floating surface.

## 4) Settings window paints its content (diagnosis + fix)

The plan must prove the Settings window paints its content, or name the blank cause and the fix.

### 4.1 Evidence / likely cause

Observed code facts:
- `SettingsWindowController` creates `NSHostingView(rootView: SettingsView(...))` and assigns `window.contentView = hosting` but **does not** set `hosting.frame` and does **not** set `hosting.autoresizingMask`. 
- `ConversationWindowController` (which paints) sets `hostingView.frame = NSRect(origin: .zero, size: Self.defaultSize)` before assigning content view.
- `PermissionWindowController` also omits frame/autoresizing mask but has historically been shown; this makes the Settings blankness plausible but not proven from code alone.
- `SettingsView` applies a fixed `.frame(width: 680, height: 560)` and uses `TabView`; if the hosting view's initial/layout frame is wrong, SwiftUI can layout into a zero/incorrect host and appear blank.
- The window is non-resizable (`styleMask` has no `.resizable`) which makes a wrong initial hosting frame more visible.

Likely blank cause (named): `SettingsWindowController` uses an `NSHostingView` as `contentView` without an explicit frame/autoresizing mask (and without `NSHostingController` sizing), so the SwiftUI root can be laid out at an incorrect/zero host size; the fixed inner SwiftUI frame does not guarantee the AppKit hosting view paints.

### 4.2 Fix (to implement in S13 build)

Apply the smallest safe hosting fix:
1. Prefer `window.contentViewController = NSHostingController(rootView: root)` for Settings (and align Permission/Conversation controllers only if needed). `NSHostingController` gives correct SwiftUI-AppKit sizing.
2. If keeping `NSHostingView`, set `hosting.frame = window.contentRectForFrameRect(window.frame)`/content bounds appropriately and `hosting.autoresizingMask = [.width, .height]`.
3. Remove or relax fixed `.frame(width:680,height:560)` on `SettingsView`; use `.frame(minWidth:idealWidth:minHeight:idealHeight:)` and let the window/content controller size.
4. Keep `window.setFrameAutosaveName` and a sensible default content size.
5. Add a manual smoke proof step: open Settings from menu bar and from Cmd+, confirm all four tabs render content (Permission, Folders, Privacy, Answering) in light and dark mode.

### 4.3 Proof required

S13 build proof must include one of:
- screenshots showing Settings window content visible (all tabs or at least the visible tab plus note), **or**
- if still blank in a real run, the build is not done; the cause/fix must be updated with evidence. The plan does not accept "probably fixed" without a paint proof.

## 5) Screenshots after build (required)

After the S13 build, capture and commit screenshots under `docs/design/shots/`:

| Shot | File name (planned) | Must show |
|---|---|---|
| Floating messages | `docs/design/shots/s13-floating-messages.png` | Transparent floating surface, separate floating message cards, input pill, citation chips inside answer card, no enclosing chat box chrome |
| Full window | `docs/design/shots/s13-full-window.png` | Full history+chat window with sidebar and conversation detail |
| Settings | `docs/design/shots/s13-settings.png` | Settings window with visible painted content (not blank) |
| Dock and menu bar | `docs/design/shots/s13-dock-menubar.png` | Dock icon present and menu bar owl present while app runs |

Rules:
- Save under `docs/design/shots/` (create directory if missing).
- Commit the screenshots in the S13 build/proof commit(s) as appropriate.
- Do not fake or reuse unrelated old screenshots.
- If capture tooling cannot show the Dock and menu bar in one shot, take the clearest available evidence (separate shots allowed) but name them clearly under `docs/design/shots/` and report exactly what each shows.

## 6) Tests / proof

### 6.1 Automated (XCTest)

Add/adjust tests where practical:
- activation/open behavior: Dock reopen handler opens full window when no visible window (unit-testable via small seam/protocol around window controller).
- full window close does not terminate app / controllers remain available (app delegate logic seam).
- floating panel configuration: borderless, clear/opaque false, no shadow (or shadow policy as chosen), floating level, hides on resign key/Escape behavior unchanged.
- shared view model: floating and full window use same `ConversationViewModel` instance (existing S12SurfaceTests pattern / app composition test seam).
- citation chips remain inside answer card model/view data path (snapshot-style/view-model test where possible; visual placement proven by screenshot).
- Settings window controller creates a hosting controller/content view with non-zero frame/content (smoke/unit seam).

Run (S5 route compatible):
- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/opencode/keeper-dd CODE_SIGNING_ALLOWED=NO build-for-testing` BUILD SUCCEEDED
- `xcrun xctest /tmp/opencode/keeper-dd/Build/Products/Debug/Keeper.app/Contents/PlugIns/KeeperTests.xctest` (with existing dylib symlink workaround if needed) => 0 failed

### 6.2 Manual smoke / visual proof

- Launch app: Dock icon visible; menu bar owl visible.
- Click Dock icon: full window opens.
- Close full window: Dock icon still visible; menu bar owl still visible.
- Click menu bar owl: floating surface appears at bottom corner.
- Floating surface shows transparent background (desktop visible around cards), separate floating message cards, floating input pill, no enclosing chat box.
- Ask a question / use an existing answered conversation: citation chips appear inside the answer card.
- Escape closes floating surface; click-away closes floating surface; in-flight answer not lost.
- Expand floating surface to full window works; shared conversation state preserved.
- Open Settings via menu and Cmd+,: window paints content (all tabs clickable).
- Dark mode and Reduce Motion sanity pass (no new motion; materials readable).
- Save screenshots to `docs/design/shots/` and commit.

## 7) Risks and guards

| Risk | Guard |
|---|---|
| Regular activation policy changes app feel/menus unexpectedly | Keep menu bar item; add standard app menu with Settings/Quit; test Dock+menu both present. |
| Dock click opens duplicate windows | Reuse existing window controllers; `show()` focuses existing window; reopen handler checks visible windows. |
| Closing full window quits app | Confirm `applicationShouldTerminateAfterLastWindowClosed` is false; test manually. |
| Transparent panel becomes unreadable over busy desktops | Use system materials/vibrancy for cards and input pill; keep legible text colors; verify light/dark. |
| "No window chrome" interpreted as no usable affordance | Keep minimal controls (expand/close/focus) but visually light; input pill remains clear. |
| Citation chips inside card crowd layout | Use compact chips/wrapping inside card padding; preserve tooltip and path safety. |
| Settings still blank | Named cause + `NSHostingController`/autoresizing fix; do not mark build done without visible-content proof. |
| Screenshot capture misses Dock/menu bar | Use explicit shot names; record exact evidence limits if environment blocks a combined shot. |

## 8) File touch map (expected)

| File | Planned change |
|---|---|
| `app/Keeper/AppDelegate.swift` | Activation policy `.regular`; Dock reopen handler; keep both controllers standing; no terminate on last window closed. |
| `app/Keeper/StatusItemController.swift` | Keep menu bar owl; left click opens redesigned floating surface; menu labels/commands remain clear. |
| `app/Keeper/PanelController.swift` | Transparent clear panel configuration; no box shadow/chrome; bottom-corner positioning unchanged in principle; keep hide/show/escape behavior. |
| `app/Keeper/ConversationView.swift` | Split floating layout into transparent composition: floating message cards, input pill, in-card citations, minimal controls; preserve full mode for window. |
| `app/Keeper/ConversationWindowController.swift` | Ensure reopen/focus behavior is clean for Dock click; keep standard window. |
| `app/Keeper/SettingsWindowController.swift` | Fix hosting (`NSHostingController` or frame/autoresizing mask) so content paints. |
| `app/Keeper/SettingsView.swift` | Remove rigid fixed frame if needed; use min/ideal sizing compatible with hosting controller. |
| `app/Keeper/Assets.xcassets/*` (only if needed) | No icon redesign; only if activation/Dock needs asset catalog setting adjustment (not expected). |
| `app/KeeperTests/*` | Add/adjust S13 surface/lifecycle tests. |
| `docs/design/shots/s13-*.png` | Required post-build screenshots. |
| `docs/BOARD.md` | Move S13 to Done only after build+proof; no commit hash written in advance. |

## gstack manager review

| Check | Verdict | Notes |
|---|---|---|
| User correction captured exactly | Pass | Plan quotes Abhinav's correction and makes it the goal. |
| Dock + menu bar both standing | Pass | Explicit activation-policy change, reopen handler, and close-does-not-quit acceptance checks. |
| Floating means floating messages, not chat box | Pass | Transparent clear panel, no enclosing chrome, separate message cards, floating input pill. |
| No scope creep into engine/retrieval | Pass | No S5-S8/S10b logic changes; UI/lifecycle only. |
| Evidence required | Pass | Automated tests + manual smoke + four screenshot artifacts named. |
| Risk of fake completion | Pass | Settings paint requires visible proof; screenshots required after build; no S9 claim. |
| Smallest viable change | Pass | Reuse existing controllers/view model/stores; change presentation and app lifecycle only. |

Manager decision: **Approve plan**. Build S13 as a presentation/lifecycle correction on top of S12, not a rewrite.

## gstack engineer review

| Check | Verdict | Notes |
|---|---|---|
| Activation policy root cause is real | Pass | `AppDelegate` currently forces `.accessory`, which suppresses Dock icon. Switching to `.regular` is the correct fix. |
| Dock reopen path is concrete | Pass | Implement `applicationShouldHandleReopen` to open/focus full window; reuse existing `ConversationWindowController`. |
| No duplicate state | Pass | Keep one `ConversationViewModel` owned by AppDelegate and passed to both surfaces. |
| Floating panel transparency is feasible in AppKit | Pass | Existing `NSPanel` is already borderless/non-opaque/clear; main work is removing the single material-backed container and making cards/pill the only materials. |
| Citation placement change is local | Pass | Move citation chips into the keeper card view; keep `Citation` model and open behavior unchanged. |
| Settings blank cause is plausible and fix is low-risk | Pass | Missing hosting frame/autoresizing (and better `NSHostingController`) explains blank/zero-layout symptom; fix is isolated. |
| Test seam exists | Pass | Controllers/models already unit-tested; add small seams for reopen/hosting configuration where needed. |
| Screenshot requirement is explicit | Pass | Four named files under `docs/design/shots/` after build. |

Engineer decision: **Approve plan with implementation caution**. Caution: do not solve "transparent" by making text unreadable; use native materials on cards/pill only, keep clear panel background, and verify light/dark mode.

## Acceptance

S13 is done only when:
- Dock icon and menu bar owl both stand on launch.
- Dock click opens the full history window; menu bar click opens the floating message surface.
- Closing the full window leaves Dock icon and menu bar owl standing.
- The floating surface is transparent with floating message cards and a floating input pill (no chat box chrome), and citation chips are inside the answer card.
- Settings window paints visible content (or the issue is found and fixed with proof; no unresolved blank window).
- Build/tests pass with proof recorded.
- Screenshots for floating messages, full window, Settings, and Dock+menu bar are saved under `docs/design/shots/` and committed.
- Board updated in the same commit as the work with proof (no commit hash written before it exists).
