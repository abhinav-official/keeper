# 🦉 Keeper

Keeper sits on your Mac, watches every file change at the root level, and answers from your own Mac, with the file and the date cited.

## Status

Init. Plan phase. No app code yet.

## Target

1. A native macOS menu bar app. Swift, SwiftUI and AppKit. Native controls only.
2. A watcher at the deepest level the system allows. A change from any app is seen, even a temp file write.
3. One local SQLite file holds all records and the index. No data leaves the Mac by default.
4. Chat answers come from the records only. Each answer cites the file and the date.
5. BYOK: any user API key, or local Ollama at zero cost. The key never leaves the Mac.

## Honest limits

1. Full Disk Access is a one time user grant. Keeper asks once, in plain words.
2. SIP keeps some system paths closed. Keeper names what it cannot see. Keeper never claims full sight.
3. Connectors come later. V1 has no mail, calendar or app connectors.

## Docs

1. Plan v1: [docs/plan-v1.md](docs/plan-v1.md)
2. Repo map, with links to each decision: [docs/diagrams/repo-map.md](docs/diagrams/repo-map.md)
3. Decisions: [docs/decisions](docs/decisions/)

## Repo order

The root holds three files only: README.md, heart.lock and .gitignore. Each other file lives in a named folder, by kind: docs, and later code folders as the build grows.

## Working rules

1. Core level first. One decision at a time.
2. Each decision gets one diagram and one score table, in ASD-STE100.
3. Plan first via gstack. Review the plan, then implement.
4. One PR per step. Nothing direct to main after the init commit.
5. Test each PR: typecheck, lint, test suites.
