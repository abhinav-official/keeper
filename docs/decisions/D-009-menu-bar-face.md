# D-009: Menu bar face and states

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | What sits in the menu bar, and how does it show the app state? |
| Choice | Option A: an owl face icon, still at rest, in motion while indexing or answering |

## Diagram

```mermaid
flowchart TD
    M[Owl face in the menu bar] --> R[At rest: still]
    M --> I[Indexing: in motion]
    M --> A[Answering: in motion]
    M --> P[Paused or no grant: dim]
    M --> E[Error: still, with a badge]
    R --> C[Click opens the chat panel]
    I --> C
    A --> C
    P --> C
    E --> C
```

## The rules

1. The menu bar holds one owl face icon. At rest it is still. While the app indexes or answers, it is in motion.
2. A click on the face opens the chat panel. No other surface opens from the menu bar in v1.
3. The states are designed, not left over: first run, permission ask, indexing, idle, answering, no result, error, paused. Each state has its face form or its panel form.
4. Motion obeys the system reduce motion setting. With reduce motion on, state shows as a still form change, never as motion.
5. Sound plays only where a user expects it. The face makes no sound at state change.
6. Empty states carry one plain line and one clear action.

## Scores

Five brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80. Grok gave no scores: its free tier limit blocked the run on 9 Dec 2026.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | A: Owl face, still at rest, in motion at work | 66.8 | 5 of 5 |
| 2 | B: Plain icon, status dot | 58.4 | 0 of 5 |
| 3 | D: Owl face, plus a live activity popover | 55.8 | 0 of 5 |
| 4 | C: Text label, status word | 54.2 | 0 of 5 |

Brains: three internal agents, Gemini, ChatGPT. The two Chrome brains ran in Abhinav's Chrome on 9 Dec 2026.

## Reason

1. The face is the brand. A plain icon scores low on brand in every table.
2. Motion at work only gives state at a glance, with no feed and no noise.
3. The popover feed lost on distraction and build weight in all tables.

## Limits

1. Motion can distract some users. The reduce motion rule above covers the hard case, and motion stays small and slow.
2. Face art needs design work before the build. Excalidraw sketches are the side tool, per D-001.
