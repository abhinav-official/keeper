# D-010: Chat interface

| Field | Value |
|---|---|
| Status | Locked |
| Date | 10 Dec 2026 |
| Question | What form does the chat take when the user clicks the owl? |
| Choice | Option A: a native floating chat panel under the owl, with a resizable panel |

## Diagram

```mermaid
flowchart TD
    O[Owl click] --> P[Floating panel opens under the owl]
    P --> Q[Question field]
    Q --> A[Answer, with file and date chips]
    A -->|Chip click| F[The file opens]
    P --> R[User drags the edge: the panel grows]
    P -->|Escape key or click away| X[Panel closes]
```

## The rules

1. A click on the owl opens one native floating panel under the owl. No web view. Native controls only.
2. The panel holds one conversation view: question field at the bottom, answers above it.
3. The panel is resizable. The user drags an edge and the panel grows or shrinks. The app keeps the last size.
4. Each answer carries its citations as small chips under the answer text. A chip shows the file name and the date. A chip click opens the file.
5. The panel closes with the Escape key or a click away. A question in flight is not lost: the face shows the answering state, per D-009, and the answer waits in the panel.
6. The panel shows the designed states: idle, answering, no result, error. The no result state carries one plain line and one clear action, per D-009.

## Scores

Six brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | A: Native floating panel under the owl | 70.8 | 6 of 6 |
| 2 | D: Panel, plus a full window mode | 64.5 | 0 of 6 |
| 3 | B: Full chat window, with history sidebar | 62.5 | 0 of 6 |
| 4 | C: Menu bar popover chat | 59.8 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. The three Chrome brains ran in Abhinav's Chrome on 10 Dec 2026. Grok gave no pick line and no limits; its rank row named A. Gemini tied B and C at rank 3. ChatGPT tied B and D at rank 2. Grand means use the totals.

## Reason

1. Speed to ask is the product feel: one click, one field, one answer.
2. Chips keep the citation rule from D-006 visible and one click from the file.
3. One surface stays light. Two surfaces cost build time and sync work in every table.

## Limits

1. Long answers feel cramped in a small panel. The resizable rule answers this: the user grows the panel, and the app keeps the size.
2. No history sidebar in v1. Past answers live in the store, and a later decision can add a history view.
