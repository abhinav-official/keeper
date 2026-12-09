# Keeper, Plan v1
Locked by Abhinav, 8 Dec 2026, in the Brainstorm chat.

## The one line
Keeper sits on your Mac, watches every file change at the root level, and answers from your own Mac, with the file and the date cited.

## What it is
- A native macOS menu bar app. Swift, native controls only.
- It watches the file system at the deepest level the system allows, so a change from any app is seen, even a temp file write.
- It records each change: path, time, size change, and the app that wrote it, where the system names it.
- It takes a system snapshot every 5 minutes: RAM use, CPU use, disk free, top apps.
- It reads git commits inside watched project folders.
- All records and the index live in one local SQLite file on the Mac.
- Chat answers come from the records only. Each answer cites the file and the date.
- BYOK: the user brings any API key or a local Ollama model. The key never leaves the Mac. No data leaves the Mac by default.

## Honest limits, stated in the app
- Full Disk Access is a user grant in System Settings. Keeper asks once, in plain words.
- SIP (System Integrity Protection) keeps some system paths closed. Keeper names what it cannot see. It never claims full sight.
- Watch scope v1: the home folder, project folders, and temp folders. Pure noise paths (browser cache churn) are recorded as counts, not as content.

## Design doctrine, MacPaw form
- Native stack: SwiftUI and AppKit, system font, vibrancy, dark mode, Apple icon grid.
- One job: the Mac remembers, you ask. Nothing else in v1.
- A face in the menu bar: still at rest, in motion while indexing or answering.
- Sound only where a user expects it. Motion smooth and native, never decorative noise.
- States are designed, not left over: first run, permission ask, indexing, idle, answering, no result, error, paused.
- Empty states carry one plain line and one clear action.
- Design for every user and the extreme case. Sell to one target: a Mac owner who loses work in his own machine.

## Build phases
1. Plan and skeleton: menu bar app, the face, the chat window, the states.
2. Watcher and store: FSEvents at root scope, SQLite records, system snapshots.
3. Index and chat: local embeddings, retrieval, cited answers, BYOK and Ollama paths.
4. Polish: motion, sound, empty states, permission flow.
5. Abhinav manual check. Then connectors (mail, calendar, apps) as a later phase, never in v1.

## Proof value
- A shipped end user LLM product, the open gap in Abhinav's record.
- RAG at full quality: private corpus, live change data, cited answers.
- Open source, in heartlock form: one job, one line, his name on it.

## Decision updates

- 9 Dec 2026, D-006: the chat default is Apple Foundation Models on the Mac. BYOK is an optional upgrade. Ollama is not a v1 route. Phase 3 reads with this change.
