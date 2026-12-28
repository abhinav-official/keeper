# Changelog

All notable changes to Keeper. Format: highlights first, grouped changes after, like Immich releases.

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
