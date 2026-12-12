# S15 plan: end-to-end test of every Keeper state

| Field | Value |
|---|---|
| Card | S15 |
| Status | Running |
| Date | 12 Dec 2026 |
| Rests on | S14, D-008, D-009, D-012, installed `/Applications/Keeper.app` |
| Goal | Prove every chat state and every required surface with real evidence. A fail stays a fail. |

## Scope (in)

- Run full test suite (S5 route) and report exact counts.
- Cover every chat state with proof: idle empty, asking/loading, answered with citation chips, no-record, model unavailable, error, paused, first-run permission ask, indexing.
- Cover full path: file change in watched folder -> watcher record -> index chunk -> question -> answer with file+date citation -> chip opens the file.
- Cover surfaces: Dock icon + menu bar owl standing on launch, Dock click opens full history window, owl click opens transparent floating messages, Settings sidebar with all four panes, close full window leaves Dock and owl standing, one Keeper.app only.
- Cover BYOK off by default with disclosure, and check Answering field hint/layout.
- Screenshot every state under `docs/design/shots/e2e/`.
- Fix "Answering field hints standing inside the fields" layout flaw only if it stands.

## Proof method (per state)

| State / surface | How forced | Proof type | Pass criteria |
|---|---|---|---|
| Idle empty (floating) | Launch /Applications/Keeper.app, open floating panel (new conversation, no messages) | real screenshot + test | Empty prompt "Ask about a file..." visible; no messages |
| Asking/loading | Trigger question in real app and capture mid-flight (AppleScript send + timed screencapture) OR render via isolated harness if timing misses; also covered by view-model tests | screenshot + test | "Finding an answer..." + spinner visible; send disabled |
| Answered with citation chips | Ask a question matching indexed local record in running app | real screenshot + DB/index evidence | Keeper answer shown with file+date citation chip(s) |
| No-record | Ask a nonsense question with no matching evidence | real screenshot + test | "I don't have a record of that." message, focus-question action |
| Model unavailable | Set BYOK route to invalid/unavailable config (or use test forcing) and ask; also unit-test proof | screenshot/test | Plain unavailable message, Open Settings action |
| Error | Force provider/search error path (test) and/or provoke by making BYOK endpoint invalid+enabled then asking | screenshot/test | Plain error message, Try again action |
| Paused | Set paused/no-access/no-picked-folders state; screenshot pause banner | real screenshot + test | Pause banner with plain line + one clear action |
| First-run permission ask | Fresh-defaults debug launch / permission window controller test + screenshot of permission view | test + screenshot | Permission ask screen shown before watch starts |
| Indexing | Trigger indexing work and capture status (or set indexing state in real UI) | screenshot/test | "Indexing recent changes..." visible |
| Dock + menu bar standing on launch | Launch /Applications/Keeper.app, inspect process activation policy + status item presence | command proof + screenshot | LSUIElement not true; regular activation; status item exists |
| Dock click opens full window | AppleScript activate/reopen app | command proof + screenshot | Full window visible |
| Owl click opens floating messages | Click status item / toggle panel | screenshot | Transparent floating message surface visible |
| Settings sidebar + 4 panes | Open Settings, select Permission/Folders/Privacy/Answering | 4 screenshots | Sidebar present; each pane renders native grouped form |
| Close full window leaves Dock + owl standing | Close window then verify app still running + status item + reopen | command proof | App process alive; menu bar item still present |
| One Keeper.app only | `ps` / `mdfind` / path check | command proof | Only /Applications/Keeper.app running |
| BYOK off by default with disclosure | Read settings pane + test | screenshot + test | BYOK off, disclosure text visible |
| Answering field hints inside fields | Inspect screenshot; fix only if layout flaw stands | screenshot + code check | Labels/fields aligned natively; no broken overlap |

## Full-path proof (required)

1. Create a temp file in a watched folder (Desktop/Documents scope used by app policy).
2. Confirm watcher/store recorded a change (`events` row).
3. Confirm index contains chunks for that file.
4. Ask Keeper a question naming that file.
5. Confirm answer contains citation with file name + date.
6. Click/open citation path and confirm target file exists / opens.

## Commands (planned)

```sh
# tests (S5 route)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/opencode/keeper-dd CODE_SIGNING_ALLOWED=NO build-for-testing
ln -sf ../MacOS/Keeper.debug.dylib /tmp/opencode/keeper-dd/Build/Products/Debug/Keeper.app/Contents/PlugIns/KeeperTests.xctest/Contents/Frameworks/Keeper.debug.dylib
xcrun xctest /tmp/opencode/keeper-dd/Build/Products/Debug/Keeper.app/Contents/PlugIns/KeeperTests.xctest
```

## Risk / honesty notes

- First-run permission ask on the already-installed app would reset real state; prefer fresh-default debug launch for that screenshot.
- "Asking/loading" is transient; capture is best-effort real screenshot plus deterministic test proof.
- S9 remains external gate; no level-C claim.
- A fail stays a fail in the final report.
