# S12 plan: Siri-form chat, history, Settings, design pass, icon, install

| Field | Value |
|---|---|
| Card | S12 |
| Status | Plan only. No app code in this step. |
| Date | 12 Dec 2026 |
| Rests on | D-001 (native Swift/SwiftUI/AppKit), D-005 (no cloud/telemetry), D-006 (FM default, no Ollama), D-008 (permission/picked folders/cannot-see), D-009 (face/states/motion/sound/empty states), D-010 (citation chips/close behavior; form revised by D-012), D-011 (Siri form direction), D-012 (chat surface, Siri form), D-013 (app icon), S1 shell, S4 permission/sight limits, S6 chat engine, S7 panel mechanics/citations/BYOK seam, S8 git citations, S10/S10b polish/snapshot |
| D-012 lock | Click on owl opens floating chat at bottom corner (Siri form). Closes on Escape or click away. Question in flight is not lost. Full window holds conversation history and chat, with a sidebar of past conversations. Floating chat can expand into full window. Native Settings window holds permission state, watched folders, pause switches, exclude list, What Keeper cannot see list, and BYOK. No settings sheet in chat. All three surfaces share one chat engine and one state. No surface holds its own copy of the conversation. App follows Apple design system: native controls only, system materials and vibrancy, SF type scale, HIG spacing, toolbar and sidebar forms, dark mode, Reduce Motion. Product colour is a blue gradient from classic Facebook blue. It carries the owl, the accent, and the send action. Keeper installs into /Applications. Full Disk Access sticks to the stable installed app, never to a build folder. |
| D-013 lock | App icon is option B (glowing owl eyes) in the asset catalog at every Mac size, on the Apple icon grid. Menu bar owl reduces from the same eyes form, as a template image. Source art: `docs/design/icon-b.webp.b64`. Decode to build the icon set. Glow flattens at small sizes so rings stay clean. Blue gradient in icon is the product colour; app accent matches it. |

## Goal

Replace the D-010 under-owl panel with the D-012 Siri-form surface set: a bottom-corner floating chat, a full history+chat window, and a native Settings window. Keep one shared chat engine/state, persist conversations in the existing SQLite file by migration, apply a native Apple design-system pass across every screen, ship the D-013 icon, and make install copy the Release build to `/Applications` and sign it in place so Full Disk Access binds to a stable app path.

## Scope (in)

- Floating corner chat (Siri form) opened by owl click; Escape/click-away closes; in-flight question not lost.
- Full window with history sidebar and chat; floating chat expands into full window.
- Native Settings window (separate window, not a sheet) with permission state, watched folders, pause switches, exclude list, What Keeper cannot see list, and BYOK.
- One shared chat engine and one shared conversation state across floating chat, full window, and Settings-adjacent controls.
- Stored conversations (threads/messages/citations metadata needed to render history) in the one SQLite file, added by migration.
- Apple design system pass on every screen: native controls only, system materials/vibrancy, SF type scale, HIG spacing, toolbar and sidebar forms, dark mode, Reduce Motion.
- Blue gradient product colour from classic Facebook blue as accent (owl accent, send action, selected/focus accents where native-appropriate).
- App icon B decoded from `docs/design/icon-b.webp.b64` into asset catalog at every Mac size; menu bar owl reduced from the same eyes as a template image.
- Install step that copies the Release build to `/Applications` and signs it in place.
- Tests for state sharing, history persistence/migration, close/expand/in-flight behavior, settings window coverage, and icon/install script behavior where automatable.

## Scope (out)

- No new answer/retrieval/indexing behavior (S5-S8/S10b own it). Chat engine is reused, not rewritten.
- No cloud sync, no telemetry, no account, no Ollama.
- No S9 entitlement/extension work and no claim of level C active.
- No iOS/iPad layout; macOS only.
- No rich-text editor, attachments, or multi-user conversation model.
- No automatic migration from old panel frame defaults beyond harmless default reset for the new corner float position/size.

## Current state (facts from code)

| Area | Current value | S12 impact |
|---|---|---|
| Panel | `PanelController` owns a borderless floating `NSPanel` anchored under status item; resizable; persisted frame size key `keeper.panel.frame`; Escape/click-away hides; in-flight task owned by `ConversationViewModel`. | Replace with a bottom-corner floating chat window (Siri form). Keep in-flight-not-lost and resizable behavior; change anchor/positioning to screen bottom corner (active screen / screen containing menu bar) instead of status-item-relative. |
| Menu bar | `StatusItemController.togglePanel` opens/closes the panel. | Click opens floating corner chat. Add menu commands to open full window and Settings (standard macOS commands). |
| Conversation UI | `ConversationView` contains status, messages, settings sheet button, sight-limits sheet button, snapshot line, composer. | Split into reusable chat surface + shell-specific chrome. Remove settings/sight-limits sheets from chat; move to Settings window. |
| State ownership | `AppDelegate` creates one `ConversationViewModel` and injects into `PanelController`; chat service/indexing/snapshot/policy signals wired into it. | Keep one `ConversationViewModel`/chat state owner in app composition root and pass into floating chat, full window, and any chat-presenting view. No duplicate view models holding separate message arrays. |
| Chat engine | `ChatService` + `ChatAnswering` seam, citation validation, BYOK/FM routing, no-record behavior. | Reuse unchanged. Surfaces call the same view model/service path. |
| BYOK/settings | `ChatSettingsSheetView` presented as sheet from panel; `ChatSettingsStore` (UserDefaults) + `KeychainBYOKKeyStore`. | Move into native Settings window BYOK section. Keep stores/Keychain seam. |
| Sight limits / permission controls | `WhatKeeperCannotSeeView` presented as sheet from panel; `PermissionWindowController` separate first-run window; `PermissionPreferences`/`FullDiskAccessChecker`/`WatchPolicy` exist. | Fold sight-limits/permission/folders/pause/exclude controls into Settings window sections. Keep first-run permission ask flow (can open Settings for management). |
| Persistence | SQLite store (`keeper.sqlite`, WAL) has `events`, `noise_counts`, `chunks`, `system_snapshots`, `git_*`; schema version currently v4. No conversation/thread tables. | Add v5 migration for conversations/messages/citations/history metadata in same DB. |
| Icon | `Assets.xcassets/AppIcon.appiconset` has placeholder entries; menu bar uses `OwlFace` asset. | Build real AppIcon set from D-013 source; update menu bar owl to same-eyes template mark. |
| Install | No install-to-/Applications script in repo; user dragged build earlier. | Add explicit install step/script: copy Release `.app` to `/Applications`, sign in place with stable identity/adhoc fallback policy documented, verify path. |

## 1) Surface architecture (D-012 rules 1-4)

### 1.1 Shared state (rule 4)

One composition root (`AppDelegate`/app scene coordinator) owns long-lived objects:

| Object | Owner | Shared by |
|---|---|---|
| `ConversationViewModel` (chat state: draft, messages, answering, notice, citations, snapshot/indexing/banner signals) | App root | Floating chat, full window |
| `ConversationHistoryStore` / history model (thread list, selected thread, load/save) | App root | Full window sidebar/chat, floating chat expansion handoff |
| `ChatService` / `ChatAnswering` | App root | View model only (single engine) |
| `PermissionPreferences`, `WatchPolicy` inputs, `WatchLevelStatus` | App root | Settings window, menu status, first-run flow |
| `ChatSettingsStore`, `BYOKKeyStore` | App root | Settings window, chat service provider |
| `WhatKeeperCannotSeeViewModel` / sight-limit state | App root | Settings window (and any status line that needs read-only state) |

Rules:
- No surface creates its own `ConversationViewModel` or `ChatService`.
- Floating chat and full window bind to the same observable state/model objects.
- A question submitted from floating chat is visible in full window and vice versa because it is the same conversation state.
- `isAnswering` and the active answer task remain owned by the view model (existing S7 invariant), so closing/reopening/expanding surfaces does not lose an in-flight answer.

### 1.2 Floating corner chat (rule 1)

| Item | Plan |
|---|---|
| Trigger | Owl/status-item click opens floating chat (default). Menu also exposes "Show Keeper" / "Open Keeper Chat". |
| Position | Bottom corner of the screen (default bottom-right, 16-24pt inset from visible frame). Anchor to active screen (screen containing mouse or menu-bar screen) with visibleFrame clamping. Not anchored under status item. |
| Form | Small floating `NSPanel`/window with rounded native material background, compact header (title/context + expand button + close affordance), message area, composer at bottom. Siri-like lightweight feel, not a full document window. |
| Close | Escape closes. Click-away (resign key / outside click) closes. Closing hides window only; does not cancel active answer task and does not clear draft/messages. |
| In-flight question | Owned by shared `ConversationViewModel` task. If hidden while answering, answer completion still appends to shared messages; reopening shows result. |
| Size | Resizable within min/max bounds; persist size separately (`keeper.floating.frame/size`) from full window frame. |
| Expand | Expand control opens/focuses full window on the same conversation and may hide or keep floating chat per simple rule: default hide floating chat when full window opens from expand (to avoid duplicate stacked chat surfaces). |

### 1.3 Full window (rule 2)

| Item | Plan |
|---|---|
| Window | Standard macOS window (`Window`/`NSWindow` with titlebar+toolbar style) titled "Keeper" (or app name). |
| Layout | `NavigationSplitView` (or equivalent native sidebar split): sidebar = past conversations; detail = selected conversation chat. |
| Sidebar | Shows conversation titles/previews/date; supports new conversation, select conversation, and delete conversation (context menu) if low-risk. Minimum: list + select + new. |
| Chat detail | Reuses same chat message list/composer components as floating chat, with fuller layout and history context. |
| Expand target | Floating chat expand button opens this window and selects the active conversation. |
| State | Selecting a conversation loads it into the shared active conversation state/model; composer sends into active conversation. |

### 1.4 Settings window (rule 3)

| Item | Plan |
|---|---|
| Window | Native Settings scene (`Settings { ... }`) / macOS Settings window, opened by standard Cmd-, and menu item. |
| No sheet in chat | Remove settings/sight-limits sheet buttons from `ConversationView`. Chat surfaces may link to "Open Settings..." but do not host settings sheets. |
| Sections/tabs | `General/Permission` (permission state, Full Disk Access action/status), `Folders` (watched folders, pause switches, exclude list), `Privacy` (What Keeper cannot see list/status), `Answering` (BYOK enable/disclosure/key/model/base URL) — grouped as native tabs/sections as fits macOS Settings style. |
| Permission state | Show current scope mode, FDA granted/missing state, and actions: Open System Settings, recheck access, pick folders. |
| Watched folders | List picked folders; add/remove; reveal in Finder. |
| Pause switches | Per-folder pause toggle (or paused folders list) and global pause if already supported by policy; reflect current pause banner state. |
| Exclude list | Add/remove excluded paths; show current exclusions. |
| What Keeper cannot see | Static/derived list from `SightLimits` plus current live status (revoked access / paused / picked folders / level B app-name limit). |
| BYOK | Disclosure-first flow (existing), key stored in Keychain, non-secret settings in UserDefaults, HTTPS-only validation preserved. |

## 2) Conversation history persistence (D-012 rule 2 + Limits)

Add schema v5 in the same SQLite file (`keeper.sqlite`, WAL). No new DB file.

### 2.1 Tables (proposed)

| Table | Purpose | Key columns |
|---|---|---|
| `conversations` | One row per conversation thread | `id TEXT PK`, `title TEXT`, `created_at REAL`, `updated_at REAL`, `last_message_at REAL`, `is_deleted INTEGER DEFAULT 0` (optional soft delete) |
| `conversation_messages` | Ordered messages in a conversation | `id TEXT PK`, `conversation_id TEXT`, `role TEXT` (`user`/`keeper`), `kind TEXT` (`normal`/`noRecord`/`failure`/`unavailable`), `text TEXT`, `created_at REAL`, `seq INTEGER` |
| `conversation_citations` | Citation chips for a keeper message | `id TEXT PK`, `message_id TEXT`, `kind TEXT`, `path TEXT NULL`, `display_title TEXT`, `event_date_text TEXT`, `snippet TEXT`, `source_ref TEXT` (commit hash or file path identity), `ordinal INTEGER` |

Notes:
- Store only what is needed to render history and reopen citations. No file contents, no prompts, no model secrets.
- Citation payload is bounded to existing citation fields (`kind`, `path`, `displayTitle`, `eventDateText`, `snippet`); do not store extra sensitive metadata.
- Existing event/chunk/git/snapshot tables remain unchanged.

### 2.2 Migration

| Step | Plan |
|---|---|
| Version | Bump `StoreSchema.currentVersion` from 4 to 5. |
| Migration | Add `migrateToV5` creating conversation tables/indexes (`conversation_messages(conversation_id, seq)`, `conversations(last_message_at desc)`). |
| Compatibility | Existing DBs migrate forward automatically. Fresh DBs create v1-v5. v4 DBs retain all existing rows. |
| Failure mode | Migration failure keeps existing store error behavior (explicit, logged). No partial silent schema. |

### 2.3 Runtime behavior

| Behavior | Plan |
|---|---|
| New conversation | "New conversation" creates a conversation row and selects it; composer sends into it. |
| Auto-title | Initial title from first user question (trimmed/bounded) with fallback "New conversation". |
| Append | On submit, persist user message row; on answer/failure/no-record, persist keeper message row + citations. |
| Load | Sidebar loads conversation summaries (id/title/last_message_at). Selecting loads messages/citations for that conversation only (bounded limit/paging if needed). |
| Active conversation | The shared active conversation is the one shown in both floating and full window. |
| First migration launch | If no conversation rows exist, create one empty current conversation so both surfaces have a valid target. |

## 3) Apple design system pass (D-012 rule 5)

| Area | Rule | Plan |
|---|---|---|
| Controls | Native controls only | SwiftUI/AppKit standard controls: `TextField`/`TextEditor` as appropriate, `Button`, `List`, `NavigationSplitView`, `Settings`, `Toggle`, `Table`/`List` for folders/exclusions, `Menu`. No custom-drawn control chrome except minor container styling. |
| Materials/vibrancy | System materials and vibrancy | Floating chat uses native material/vibrancy background. Full window uses standard window/sidebar materials. Settings uses standard Settings window styling. |
| Type | SF type scale | Use SwiftUI semantic fonts (`.title2/.headline/.body/.callout/.caption/.secondary`) and default SF; no custom font. |
| Spacing | HIG spacing | Consistent 8/12/16/20 spacing grid; align composer, message bubbles/rows, sidebar rows, settings form rows to HIG-like defaults. |
| Toolbar/sidebar | Toolbar and sidebar forms | Full window gets toolbar (New Conversation, expand/focus actions as needed) and sidebar list. Settings uses tab/section form. |
| Dark mode | Required | Semantic colors/materials only; no hardcoded light-only colors. Verify light/dark screenshots mentally by code review and run app in both appearances during manual smoke. |
| Reduce Motion | Required | Respect `accessibilityReduceMotion`: no animated panel transitions beyond system defaults; owl/status animations already gated; any new expand/open animation uses system/default or none when reduced motion. |
| Empty states | D-009 still applies | Every surface state keeps one plain line + one clear action (idle, no record, no access/paused, no picked folders, indexing, no conversations yet). |
| Keyboard/accessibility | Native | Escape closes floating chat; Cmd-, opens Settings; Cmd+N new conversation in full window; focus rings preserved; VoiceOver labels for owl, expand, send, citation chips, settings controls. |

## 4) Product color (D-012 rule 6)

| Item | Plan |
|---|---|
| Token | Define one product accent color asset/set: "KeeperBlue" gradient from classic Facebook blue (deep #1877F2-adjacent base through a slightly lighter blue) used consistently. |
| Usage | Accent tint for send action, selected sidebar item tint where appropriate, links/citation affordances where native accent fits, and icon background. |
| Restraint | Do not paint whole windows blue. Use system backgrounds/materials; blue is accent only. Keep readable contrast in light/dark mode. |
| Owl/icon | Icon uses the D-013 blue gradient. Menu bar owl remains template monochrome for menu-bar legibility; color appears in app icon and in-app accent. |

## 5) App icon and menu bar mark (D-012 rules + D-013)

| Item | Plan |
|---|---|
| Source | `docs/design/icon-b.webp.b64` (repo source of truth). |
| Decode/build | Add a small deterministic script (e.g. `scripts/build-app-icon.sh` or Swift/Python one-liner script committed) that decodes base64 to PNG/WebP master, then generates required macOS AppIcon sizes into `AppIcon.appiconset` with `Contents.json`. |
| Flatten glow | For 16/32/64px sizes, use a flatter/smaller-radius glow or thresholded export so eye rings stay clean; larger sizes keep soft glow. Document the exact size recipe in script. |
| Asset catalog | Fill every required Mac app icon slot in `app/Keeper/Assets.xcassets/AppIcon.appiconset/Contents.json` (16,32,128,256,512 at 1x/2x). No unassigned placeholder slots left for the main app icon. |
| Menu bar owl | Redraw/replace `OwlFace` menu bar asset as the same eyes/beak mark (template image) so menu bar and app icon read as one family. Keep paused/dim/error/working variants aligned with D-009 state rules. |
| Verification | `plutil -lint`/asset JSON validity, visual check at 16/32/128/512, and Spotlight/Dock icon check after install to `/Applications`. |

## 6) Install to /Applications and sign in place (D-012 rule 7)

| Item | Plan |
|---|---|
| Script | Add `scripts/install-to-applications.sh` (or `make install-local`) for Release build install. |
| Build input | Use Release build product (`build/Build/Products/Release/Keeper.app`) or `xcodebuild -configuration Release ... build` output path. |
| Copy | Copy/replace `/Applications/Keeper.app` atomically enough for local use (`rsync -a --delete` or copy to temp then move). Require user confirmation before delete/replace if an existing app is present. |
| Sign in place | Run `codesign --force --deep --sign "${KEEPER_SIGN_IDENTITY:--}" --timestamp=none /Applications/Keeper.app` (ad-hoc by default for local dev unless identity provided). Then `codesign --verify --deep --strict --verbose=2 /Applications/Keeper.app`. |
| Stable path | All FDA guidance and first-run instructions point to `/Applications/Keeper.app`. Never instruct FDA for DerivedData/build folders. |
| Gate | S12 proof includes install script run/result and verification that `/Applications/Keeper.app` is signed and launches. |
| App Store note | This is local/distribution-safe install discipline for FDA stability; not notarization/App Store distribution (S9/S11 external gates remain separate). |

## 7) File/implementation map (planned)

| Area | Planned files |
|---|---|
| App composition/root windows | `app/Keeper/KeeperApp.swift` (add Window/Settings scenes or AppDelegate-owned windows), `app/Keeper/AppDelegate.swift` (shared state wiring, menu actions) |
| Floating chat | replace/reshape `app/Keeper/PanelController.swift` (or new `FloatingChatWindowController.swift`), new/updated SwiftUI chat container view |
| Full window | new `ConversationWindowView.swift` / `ConversationSidebarView.swift` / `ConversationDetailView.swift` |
| Settings | new `SettingsView.swift` (+ sections), move content from `ChatSettingsSheetView.swift` and `WhatKeeperCannotSeeView.swift`; keep reusable subviews |
| Shared chat UI | refactor `ConversationView.swift` into reusable `ChatTranscriptView`/`ChatComposerView`/`ChatSurfaceView` used by float and full window |
| History model/store | new `Store/ConversationStore.swift`, `Store/ConversationModels.swift`; `Store/StoreSchema.swift` v5 migration; `SQLiteStore.swift` query/insert helpers |
| View model | extend `ConversationViewModel.swift` for active conversation id/history interactions while preserving answer task ownership |
| Assets/icon | `Assets.xcassets/AppIcon.appiconset/*`, `Assets.xcassets/OwlFace.imageset/*` (or new eyes asset), `Assets.xcassets/AccentColor`/KeeperBlue asset |
| Scripts | `scripts/build-app-icon.sh`, `scripts/install-to-applications.sh` |
| Tests | new/updated tests under `app/KeeperTests/` for conversation store migration, shared VM behavior, window routing, settings coverage, icon script (where practical) |

## 8) Test plan

| Layer | Tests |
|---|---|
| Store/migration | Fresh DB creates v5 tables; v4->v5 migration preserves existing events/chunks/snapshots/git rows and adds conversation tables; insert/load conversation/messages/citations round trip; bounded load order is stable. |
| Shared state | One `ConversationViewModel` instance receives submit from floating/full surface entry points and both see same messages; in-flight answer completion updates same state after surface hide/show. |
| Floating chat | Escape closes/hides; click-away closes/hides; reopen preserves messages and in-flight answer; expand opens full window for same active conversation. |
| Full window/history | Sidebar lists conversations by recent activity; selecting conversation loads messages/citations; new conversation creates/selects empty thread; deleting (if implemented) does not corrupt active state. |
| Settings window | Settings window exposes permission state, watched folders, pause switches, exclude list, cannot-see list, BYOK controls; BYOK disclosure/key validation rules unchanged; no chat sheet settings path remains. |
| Citations | File/git/snapshot citation chips still open/fallback as before in both chat surfaces. |
| Design/behavior guards | No `NSSound`/audio APIs added; Reduce Motion gates any non-system animation; dark-mode-safe semantic colors only (static review + smoke). |
| Icon/install | Icon asset catalog contains all required sizes; decoded source present; install script copies to `/Applications`, signs in place, and `codesign --verify` passes. |

## 9) Proof expected for S12 (card stays unproven in this planning step)

- `xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build` passes.
- `xcodebuild ... test` passes with new conversation/history/window/settings tests.
- Manual smoke on a real Mac:
  - click owl -> floating chat appears at bottom corner; Escape/click-away closes; in-flight answer survives close/reopen.
  - expand opens full window; same conversation visible; sidebar shows history; switching conversations works.
  - Settings window shows permission/folders/pause/exclude/cannot-see/BYOK; no settings sheet in chat.
  - light/dark mode and Reduce Motion behavior checked.
  - app icon visible in Finder/Dock/Spotlight after install to `/Applications`.
- Install proof: Release build copied to `/Applications/Keeper.app`, signed in place, `codesign --verify --deep --strict` passes, app launches from `/Applications`.

## 10) Risks and controls

| Risk | Control |
|---|---|
| State forks between surfaces | One shared view model/store objects owned by app root; no per-surface chat service. |
| History migration corrupts store | v5 additive migration only; transactioned; tests for v4->v5 with existing rows preserved. |
| Floating chat feels like old panel / wrong position | Bottom-corner visibleFrame positioning, Siri-like compact layout, separate frame defaults key. |
| Settings split regresses D-008 controls | Explicit Settings coverage checklist in tests and manual smoke; keep existing preference/keychain stores. |
| Icon looks muddy at small size | Flatten glow for small slots; keep bold rings/beak; verify 16px/32px. |
| FDA binds to wrong build | Install script + docs/UI copy point only to `/Applications/Keeper.app`; sign in place after copy. |
| Scope creep into answer logic | `ChatService`/retrieval untouched except wiring; no prompt/retrieval behavior changes. |

## 11) Manager review pass (gstack style)

Reviewer lens: product/CEO scope, sequencing, user-visible risk, decision compliance.

| Check | Result | Notes |
|---|---|---|
| D-012 rule 1 (floating corner chat, Siri form, Escape/click-away, in-flight not lost) | Pass | Explicit in sections 1.2, 8, 9; task ownership remains in view model. |
| D-012 rule 2 (full window, history sidebar, expand) | Pass | Section 1.3 defines `NavigationSplitView` sidebar + detail and expand handoff. |
| D-012 rule 3 (native Settings window with all required controls) | Pass | Section 1.4 lists every required control: permission state, watched folders, pause switches, exclude list, cannot-see list, BYOK. No sheet in chat. |
| D-012 rule 4 (one shared chat engine and one state) | Pass | Section 1.1 makes app root the single owner; no duplicate VM/service. |
| D-012 rule 5 (Apple design system pass) | Pass | Section 3 includes native controls, materials/vibrancy, SF type scale, HIG spacing, toolbar/sidebar, dark mode, Reduce Motion. |
| D-012 rule 6 (blue gradient from classic Facebook blue as accent) | Pass | Section 4 defines token + restrained usage; icon/menu bar relationship stated. |
| D-012 rule 7 (/Applications install, FDA sticks to stable app) | Pass | Section 6 defines install+sign-in-place and stable-path guidance. |
| D-013 icon rules | Pass | Section 5 covers decode, all Mac sizes, same-eyes menu bar template, small-size glow flattening. |
| Scope creep / hidden rewrites | Pass with guard | Explicit non-goals keep chat/retrieval/indexing/S9 out; only wiring/refactor needed for surfaces. |
| Ship risk | Medium | Biggest risks are state split and settings regression; both have explicit controls/tests. |

Manager decision: **Approve plan for S12 implementation**. No product-scope expansion required. Do not fold S9 or answer-quality changes into S12.

## 12) Engineer review pass (gstack style)

Reviewer lens: implementation seams, data model, migration safety, testability, failure modes.

| Check | Result | Notes / required implementation detail |
|---|---|---|
| Shared-state seam | Pass | Keep `ConversationViewModel` as the single chat state machine; expose it via app-root-owned controller/environment. Do not instantiate a second VM in window scene bodies. |
| In-flight task safety | Pass | Existing task is view-model-owned; ensure window close/hide does not deinit VM. Avoid storing task only in view-local structs. |
| History schema | Pass | Additive v5 migration only. Use integer/real timestamps consistent with existing store style; indexes for conversation_id+seq and last_message_at. |
| Conversation/message atomicity | Pass with guard | Persist user+assistant turn writes in a transaction per turn update where practical; avoid orphan citation rows. |
| Citation fidelity | Pass | Reuse existing `Citation` fields/kinds (including git/snapshot). Store `sourceRef`/path needed for reopen; do not synthesize missing paths. |
| Settings migration from sheets | Pass with guard | Port existing BYOK and sight-limits bindings without changing store keys (`keeper.byok.*`) or Keychain service/account. Preserve disclosure gate. |
| Window management | Pass | Use explicit window controllers/scenes for floating chat and full window to avoid duplicate windows and to support menu commands. Keep one floating panel instance. |
| Click-away behavior | Pass with guard | Floating chat uses resign-key/outside-click hide; ensure clicking menu bar item to toggle does not immediately reopen (existing debounce pattern). |
| Expand semantics | Pass | Expand selects same active conversation ID then opens/focuses full window. No conversation fork. |
| Icon generation | Pass with guard | Script must be deterministic and run on macOS tools available locally (`python3`/`sips`/`iconutil` as chosen). Commit generated assets. |
| Install script safety | Pass with guard | Do not delete user data; only replace app bundle in `/Applications`. Confirm overwrite; print signed path and verification output. |
| Test seams | Pass | Add store tests first (migration/round trip), then view-model shared-state tests, then window/settings smoke tests. Keep UI tests light; logic in unit tests. |

Engineer decision: **Approve with implementation guards** (transactional message writes, no duplicate VM, no settings key/keychain changes, deterministic icon script, safe install replacement). No blocker to start S12.

## 13) Review outcome

- Manager review pass: complete (approved).
- Engineer review pass: complete (approved with guards).
- Plan complies with D-012 rules 1-7 and D-013 icon rules.
- S11 remains after S12 in board sequencing because S11 is the manual check/release gate after the S12 surface redesign lands.
