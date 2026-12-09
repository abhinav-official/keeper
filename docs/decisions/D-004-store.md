# D-004: Store shape and write safety

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | How does the store hold records, counts and snapshots, and how does it stay safe on a crash or a power cut? |
| Choice | Option A: one SQLite file, WAL mode, batched writes, one local backup copy |

## Diagram

```mermaid
flowchart TD
    W[Watcher records] --> B[Batch queue]
    B --> T[Short transaction]
    T --> S[(One SQLite file, WAL mode)]
    S --> C[Checkpoint on a timer]
    S --> K[One local backup copy]
    S --> R[Chat reads at query time]
    P[Power cut mid write] -.->|Last full transaction stands| S
```

## The rules

1. One SQLite file holds all tables: events, noise counts, system snapshots, and the index tables from D-005.
2. The file runs in WAL mode.
3. Writes land in batches, in short transactions. No one row at a time writes.
4. A checkpoint runs on a timer, so the WAL file stays small.
5. The app keeps one local backup copy of the file, made by the SQLite backup call, not by a raw file copy.

## Scores

Five brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80. Grok gave no scores: its free tier limit blocked the run, twice, on 9 Dec 2026.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | A: One SQLite file, WAL, batched writes, backup copy | 70.6 | 5 of 5 |
| 2 | B: One SQLite file, default mode, one row at a time | 55.0 | 0 of 5 |
| 3 | C: SQLite, plus an append log as a write buffer | 53.0 | 0 of 5 |
| 4 | D: Many SQLite files, one per month | 45.2 | 0 of 5 |

Brains: three internal agents, Gemini, ChatGPT. The two Chrome brains ran in Abhinav's Chrome on 9 Dec 2026.

## Reason

1. WAL with batched writes holds up under event floods and reads stay free while writes run.
2. A power cut loses at most the batch in flight. The last full transaction stands.
3. One file stays simple to back up, to move and to inspect.

## Limits

1. The backup copy doubles the disk use of the store. The store holds metadata and counts, not file copies, so the cost stays small.
2. The WAL file can grow during a long flood. The timer checkpoint holds it down.
3. The backup copy can lag the main file. It is a safety copy, not a live mirror.
