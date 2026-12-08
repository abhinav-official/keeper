# D-001: Diagram tool

| Field | Value |
|---|---|
| Status | Locked |
| Date | 8 Dec 2026 |
| Question | What tool holds all Keeper diagrams? |
| Choice | Mermaid in Markdown |
| Side tool | Excalidraw, for face and screen sketches only |

## Diagram

```mermaid
flowchart LR
    A[One decision] --> B[One Mermaid diagram in Markdown]
    B --> C[Scores from all brains]
    C --> D{Pick from data}
    D --> E[Lock note in docs/decisions]
    E --> F[Next decision]
```

## Scores

Six brains scored five tools. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Tool | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | Mermaid in Markdown | 74.0 | 6 of 6 |
| 2 | D2 | 62.0 | 0 of 6 |
| 3 | PlantUML | 61.0 | 0 of 6 |
| 4 | diagrams.net | 53.0 | 0 of 6 |
| 5 | Excalidraw | 51.5 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. The three Chrome brains ran in Abhinav's Chrome on 8 Dec 2026.

## Reason

1. Mermaid text reads in git with a clear diff.
2. An agent can edit Mermaid text with no clicks.
3. GitHub and docs render Mermaid with no setup.

## Limits

1. Layout control is low.
2. A flag stands on Grok data: its Excalidraw total said 59, but its eight scores sum to 53. The rank does not change.

## Rule from this lock

Each new decision gets one file, one diagram, one score table, and one lock status.
