# D-011: Project state board

| Field | Value |
|---|---|
| Status | Locked |
| Date | 10 Dec 2026 |
| Question | Where does the project state live, so any agent knows at once what is done, what runs, and what is next? |
| Choice | Option A: one BOARD.md file in the repo, filled before any code |

## Diagram

```mermaid
flowchart TD
    AG[Any agent opens the repo] --> HL[Read heart.lock]
    HL --> BD[Read docs/BOARD.md: the NOW block]
    BD --> DC[Read the decision file for the card]
    DC --> WK[Work on one card]
    WK --> MV[Move the card in the same commit]
    MV --> PF[Proof in the card: commit and test result]
```

## The rules

1. The board is one file, docs/BOARD.md. It holds a NOW block at the top and five columns: Backlog, Next, Doing, Review, Done.
2. The NOW block holds five lines max: current step, next step, any block, last proof, last update date.
3. One card per build step. A card holds the step name, the decision files it rests on, its state and its proof.
4. Read rule: an agent reads heart.lock, then BOARD.md, then the decision file for its card, before it touches code.
5. Write rule: the agent moves its card in the same commit as its work. No card move, no done claim.
6. One card in Doing at a time. This keeps edits to one file free of conflicts in the normal run.
7. Done rule: a card is Done only with proof in it, the commit hash and the test result. The lead review moves a card from Review to Done.
8. A blocked card names its block in the card and in the NOW block. Work on other cards can go on.

## Scores

Six brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | A: One BOARD.md in the repo | 76.5 | 5 of 6 |
| 2 | C: Board folder, one file per step | 61.0 | 0 of 6 |
| 3 | D: BOARD.md, plus a Projects mirror | 57.8 | 0 of 6 |
| 4 | B: GitHub Projects board only | 51.5 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. The three Chrome brains ran in Abhinav's Chrome on 10 Dec 2026. Grok gave no pick line and no limits; its rank column held option letters, and its top total was A. Grand means use the totals.

## Reason

1. One file read gives the full state. No tool, no board site, no second source.
2. The board lives in git, so each move has an audit trail for free.
3. A mirror or a web board drifts. The scores show that cost in every table.

## Limits

1. One file can hit merge conflicts when two agents edit it at once. The one card in Doing rule holds that risk down.
2. Tables in Markdown are plain to read on GitHub, less visual than a web board. The NOW block answers that for the common case.
