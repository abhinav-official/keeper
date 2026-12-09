# D-003: Watcher record model

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | What does the watcher record for each change, and what does it skip as noise? |
| Choice | Option B: full metadata record, noise as counts, text on demand |

## Diagram

```mermaid
flowchart TD
    E[File change event] --> Q{User file or noise path}
    Q -->|User file| F[Full record: path, time, size change, app name]
    Q -->|Noise path| N[Count only, no content]
    N --> S[(One SQLite store)]
    F --> S
    T[File text] -.->|Read on demand, at query time| S
    S --> L[Later chat answer, with file and date]
```

## The record

1. A user file event writes one full record: path, time, size change, and the writing app name where the system gives it.
2. A noise path event writes a count only. Noise paths hold browser cache, build folders and like churn. The noise list is a named list in config, not a guess in code.
3. File text is read on demand, at query time. The watcher does not read file text at watch time.

## Scores

Five brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80. Grok gave no scores: its free tier limit blocked the run, twice, on 9 Dec 2026.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | B: Full metadata, noise as counts, text on demand | 70.0 | 5 of 5 |
| 2 | C: Metadata only, no size, no noise rule | 55.2 | 0 of 5 |
| 3 | D: Full metadata, plus a content copy per change | 45.0 | 0 of 5 |
| 4 | A: Full record, text read at once, no noise rule | 36.2 | 0 of 5 |

Brains: three internal agents, Gemini, ChatGPT. The two Chrome brains ran in Abhinav's Chrome on 9 Dec 2026.

## Reason

1. B holds the full record for a real file, at low storage cost and low CPU cost.
2. Noise as counts keeps the store small and the answers clean.
3. Text on demand keeps the all day watch light on an 8 GB Mac.

## Limits

1. A temp file can die before a query reads its text. The metadata record stands, but the text is gone. A small text capture for temp files can be weighed at D-005, the index decision.
2. The noise list needs care. A path put on the list in error loses its full record.
3. At the FSEvents step, a record holds no writing app name. The app name field starts at the Endpoint Security step.
