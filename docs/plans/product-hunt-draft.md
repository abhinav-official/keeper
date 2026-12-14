# Product Hunt draft — Keeper v0.1.0-beta

Status: Draft only. Do not post. Abhinav taps publish.

## Tagline (pick one)

- Your Mac remembers. Keeper finds it.
- Ask your Mac what changed. Get the file and the date.

## Short description (240 chars max)

Keeper is a native macOS menu bar app that watches file changes on your Mac and answers your questions with citations (file + date). Local-first, Apple Intelligence by default, BYOK optional. Beta.

## Description

Keeper sits on your Mac, watches file changes, and answers from your own Mac.

Ask things like "what did I change yesterday?" or "where is the file I worked on this morning?" Keeper answers from its local record and cites the file and the date. If it has no record, it says so.

**What you get**
- Native macOS menu bar app (Swift/SwiftUI/AppKit). No Electron.
- Local-first: one SQLite file on your Mac. No data leaves your Mac by default.
- Answers cite the file and the date.
- Apple Intelligence by default. Bring your own key (BYOK) is optional.

**Honest beta limits**
- Level B only (FSEvents): Keeper sees that a file changed, when, and its size change. It does not know which app wrote the file yet.
- No writing app name yet (needs Apple Endpoint Security approval).
- Full Disk Access is a one-time grant (you can pick specific folders instead).
- Some system paths stay closed by SIP; Keeper names what it cannot see.

Beta (v0.1.0-beta). Built for people who want a plain, local memory of their Mac.

## First comment (maker)

Hi Product Hunt — I’m Abhinav, maker of Keeper.

I built Keeper because I kept losing track of what I changed on my Mac and when. I wanted a small, native app that could answer "what did I work on?" with real proof: the file and the date.

Keeper is local-first. Your records stay in one SQLite file on your Mac. By default nothing leaves your Mac. Apple Intelligence is the default model, and you can bring your own key if you want.

This is a beta, and I want to be plain about the limits: right now Keeper is at level B (FSEvents). It sees that a file changed, when, and the size change — but it does not know which app wrote the file yet. The app-name feature needs Apple Endpoint Security approval. Keeper also asks for Full Disk Access once (you can pick folders instead), and some system paths are closed by macOS.

I’d love feedback on: the answers (are the citations useful?), the mini/full window flow, and what you’d want Keeper to remember next.

## Gallery shot list (use S18 shots)

1. `docs/design/shots/s18/s18-full-window-light.png` — Full window (light), chat with citations.
2. `docs/design/shots/s18/s18-full-window-dark.png` — Full window (dark).
3. `docs/design/shots/s18/s18-mini-light.png` — Mini floating window (light).
4. `docs/design/shots/s18/s18-mini-dark.png` — Mini floating window (dark).
5. `docs/design/shots/s18/s18-settings-light.png` — Settings (light), permissions/model.
6. `docs/design/shots/s18/s18-settings-dark.png` — Settings (dark).

Optional: `docs/design/shots/s13-dock-menubar.png` for menu bar/Dock context.

## Topics / tags (suggested)

macOS, Productivity, Privacy, Developer Tools, Artificial Intelligence

## Link

https://github.com/abhinav-official/keeper/releases/tag/v0.1.0-beta
