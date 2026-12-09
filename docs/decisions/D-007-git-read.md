# D-007: Git read depth

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | How deep does the git read go in project folders? |
| Choice | Option B: commits, plus the files each commit touched, with change counts. No diff text |

## Diagram

```mermaid
flowchart TD
    G[Git project in a watched folder] --> C[Commit: hash, message, author, date, branch]
    C --> F[Files touched, with change counts]
    F --> S[(Store)]
    S --> R[Chat answer, with commit and date cited]
    D[Diff text] -.->|Never read, never indexed| S
```

## The rules

1. For each git project in a watched folder, Keeper reads the commit list: hash, message, author, date, branch.
2. For each commit, Keeper reads the files it touched, with change counts per file.
3. Diff text is never read and never indexed. Code content enters the index only through the file watch, as for all files.
4. The .git folder itself sits on the noise list. Its file churn writes counts only, per D-003.
5. Git answers cite the commit hash and the date.

## Scores

Six brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | B: Commits, plus files touched per commit | 69.0 | 4 of 6 |
| 2 | A: Commits only | 68.3 | 1 of 6 |
| 3 | D: No git read in v1 | 55.7 | 0 of 6 |
| 4 | C: Commits, plus full diffs in the index | 42.2 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. The three Chrome brains ran in Abhinav's Chrome on 9 Dec 2026. Grok gave no pick line; its rank 1 was A.

## Reason

1. B answers the real project questions: what changed, in which files, in which commit, and when.
2. No diff text means no secrets in the index and no index bloat.
3. The cost stays light: names and counts, not content.

## Limits

1. No line level answers. Keeper can name the file and the commit, not the line that changed.
2. A file that changed with no commit shows in the file watch only, with no commit link.
