# Changelog

All notable changes to Keeper. Format: highlights first, grouped changes after, like Immich releases.

## Unreleased

### Added
- M1 real-model gate: dev/holdout eval, citation split, zero-fabrication check, cold/warm latency, machine results in docs/eval/m1-results.json.
- Eval now compiles the shipped PromptBuilder; burned holdout rotated to dev, fresh holdout gated first run; scorer stricter, gates unchanged.

### Fixed
- Test runner hang: libonnxruntime now embedded in Keeper.app/Contents/Frameworks, source-tree rpath removed; scripts/test.sh adds a hard timeout.
- No-record answers with curly apostrophes or a stray citation now normalize cleanly, with no citation chip.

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
