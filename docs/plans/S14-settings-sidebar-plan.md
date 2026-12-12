# S14 plan: Settings as macOS System Settings (sidebar + native form)

| Field | Value |
|---|---|
| Card | S14 |
| Status | Plan, then build in same session |
| Date | 12 Dec 2026 |
| Rests on | D-012 (Settings window, Apple design system, blue gradient from classic Facebook blue), S12/S13 settings window, Abhinav correction 12 Dec 2026 |
| Abhinav correction (verbatim) | "Settings should be like mac settings and side bar not top bar, native code only, do we not have mac components" |

## Goal

Rebuild Keeper Settings as a macOS System Settings form: sidebar on the left, detail pane on the right. Native components only. No top tab bar, no custom drawn chrome.

## Scope (in)

- Replace top `TabView` with `NavigationSplitView` sidebar + detail.
- Sidebar: `List` with native rows, SF Symbols, selection via system accent tint (Keeper blue).
- Detail: `Form` with `.formStyle(.grouped)` and `Section` groups.
- Use `LabeledContent` for label/value rows where it fits.
- Keep sections and content: Permission, Folders, Privacy, Answering (same plain words).
- Keep existing `SettingsView` type/init signature (tests host it by type).
- Keep `SettingsWindowController` behavior; adjust default/min size for sidebar layout.
- Add S14 to board (Review) before S11; no commit hash in board.
- Full tests green; install Release to `/Applications/Keeper.app` signed in place; one app standing.
- Screenshot `docs/design/shots/s14-settings-sidebar.png`.

## Scope (out)

- No new settings, no new persistence keys, no new permissions logic.
- No changes to chat/indexing/watcher/store/git/snapshot code.
- No S9 claims.

## Design / native mapping

| Requested | SwiftUI component |
|---|---|
| Sidebar on left | `NavigationSplitView` sidebar column |
| Native list rows + SF Symbols | `List(selection:)` + `Label(title, systemImage:)` |
| Selection in blue gradient accent | `.tint(keeperBlue)` (native accent tint; Keeper brand blue from D-012) |
| Detail pane with grouped sections | `Form { Section(...) { ... } } .formStyle(.grouped)` |
| Label/value rows | `LabeledContent` |
| No top tab bar / no custom chrome | No `TabView`, no custom backgrounds/shapes for chrome |

## gstack reviews (compact)

### CEO / product review
- Problem: Settings currently uses a top tab bar, which reads like an iOS/browser control, not Mac Settings. Abhinav asked for the Mac Settings form.
- Decision: Match macOS System Settings structure exactly at the component level (sidebar + grouped form). Do not invent chrome.
- Scope hold: same 4 sections, same words, same actions. No new features.

### Design review
- Sidebar rows are plain `Label` rows with SF Symbols already used (`hand.raised`, `folder`, `eye.slash`, `sparkles`) — consistent and native.
- Detail uses grouped form sections so controls align like System Settings.
- Accent uses Keeper blue tint (brand); no custom selection drawing.
- Keep controls native (`Toggle`, `Button`, `TextField`, `SecureField`, `Picker` radio group, `LabeledContent`).
- Dynamic lists (folders/excluded/system rows) stay inside form sections with native dividers/rows; no custom cards.

### Engineering review
- Keep `SettingsView` struct name and initializer unchanged to satisfy `S13SurfaceTests.testSettingsWindowUsesHostingController`.
- Keep `ChatSettingsViewModel` / `WhatKeeperCannotSeeViewModel` / `PermissionPreferences` wiring unchanged.
- `NavigationSplitView` + `Form` + `LabeledContent` are available on macOS 14 deployment target.
- Risk: grouped form can clip long dynamic content; use `Form` (scrolls natively) not nested `ScrollView`.
- Risk: selection optionality; use non-optional `SettingsTab` defaulting to `.permission`.
- No new concurrency, no new store access, no policy behavior change.

## Verification

- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` succeeds.
- Full suite via S5 route (`build-for-testing` + `xcrun xctest` with `Keeper.debug.dylib` symlinked into xctest bundle `Contents/Frameworks`) is green with exact counts reported.
- Release build installed to `/Applications/Keeper.app`, codesigned in place, build copy deleted, one app standing.
- Screenshot of new Settings window saved to `docs/design/shots/s14-settings-sidebar.png`.
