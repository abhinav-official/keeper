# Keeper repo map

One map for the whole repo. Each box links to its decision file. A decision file holds its own diagram and its score table.

```mermaid
flowchart TD
    K[Keeper: the Mac remembers, you ask] --> T[D-002: OS level target]
    K --> C[Core system]
    K --> U[User face]

    C --> W[D-003: Watcher at root scope]
    C --> S[D-004: Store, one SQLite file]
    C --> I[D-005: Index and embeddings]
    C --> G[D-007: Git commits in project folders]
    C --> P[D-008: Permission and SIP limits]

    U --> F[D-009: Menu bar face and states]
    U --> H[D-006: Chat, citations, BYOK and Ollama]
    U --> N[D-010: Chat interface, floating panel]

    T --> W
    W --> S
    S --> I
    I --> H
    G --> S

    M[D-001: Diagram tool, Mermaid] --> T
    M --> W
    M --> S
    M --> I
    M --> H

    click M "../decisions/D-001-diagram-tool.md" "D-001 decision file"
    click T "../decisions/D-002-os-level-target.md" "D-002 decision file"
    click W "../decisions/D-003-watcher-record.md" "D-003 decision file"
    click S "../decisions/D-004-store.md" "D-004 decision file"
    click I "../decisions/D-005-index-embeddings.md" "D-005 decision file"
    click H "../decisions/D-006-chat.md" "D-006 decision file"
    click G "../decisions/D-007-git-read.md" "D-007 decision file"
    click P "../decisions/D-008-permissions.md" "D-008 decision file"
    click F "../decisions/D-009-menu-bar-face.md" "D-009 decision file"
    click N "../decisions/D-010-chat-interface.md" "D-010 decision file"
```

## Links

Mermaid click works in some renderers. This list always works.

| ID | Decision | Status | File |
|---|---|---|---|
| D-001 | Diagram tool | Locked | [D-001-diagram-tool.md](../decisions/D-001-diagram-tool.md) |
| D-002 | OS level target | Locked | [D-002-os-level-target.md](../decisions/D-002-os-level-target.md) |
| D-003 | Watcher record model | Locked | [D-003-watcher-record.md](../decisions/D-003-watcher-record.md) |
| D-004 | Store shape and write safety | Locked | [D-004-store.md](../decisions/D-004-store.md) |
| D-005 | Index and embeddings | Locked | [D-005-index-embeddings.md](../decisions/D-005-index-embeddings.md) |
| D-006 | Chat answer route | Locked | [D-006-chat.md](../decisions/D-006-chat.md) |
| D-007 | Git read depth | Locked | [D-007-git-read.md](../decisions/D-007-git-read.md) |
| D-008 | Permission ask and sight limits | Locked | [D-008-permissions.md](../decisions/D-008-permissions.md) |
| D-009 | Menu bar face and states | Locked | [D-009-menu-bar-face.md](../decisions/D-009-menu-bar-face.md) |
| D-010 | Chat interface | Locked | [D-010-chat-interface.md](../decisions/D-010-chat-interface.md) |
| D-011 | Project state board | Locked | [D-011-board.md](../decisions/D-011-board.md) |
| Board | Live project state | Live | [BOARD.md](../BOARD.md) |

## How a decision joins the map

1. We take one decision at a time.
2. The decision gets one diagram in its own file.
3. The scores go in the same file.
4. Abhinav locks the decision.
5. This map gains the link in the same commit.
