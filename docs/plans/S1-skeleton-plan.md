# S1 plan: app skeleton

| Field | Value |
|---|---|
| Card | S1 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-002, D-009, D-010, plan v1 |

## Goal

Ship the smallest native shell that proves the Keeper shape: a menu bar owl, a floating panel, and no main window. S1 holds no watcher, no store, no chat brain, and no permission flow.

## Scope (in)

- Native macOS menu bar app in Swift, SwiftUI and AppKit. No web view.
- One owl face item in the menu bar, still at rest (static template asset).
- Click on the face toggles one native floating `NSPanel`, positioned under the menu bar item.
- Panel is resizable. The app keeps the last panel size.
- Panel content: one conversation view with an empty message area above and a question field at the bottom.
- Panel closes on Escape or click away. No answer in flight in S1 (no chat), so close is immediate.
- App has no main window and no Dock window. Accessory activation policy only.
- Command-line build and tests via `xcodebuild`.

## Scope (out)

- No watcher, FSEvents, snapshots, git read (S2, S3, S8).
- No SQLite store, embeddings, or LLM (S3, S5, S6).
- No permission ask / Full Disk Access UI (S4).
- No real chat answers or citation chips (S6, S7). The question field accepts text but submits to an empty local echo/state placeholder only if needed for the view to work; no model call.
- No motion, sound, dark-mode polish pass, or final owl art (S10, D-009 limit: face art needs design work). S1 uses a simple still placeholder asset named `OwlFace`.
- No notarization, signing for release, or DMG.

## Layout

Root stays clean: only `README.md`, `heart.lock`, `.gitignore` at root (plus existing `docs/` and `.git/`). All app code lives under `app/`.

```
app/
  Keeper.xcodeproj/                 # Xcode project (shared scheme committed)
    project.pbxproj
    xcshareddata/
      xcschemes/
        Keeper.xcscheme
  Keeper/                           # app target
    KeeperApp.swift                 # @main SwiftUI App entry; installs AppDelegate; no WindowGroup
    AppDelegate.swift               # NSApplicationDelegate; sets .accessory; creates controllers
    StatusItemController.swift      # NSStatusItem + button; owns owl image; toggles panel
    PanelController.swift           # NSPanel create/show/hide/position; size persistence; close rules
    ConversationView.swift          # SwiftUI panel content: empty state, message list area, question field
    ConversationViewModel.swift     # small observable state: draft question, messages (empty in S1)
    OwlFace.swift                   # loads the still menu bar owl image from Assets
    Assets.xcassets/
      Contents.json
      AccentColor.colorset/
        Contents.json
      AppIcon.appiconset/
        Contents.json
      OwlFace.imageset/             # still template owl placeholder (1x/2x)
        Contents.json
        owl-face.png
        owl-face@2x.png
    Info.plist                      # LSUIElement=YES; app metadata
    Keeper.entitlements             # minimal entitlements (app sandbox off for S1 skeleton unless needed)
  KeeperTests/                      # unit test target
    PanelControllerTests.swift      # panel shape, level/behavior, size persistence, close behavior
    ConversationViewModelTests.swift # empty initial state, draft/question handling
```

Notes:
- No `Main.storyboard`, no `WindowGroup`, no SwiftUI `MenuBarExtra` (D-010 requires a resizable `NSPanel`, not a popover).
- `KeeperApp.swift` uses `@NSApplicationDelegateAdaptor(AppDelegate.self)` and a `Settings { EmptyView() }` scene so SwiftUI lifecycle runs without opening a window.
- `LSUIElement=YES` in `Info.plist` keeps the app out of the Dock and prevents a default window.
- The Xcode project uses file-system-synchronized groups only if stable for the chosen Xcode version; otherwise explicit file references in `project.pbxproj`. The plan default is explicit references for predictable diffs.

## Swift files to create

| File | Responsibility |
|---|---|
| `app/Keeper/KeeperApp.swift` | App entry point. Adapts `AppDelegate`. Declares no visible window scene. |
| `app/Keeper/AppDelegate.swift` | Sets `NSApp.setActivationPolicy(.accessory)`. Wires `StatusItemController` and `PanelController` on launch. |
| `app/Keeper/StatusItemController.swift` | Creates `NSStatusItem` with variable length. Sets the still owl image and accessibility label. Handles click to toggle panel. |
| `app/Keeper/PanelController.swift` | Builds an `NSPanel` (titled off, resizable, nonactivating-panel style as needed, floating level chosen so it sits above normal windows but behaves as a panel). Hosts `ConversationView` via `NSHostingView`. Positions panel under the status item button. Shows/hides. Closes on Escape and on resign-key/click-away. Saves/restores panel frame size with `UserDefaults` key `keeper.panel.frame`. |
| `app/Keeper/ConversationView.swift` | SwiftUI layout: header/title area minimal, scrollable/stack message area showing the D-009/D-010 empty-state line ("Ask about a file, a change, or a day." / one clear action is the question field itself), and a bottom question `TextField` with submit. No web view. |
| `app/Keeper/ConversationViewModel.swift` | `ObservableObject`/`@Observable` state: `draft: String`, `messages: [ConversationMessage]` (empty). Submit appends a local placeholder user message only for visible S1 feedback, or clears draft; no network/model. |
| `app/Keeper/OwlFace.swift` | Returns an `NSImage` named `OwlFace` from the asset catalog, configured as a template image for the menu bar. |
| `app/Keeper/Assets.xcassets/*` | Asset catalog with `OwlFace` still image and minimal app icon placeholders. |
| `app/Keeper/Info.plist` | `LSUIElement` true, bundle identifiers, minimum system version. |
| `app/Keeper/Keeper.entitlements` | Minimal entitlements file, empty of special capabilities in S1. |
| `app/KeeperTests/PanelControllerTests.swift` | Unit tests for panel configuration and size persistence. |
| `app/KeeperTests/ConversationViewModelTests.swift` | Unit tests for initial state and draft submit behavior. |

## Build from the command line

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

Launch the built app (manual smoke):

```sh
open "$(xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' -showBuildSettings CODE_SIGNING_ALLOWED=NO 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR = /{p=$2} / FULL_PRODUCT_NAME = /{n=$2} END{print p\"/\"n}')"
```

Expected manual smoke result: no Dock window, one owl face appears in the menu bar, click opens the floating panel under it, panel shows an empty conversation view and a question field, panel can be resized, Escape closes it, click away closes it.

## Tests to write

| Test | What it proves |
|---|---|
| `PanelControllerTests.testPanelIsResizableFloatingPanel` | Controller creates an `NSPanel` (not `NSWindow`), with `.resizable` in style mask and floating panel behavior. |
| `PanelControllerTests.testPanelHasNoMainWindowChrome` | Panel is borderless/titled as designed for the floating surface (no standard main-window assumption) and is not released when closed. |
| `PanelControllerTests.testSavesAndRestoresPanelSize` | Given a stored frame size, the controller restores width/height on next creation; new sizes are written to `UserDefaults`. |
| `PanelControllerTests.testCloseOnEscape` | Escape key handling closes/hides the panel (controller method or event handler path). |
| `PanelControllerTests.testCloseOnResignKey` | Panel resigning key (click away) hides the panel. |
| `ConversationViewModelTests.testInitialStateIsEmpty` | New model has empty `messages` and empty `draft`. |
| `ConversationViewModelTests.testSubmitClearsDraft` | Submitting a non-empty draft clears the draft and records a local user entry (no model call). |
| `ConversationViewModelTests.testSubmitIgnoresEmptyDraft` | Whitespace-only draft does not create a message. |

Test target: `KeeperTests` (XCTest, hosted in app where needed; panel tests may run as logic tests with an `NSPanel` instance created in test process).

## Steps in order

1. **Confirm clean base.** `git pull --ff-only` (done). Read board + D-002/D-009/D-010/plan-v1 (done).
2. **Create Xcode project skeleton under `app/`.** New macOS App project named `Keeper`, bundle id `com.keeper.app` (or the repo's chosen id), Swift + SwiftUI lifecycle, minimum macOS 14.0, no tests skipped. Place project at `app/Keeper.xcodeproj`, sources at `app/Keeper/`, tests at `app/KeeperTests/`.
3. **Remove default window.** Delete default `ContentView` window wiring. Set `LSUIElement=YES` in `Info.plist`. Make `KeeperApp` use `AppDelegate` adaptor and no `WindowGroup`.
4. **Add menu bar face.** Create `OwlFace` asset and `OwlFace.swift`. Implement `StatusItemController` to install an `NSStatusItem` with the still owl image and click action.
5. **Add floating panel.** Implement `PanelController` to create the `NSPanel`, host SwiftUI content, position under the status item, toggle show/hide, and persist size.
6. **Add conversation view.** Implement `ConversationViewModel` and `ConversationView` with empty state + question field. Wire into panel.
7. **Add close rules.** Escape closes panel. Click away (resign key / outside click) closes panel. Confirm no main window appears on launch.
8. **Write tests.** Add `PanelControllerTests` and `ConversationViewModelTests`. Run `xcodebuild ... test`.
9. **Manual smoke.** Build, launch, verify: menu bar owl present, still at rest; click opens panel; panel resizable; question field present; empty state visible; Escape closes; click away closes; no Dock/main window.
10. **Record proof.** Update `docs/BOARD.md` (S1 -> Review/Done only with proof), commit with test result and commit hash.

## Risks / decisions to confirm during build

- **Menu bar icon asset:** D-009 notes face art needs design work. S1 uses a simple still placeholder template image so the skeleton is unblocked; S10 replaces with final art.
- **Panel behavior:** Use `NSPanel` with `.nonactivatingPanel`/`.floating` behavior tuned so click-away closes without stealing focus badly. Validate during manual smoke.
- **SwiftUI lifecycle without window:** The `Settings { EmptyView() }` trick is the fallback if an empty scene is needed; if it creates an unwanted settings window, switch to a pure AppKit `@main`/`NSApplicationDelegate` entry while keeping SwiftUI for the view.
- **Signing:** local build/test uses `CODE_SIGNING_ALLOWED=NO`; real signing is a release concern, not S1.

## Done proof

- Commit: `PENDING_HASH`
- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build`: **BUILD SUCCEEDED**
- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test`: **TEST SUCCEEDED** (8 tests: 5 PanelControllerTests, 3 ConversationViewModelTests)
- Manual smoke (automated/CLI): built app launched; `Info.plist` `LSUIElement=true`; System Events reported process `Keeper` as `visible:false, background only:true` (no Dock window). GUI interactions (menu-bar click opens panel, resize, Escape closes, click-away closes) not automatable from this terminal session; panel mechanics covered by passing unit tests, on-screen confirmation still recommended.
