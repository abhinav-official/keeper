# S7 plan: Chat panel (floating, resizable, cited answers)

| Field | Value |
|---|---|
| Card | S7 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-006, D-009, D-010, S1 panel skeleton (2874ee0), S6 chat service (d4de7f1), S4/S5 policy+index |
| D-010 lock | One native floating panel under the owl. Resizable. Question at bottom, answers above. Citation chips (file name + date) open the file. Escape or click away closes. Question in flight is not lost. Designed states: idle, answering, no result, error. |
| D-006 lock | Default answer route is Apple Foundation Models on-device. BYOK optional, off by default. Key in Keychain. Plain disclosure before BYOK use. No Ollama. |
| D-009 lock | Owl face shows answering/indexing/paused/error states. Motion obeys Reduce Motion (S10 owns motion polish; S7 uses existing still state hooks only). |

## Goal

Turn the S1 panel shell and S6 chat service into the real chat surface: a user asks a question in the floating panel, sees a clear answer state, and gets an answer grounded in indexed records with citation chips that open the cited file. When there is no supporting record, or when the answer route is unavailable, the panel says so in plain words and does not guess.

## Scope (in)

- Wire `ChatService` (S6) into the panel conversation flow (no new answer logic; S6 remains the answer engine).
- Conversation UI states: idle/empty, asking (in flight), answered, no-record, unavailable/error.
- Message model for user question + Keeper answer + structured citations + plain failure/no-record state.
- Citation chips under each answer: show file name and date; click opens the cited file in the default app (`NSWorkspace`).
- Open/close rules: click owl toggles panel; Escape closes; click away closes; panel stays under owl; resizable; keeps last size (S1 behavior preserved).
- In-flight rule: closing the panel does not cancel an in-flight question; answer is stored in view model and visible when panel reopens; owl shows answering state while in flight (existing status-item state hook, no new motion art).
- No-record and unavailable states in plain words (D-006/D-010).
- BYOK disclosure surface (S6 seam): a small, native settings sheet reachable from the panel that shows the plain disclosure, BYOK off/on control, endpoint/model fields, key save/remove state, and route selection; key stays in Keychain via existing `BYOKKeyStore`; no secret in UserDefaults/logs.
- Light/fast limits: one active question, bounded input, bounded rendered answer, no background polling, no auto-retry storms.
- Tests for each part.

## Scope (out)

- No S8 git read (no commits/changed-files counts in answers or UI).
- No S9 Endpoint Security / app-name capture.
- No S10 polish pass (no new sound, no new motion art, no dark-mode redesign beyond native/system colors already used).
- No cloud sync, no telemetry, no analytics.
- No Ollama route.
- No chat history sidebar, no persistence of conversation transcript across launches (D-010 limit: no history sidebar in v1; past answers live in store, not a new UI).
- No full settings window beyond a small panel-owned sheet.
- No new indexing/search/schema work (S6/S5 own it).
- No "answer anyway" when evidence/citations/route are invalid.

## Existing seams S7 builds on

| Existing piece | Current state | S7 use |
|---|---|---|
| `PanelController` | Floating borderless resizable `NSPanel`, anchored under status item, saves/restores size, closes on Escape and resign-key. | Keep as-is; extend only for in-flight-safe close and answer-state coordination. |
| `ConversationView` / `ConversationViewModel` | Empty-state text + local user-echo draft submit. | Replace local echo with real chat state machine and answer rendering. |
| `StatusItemController` | Owl face image; paused dim state. | Add answering state (same still-face treatment path; no new animation). |
| `ChatService.answer(question:)` | Async grounded answer path; returns `Result<ChatAnswer, ChatFailure>`. | Call from view model on background task; map result to UI state. |
| `ChatModels` | `ChatAnswer`, `Citation`, `ChatFailure`, `ChatSettings`, disclosure text, limits. | Source of truth for UI messages/states; do not duplicate rules. |
| `AnswerCitationValidator` / `PromptBuilder` | Enforces `[cite: path | date]` and no-record/no-guess. | No change; S7 renders validated structured citations returned by `ChatService`. |
| `BYOKAnswerProvider` / `KeychainBYOKKeyStore` | BYOK route, HTTPS-only endpoint, Keychain key, disclosure-ack gate. | S7 exposes disclosure/controls; no new network code. |
| `AppDelegate.ensureChatService` | Creates `ChatService` but does not pass it to panel. | Wire service + settings store into panel/view model. |

## Architecture

```mermaid
flowchart TD
    O[Owl click] --> P[PanelController toggles floating panel]
    P --> V[ConversationView]
    V --> VM[ConversationViewModel]
    VM -->|submit question| CS[ChatService]
    CS --> R[HybridChunkRetriever / S5 index]
    CS --> FM[FoundationModelsAnswerProvider default]
    CS -. optional .-> BYOK[BYOKAnswerProvider]
    CS --> RES{Result}
    RES -->|cited answer| A[Answer message + citation chips]
    RES -->|no record| NR[No-record plain state]
    RES -->|unavailable/failure| ER[Plain error/unavailable state]
    A --> CHIP[Citation chip click]
    CHIP --> OPEN[NSWorkspace opens file URL]
    VM -->|asking/idle| SI[StatusItemController answering state]
```

## UX / behavior rules

### 1) Floating panel under the owl face

- Keep the S1 `KeeperPanel` (`NSPanel`, borderless, resizable, floating, nonactivating style) hosted by `NSHostingView`.
- `StatusItemController` click toggles panel relative to the status-item button.
- `PanelController.positionPanel(relativeTo:)` keeps the panel anchored under the owl button; if unavailable, center near the visible screen top (existing fallback).
- No main window, no Dock icon, no web view.

### 2) Resizable, remembered size

- Keep `.resizable` and `minSize` (320x320). Default 380x460.
- Keep UserDefaults persistence (`keeper.panel.frame`). Restore on launch; save on resize and hide/close.
- Do not reset size on toggle. Size changes apply immediately (no "Apply" button).

### 3) Open and close rules

| Action | Rule |
|---|---|
| Click owl while hidden | Open panel under owl and focus question field. |
| Click owl while visible | Hide panel. |
| Escape | Hide panel. |
| Click away (panel resigns key) | Hide panel. |
| Reopen after click-away hides | Existing 0.25s reopen guard remains to avoid immediate reopen flicker. |
| Question in flight when closing | Do **not** cancel request. Keep `isAnswering` true; keep pending question/answer state in view model. Show answer when panel reopens. |
| App quit | Existing cleanup remains; in-flight answer may be dropped (no persistence requirement in S7). |

D-010 mapping: "Escape key or click away" closes; "A question in flight is not lost..." satisfied by view-model-owned task/state, not by panel visibility.

### 4) Chat input

- Bottom input bar keeps a single-line `TextField` and an Ask button.
- Submit triggers: Return/Enter in field or Ask button.
- While answering: disable Ask/submit, show a small inline "Finding an answer..." state, keep draft cleared or preserved by explicit rule (plan chooses: clear draft on submit; question appears in transcript immediately).
- Empty/whitespace input: no service call; show/keep plain prompt "Ask a question about your files." (local view-model validation mirrors S6 rule).
- Overlong input: cap at `ChatLimits.maxQuestionChars` before calling service; show a small plain note only if truncation happened ("Question shortened to fit Keeper's limit.").

### 5) Answer states

| State | When | UI (plain words) |
|---|---|---|
| Idle / empty | No messages yet | "Ask about a file, a change, or a day." (existing D-009/D-010 line) |
| Asking | Request in flight | User question visible; answer row shows "Finding an answer..." with a subtle native progress indicator. |
| Answered | `ChatService` success | Answer text above citation chips. Citations shown as chips under answer. |
| No record | `ChatFailure.noRecord` | "I couldn't find a record for that on this Mac." and "Keeper only answers from files it has indexed and is allowed to see." (use S6 canonical text). |
| Unavailable / error | Other `ChatFailure` | Show `failure.plainMessage` (already plain). No guessed answer. |

All state copy comes from S6 `ChatFailure.plainMessage` / `NoRecordAnswer` where available to avoid drift.

### 6) Citation chips that open the cited file

- Each answer message renders `citations: [Citation]` as small chips below the answer text.
- Chip label: `"<file name> · <eventDateText>"` (example: `plan-v1.md · 2026-12-10 14:22`). Full path is available as tooltip/accessibility help.
- Chip click action:
  1. Build `URL(fileURLWithPath: citation.path)`.
  2. Call `NSWorkspace.shared.open(url)` on main actor.
  3. If open fails (missing/moved file), show an inline plain message for that answer: "Keeper couldn't open that file. It may have moved." Do not crash; do not guess another file.
- No Finder reveal fallback in S7 unless open fails? (keep simple: open only; failure message is enough.)
- Rendering rules:
  - Deduplicate chips by normalized path + date text.
  - Preserve order from validator result.
  - Cap visible chips to the citations returned (already bounded by retrieval limits; no extra UI cap needed).

### 7) No-record and unavailable states in plain words

| Case | Plain message source |
|---|---|
| No supporting record | `NoRecordAnswer.text` (+ optional detail line `NoRecordAnswer.detail`) |
| Apple Intelligence unavailable | `ChatFailure.foundationModelsUnavailable.plainMessage` |
| Index not ready | `ChatFailure.indexUnavailable.plainMessage` |
| Search unavailable / embedding unavailable | `ChatFailure.searchUnavailable.plainMessage` |
| Store unreadable | `ChatFailure.storeUnavailable.plainMessage` |
| Invalid/uncited model output | `ChatFailure.invalidCitations.plainMessage` ("couldn't answer from your Mac's records") |
| Generic provider failure/timeout | `ChatFailure.providerFailed` / BYOK request failed plain message |

No raw error strings shown to user except where already mapped to plain messages.

### 8) BYOK disclosure surface (S6 seam)

S6 left a seam: `ChatSettings` defaults, `ChatSettings.byokDisclosureText`, Keychain store, BYOK provider with disclosure/HTTPS/key checks, but no UI and no persistent non-secret settings. S7 adds the smallest native surface:

- Add a "Settings" button in the panel footer (near "What Keeper cannot see") opening a small SwiftUI sheet.
- Settings sheet contents (plain words, native controls):
  - Route picker: "On this Mac (Apple Intelligence)" (default) / "My provider (BYOK)".
  - BYOK disclosure text shown inline before enabling BYOK: `ChatSettings.byokDisclosureText` exactly.
  - "I understand" acknowledgment toggle/button required before BYOK can be enabled.
  - Endpoint field (HTTPS URL) and model field.
  - API key secure field: Save key / Remove key / "Key saved in Keychain" status. Never display the stored key back.
  - Plain note: "BYOK is off by default. Keeper sends only the question and selected record chunks to your provider when BYOK is on."
- Persistence:
  - Non-secret settings (route, byokEnabled, byokDisclosureAcknowledged, endpoint, model) in `UserDefaults` via a small `ChatSettingsStore`.
  - Secret key only in Keychain via existing `KeychainBYOKKeyStore`.
- Gating:
  - Cannot enable BYOK without disclosure acknowledged.
  - Cannot select BYOK route without enabled+acknowledged+endpoint valid+key present; show plain reason.
  - Default route remains FM.
- No provider catalog, no Ollama, no cloud sync.

If implementation finds this sheet too large for S7, the minimum acceptable seam is: disclosure text + route status + disabled BYOK controls with plain "coming in settings" copy is **not** acceptable because D-006 requires the choice to be available. The sheet is small and testable; keep it.

## Proposed files (implementation step S7)

| File | Responsibility |
|---|---|
| `app/Keeper/ConversationViewModel.swift` | Expand to chat state machine: draft, messages, asking flag, active task, submit/cancel-safe behavior, mapping `ChatService` results to UI states. |
| `app/Keeper/ConversationView.swift` | Render idle/asking/answer/no-record/error states; answer rows with citation chips; footer settings button; input disabled while asking. |
| `app/Keeper/Chat/ChatSettingsStore.swift` | Persist non-secret `ChatSettings` in UserDefaults; load/save; default off. |
| `app/Keeper/Chat/ChatSettingsView.swift` (or `ConversationSettingsView.swift`) | Small native BYOK/settings sheet with disclosure and Keychain-backed key actions. |
| `app/Keeper/Chat/CitationOpener.swift` | Tiny helper to open cited file paths via `NSWorkspace`; returns success/failure for UI message. |
| `app/Keeper/StatusItemController.swift` | Add answering state visual (dim/normal rule remains; answering uses existing face asset/state hook, no new animation). |
| `app/Keeper/PanelController.swift` | Minimal changes only if needed for focus/reopen/in-flight behavior; preserve close rules and size persistence. |
| `app/Keeper/AppDelegate.swift` | Pass `ChatService` and settings store into panel/view model; keep watcher/index wiring unchanged. |
| `app/KeeperTests/ConversationViewModelChatTests.swift` | State machine tests with fake `ChatService`/provider seam. |
| `app/KeeperTests/ConversationViewCitationTests.swift` | Citation chip model/open action tests (URL/open helper). |
| `app/KeeperTests/PanelControllerTests.swift` | Extend existing tests for in-flight close/reopen behavior where feasible. |
| `app/KeeperTests/ChatSettingsStoreTests.swift` | Defaults, round-trip, BYOK-off-default, no secret stored. |
| `app/KeeperTests/ChatSettingsViewModelTests.swift` (if extracted) | Disclosure/enable/key-present gating rules. |
| `app/KeeperTests/StatusItemControllerTests.swift` (only if needed) | Answering/paused state mapping without animation. |

Files may be adjusted during implementation, but no new app subsystems outside Chat/Panel wiring.

## Data/UI model changes

```swift
struct ConversationMessage: Identifiable, Equatable {
    enum Role { case user, keeper }
    enum Kind { case normal, noRecord, failure, unavailable }
    let id: UUID
    let role: Role
    let text: String
    let citations: [Citation]
    let kind: Kind
}
```

View model state (shape):
- `draft: String`
- `messages: [ConversationMessage]`
- `isAnswering: Bool`
- `pendingQuestionID: UUID?`
- `activeTask: Task<Void, Never>?` (not cancelled on panel hide)
- `lastInlineNotice: String?` (for truncation/open-file failure)

`ChatService` seam for tests:
- introduce a small protocol `ChatAnswering` with `func answer(question:) async -> Result<ChatAnswer, ChatFailure>` and make `ChatService` conform. No behavior change.

## In-flight / close behavior detail

This is the key D-010 edge:

1. User submits question.
2. View model appends user message, sets `isAnswering=true`, starts `Task`.
3. User presses Escape or clicks away: panel hides; task continues.
4. `StatusItemController` shows answering state while `isAnswering` is true.
5. Task completes: view model appends answer/no-record/failure message, sets `isAnswering=false`, status item returns to normal/paused state.
6. User reopens panel: transcript already contains answer.

No queue of multiple questions in S7. If a question is in flight, submit is disabled.

## Light and fast limits

| Limit | Value | Source/owner |
|---|---:|---|
| Max question length | 500 chars (`ChatLimits.maxQuestionChars`) | S6 constant; S7 enforces in UI before call |
| Retrieved chunks / context / answer bounds | 6 chunks, 6k chars, ~120 words | S6 constants; no widening |
| Active questions | 1 at a time | S7 view model |
| Request timeout | 15s FM / 20s BYOK | S6 service/provider |
| Panel open/close | No network/index work on open; open renders existing state only | S7 |
| Citations rendered | Only validated citations returned by S6 | S6 validator |
| Open file action | One `NSWorkspace.open` per click; no retries | S7 |
| Settings persistence | UserDefaults for non-secrets only; Keychain for key | S7/S6 seam |
| Logging | No question/answer/chunk/key logging added in S7 | S7 |

## Failure states

| Failure | User sees | Recovery |
|---|---|---|
| Empty question | "Ask a question about your files." | Type a question. |
| No supporting record | No-record plain text (+ detail) | Ask differently after relevant files are indexed/allowed. |
| Apple Intelligence unavailable | FM unavailable plain message | Use BYOK if desired. |
| BYOK off/misconfigured/missing key/disclosure missing | Corresponding `ChatFailure` plain message | Open Settings sheet. |
| BYOK endpoint invalid/not HTTPS | Invalid endpoint plain message | Fix endpoint. |
| BYOK provider/network error | BYOK request failed plain message | Try again later / check provider. |
| Index not ready | Index unavailable plain message | Wait for indexing. |
| Search/embedder unavailable | Search unavailable plain message | Keep app running; check index/model assets. |
| Store unreadable | Store unavailable plain message | Reopen app; check local store. |
| Invalid/uncited model output | "Keeper couldn't answer from your Mac's records." | Ask again; no guessed answer shown. |
| Citation file missing/moved | "Keeper couldn't open that file. It may have moved." | File may have moved outside indexed record. |

## Tests

| Part | Test |
|---|---|
| Panel basics (existing) | Panel is borderless/resizable/floating; size persists/restores; Escape closes; resign-key closes. |
| Open/close toggle (existing + extend) | Toggle shows/hides under status item; reopen guard still prevents flicker. |
| In-flight close | Submitting starts async answer; hiding panel does not clear answering state or messages; answer appears after completion while hidden; reopening shows answer. |
| Chat input | Empty/whitespace does not call service; valid submit clears draft, appends user message, disables submit while asking. |
| Answered state | Fake service success renders answer text and citation chips in order. |
| Citation chip open | Chip action calls opener with citation path; missing file returns plain failure notice; no crash. |
| No-record state | `ChatFailure.noRecord` renders canonical plain no-record text/detail; no citations. |
| FM unavailable state | `ChatFailure.foundationModelsUnavailable` renders plain unavailable message. |
| BYOK disclosure/settings | Default settings are BYOK off, disclosure not acknowledged; cannot enable/select BYOK without disclosure+key+valid HTTPS endpoint; disclosure text matches `ChatSettings.byokDisclosureText`; key save/remove uses Keychain seam only. |
| Failure states | Each mapped `ChatFailure` renders its plain message; no raw internal error shown. |
| Light/fast limit | Question over 500 chars is truncated/capped before service call; only one in-flight request allowed. |
| Status item answering state | Asking sets answering indicator/state; completion restores normal/paused state. |
| Regression | Existing S1-S6 tests remain green. |

Test style: XCTest with fakes (`FakeChatAnswering`, fake citation opener, fake key store, in-memory defaults). No real Apple Intelligence, no real network, no real Keychain in unit tests.

## Build and test commands (implementation step)

```bash
# Build (no signing, local debug)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

Run from repo root: `/Volumes/Bolt-SD/Projects/Labs/keeper`.

## Smoke check (manual, implementation step)

1. Launch app. Click owl: panel opens under owl. Click away/Escape closes. Reopen: same size.
2. Resize panel, quit/relaunch, reopen: size restored.
3. Ask a question with known indexed supporting file: "Finding an answer..." appears, then answer with citation chips.
4. Click citation chip: cited file opens.
5. Close panel while question is in flight: reopen later and confirm answer is present (not lost).
6. Ask for missing/nonsense record: plain no-record message, no guessed answer.
7. Force FM unavailable path (simulate unavailable provider): plain unavailable message.
8. Open Settings: see BYOK disclosure text; BYOK off by default; cannot enable without disclosure; key save/remove uses Keychain.
9. Enable BYOK with invalid/missing config: plain failure states.
10. Confirm no S8/S9/ES/git/telemetry surfaces appear.

## Manager review pass

- **Product fit:** S7 delivers the D-010 chat surface on top of existing S1+S6 work: one click to panel, one question, one grounded answer, visible citations.
- **Trust:** No new data route. Default remains on-device FM. BYOK remains optional/off by default with plain disclosure and Keychain-only secret.
- **Scope control:** No S8/S9/S10. No Ollama. No cloud sync/telemetry. No transcript-history system. No index/schema changes.
- **UX risk:** The main risk is confusing failure states; plan resolves this by using S6 plain-language failures as the single source of copy.
- **D-010 edge:** In-flight close/reopen is explicitly covered (state owned by view model, not panel visibility).

## Engineer review pass

- **State ownership:** `ConversationViewModel` owns conversation + in-flight task; `PanelController` owns window visibility only. This prevents lost answers on close.
- **Concurrency:** Answer task runs off main actor for service call; UI mutations hop to `@MainActor`. One in-flight request max; no cancellation on hide.
- **No logic duplication:** S7 calls `ChatService`; it does not reimplement retrieval, grounding, citation validation, or route rules.
- **Citation safety:** Render only structured citations returned by validated `ChatAnswer`. Chip open uses normalized local file URL; failure is surfaced plainly.
- **BYOK seam:** Settings store persists only non-secrets. Key uses existing `BYOKKeyStore` (Keychain in prod, in-memory fake in tests). Disclosure text is reused from `ChatSettings`.
- **Performance:** No work on panel open. One request at a time. Existing S6 caps/timeouts remain.
- **Testability:** Introduce `ChatAnswering` protocol for `ChatService` to allow deterministic fake results; citation opener behind small protocol/helper.
- **Regression risk:** Keep S1 panel tests and S6 chat tests green; add focused view-model tests rather than brittle UI snapshot tests.

## Open questions (confirm before implementation)

1. **In-flight cancellation policy:** D-010 says "question in flight is not lost" when panel closes. Plan assumes close does not cancel. Should explicit app quit also attempt to preserve nothing (current assumption) or cancel cleanly? (Recommend: no persistence, just clean cancel on terminate.)
2. **Answering indicator on owl:** D-009 allows motion at work but S10 owns motion polish. Plan uses existing still-state hook (`StatusItemController` state) without new animation. Confirm this is enough for S7.
3. **Citation chip click behavior when file moved:** plan shows plain inline error. Confirm no "Reveal in Finder" fallback in S7.
4. **Settings surface size:** plan uses a small sheet from panel footer. Confirm this is acceptable (native, no new window, no S10 polish).

## Done when (implementation step)

- Owl click opens the native floating panel under the owl; Escape/click-away closes it; panel is resizable and remembers size.
- Asking a question shows asking state, then a grounded answer or plain no-record/unavailable/error state.
- Citation chips render file name + date and open the cited file.
- No-record and unavailable states use plain S6/D-006 wording; no guessed answers.
- Closing panel during an in-flight question does not lose the answer.
- BYOK surface shows disclosure and keeps BYOK off by default; key stored only in Keychain.
- No S8/S9/S10/cloud sync/telemetry/Ollama scope added.
- Tests and smoke checks pass; board moved with proof.
