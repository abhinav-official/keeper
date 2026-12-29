# Changelog

All notable changes to Keeper. Format: highlights first, grouped changes after, like Immich releases.

## v0.3.4 - 2026-12-29

### Highlights

- Common questions now survive typos: "Wo are you?" answers as identity, not no-record.

### Fixed

- Exact-match routing missed typo and variant forms ("Wo are you?", "Whst can you do?", "help me", "are you private", "how do I use this"). Short common questions now match with up to two typo edits. File questions still go to retrieval.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.3.3...v0.3.4

## v0.3.3 - 2026-12-29

### Highlights

- Common questions answer properly: who are you, what can you do, privacy, and how to use Keeper.

### Fixed

- "Who are you?" fell into file retrieval and came back as a false no-record with stray citations. "What can you do?" answered from README chunks, garbled. Both now answer directly, no retrieval, no model call, no citations.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.3.2...v0.3.3

## v0.3.2 - 2026-12-28

### Highlights

- Owl icon sits outside mini chat window. Window is invisible, transparent, integrated, scroll capture stays.
- App version in Info.plist now follows MARKETING_VERSION.

### Fixed

- Clear panel background let window server pass gap scroll to Chrome behind. Capture alpha 0.01 on panel background defines shape, no visible box.
- Installed app reported version 0.1.0 while release was v0.3.1.
- RA fix-first gaps closed: boundary click, worst-backdrop contrast, and VoiceOver tree proofs. Floating secondary text now passes AA. Evidence in docs/design/V032-EVIDENCE.md.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.3.1...v0.3.2

## v0.3.1 - 2026-12-28

### Highlights

- Mini panel is translucent with a 0.15 shade over the whole frame.
- Scroll between chats stays in Keeper. It no longer scrolls Chrome behind.

### Fixed

- Clear gaps in the mini panel passed scroll and clicks through to the app behind. Every panel pixel now carries shade, and scroll in gaps stops at the panel.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.3.0...v0.3.1

## v0.3.0 - 2026-12-28

### Highlights

- M2 UI polish: accent and warning text now pass WCAG AA 4.5:1 in light and dark.
- Mini and full window match: same bubble, send button, banner, citations.
- Destructive actions ask first. Keyboard and VoiceOver paths are named in docs/M2-UI-SPEC.md.

### Fixed

- Dark accent text was 2.52:1, now 6.83:1. Light warning text was 2.20:1, now 5.02:1.
- Full window user bubble used system accent, now Keeper blue like mini.
- Remove folder, exclusion, API key, and delete conversation confirm first.
- Save key and Remove key disable in the wrong state no longer.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.2.0...v0.3.0

## v0.2.0 - 2026-12-28

### Highlights

- M1 real-model gate PASS: 55/55, holdout 12/12, zero fabrication, zero timeouts.
- Citation, no-record, and adversarial scores reported separately, each 100%.
- Records are data, never instructions: prompt-injection sentences are stripped.

### Added

- Dev/holdout eval with kind split, per-request 15s timeout, cold/warm latency, machine results in docs/eval/m1-results.json.
- Evidence pack docs/eval/M1-EVIDENCE.md: test-count reconciliation, screenshots, overflow, empty index, timed requests.

### Fixed

- Test runner hang: libonnxruntime now embedded in Keeper.app/Contents/Frameworks, source-tree rpath removed; scripts/test.sh adds a hard timeout.
- No-record phrasing, curly apostrophes, stray or invalid citation markers normalize cleanly; chips point at real records only.
- Context total cap now includes the first chunk; slow providers time out fast.

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.1.2...v0.2.0

## v0.1.2 - 2026-12-28

### Highlights

- README badges in Keeper accent #3B5A99, from KeeperTheme.swift.
- App marketing version now matches the release version.

### Documentation

- docs: product colour badges

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.1.1...v0.1.2

## v0.1.1 - 2026-12-28

### Highlights

- README in Immich style: highlights, badges, changelog and release links
- First proper changelog

### Documentation

- docs: Immich-style README header, highlights, install link
- docs: add CHANGELOG.md

**Full Changelog**: https://github.com/abhinav-official/keeper/compare/v0.1.0-beta...v0.1.1

## v0.1.0 - 2026-12-14

### Highlights

- First public beta
- Native macOS menu bar app with full and mini windows
- Answers cite file and date, 235 tests

### Features

- feat: FSEvents file watching with local SQLite index
- feat: Apple Intelligence answers, BYOK optional
- feat: theme, polish, screenshots

Note: tagged v0.1.0-beta at launch. From v0.1.1, release titles use vX.Y.Z only.
