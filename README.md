# 🦉 Keeper

Keeper sits on your Mac, watches file changes, and answers from your own Mac. Each answer cites the file and the date.

> **Beta (v0.1.0-beta).** Keeper works, but it is still in beta. Read the limits below before you trust it with important work.

## Screenshots

| Full window (light) | Full window (dark) |
|---|---|
| ![Keeper full window light](docs/design/shots/s18/s18-full-window-light.png) | ![Keeper full window dark](docs/design/shots/s18/s18-full-window-dark.png) |

| Mini window (light) | Settings (light) |
|---|---|
| ![Keeper mini window light](docs/design/shots/s18/s18-mini-light.png) | ![Keeper settings light](docs/design/shots/s18/s18-settings-light.png) |

More shots: [mini dark](docs/design/shots/s18/s18-mini-dark.png), [settings dark](docs/design/shots/s18/s18-settings-dark.png).

## What Keeper does

1. A native macOS menu bar app (Swift, SwiftUI, AppKit). Native controls only.
2. Watches file changes on your Mac and keeps a local record (path, time, size change).
3. Keeps one local SQLite file for records and the search index. No data leaves your Mac by default.
4. Answers come from your records only. Each answer cites the file and the date. If there is no record, Keeper says so.
5. Default model: Apple Intelligence on your Mac. BYOK (bring your own key) is optional.

## Honest limits (beta)

- **Level B only (FSEvents).** Keeper sees that a file changed, when it changed, and its size change. It does **not** know which app wrote the file yet.
- **No writing app name yet.** The app-name feature (level C, Endpoint Security) needs Apple approval. Until that happens, Keeper stays at level B and says so plainly.
- **Full Disk Access is a one-time grant.** Keeper asks once, in plain words. You can say no and pick specific folders instead.
- **SIP keeps some system paths closed.** Keeper names what it cannot see. Keeper never claims full sight.
- **Apple Intelligence is the default model.** It works on supported Macs with Apple Intelligence turned on. BYOK is optional if you want to use your own key.
- **Beta label.** Expect rough edges. Please report issues.

## Install (beta)

1. Download `Keeper-0.1.0-beta.zip` from the [latest GitHub release](https://github.com/abhinav-official/keeper/releases/tag/v0.1.0-beta).
2. Unzip it.
3. Move `Keeper.app` to `Applications`.
4. First time: right-click `Keeper.app` and choose **Open** (the app is ad-hoc signed, not notarized).
5. Grant Full Disk Access when Keeper asks, or pick the folders you want Keeper to watch.

## Docs

1. Plan v1: [docs/plan-v1.md](docs/plan-v1.md)
2. Repo map: [docs/diagrams/repo-map.md](docs/diagrams/repo-map.md)
3. Decisions: [docs/decisions](docs/decisions/)
4. S16-S19 beta plan: [docs/plans/S16-S19-beta-plan.md](docs/plans/S16-S19-beta-plan.md)

## Repo order

The root holds three files only: README.md, heart.lock and .gitignore. Each other file lives in a named folder, by kind: docs, and later code folders as the build grows.
