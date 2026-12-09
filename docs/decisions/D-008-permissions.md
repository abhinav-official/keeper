# D-008: Permission ask and sight limits

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | How does Keeper ask for Full Disk Access, and how does it state what it cannot see? |
| Choice | Option D: full ask at first run, plus a standing What Keeper cannot see panel |

## Diagram

```mermaid
flowchart TD
    F[First run] --> A[One plain screen: the ask, in plain words]
    A --> G[User grants Full Disk Access in system settings]
    G --> W[Watch starts at full scope]
    W --> P[Panel: What Keeper cannot see]
    P --> L[Live list of closed paths]
    P --> S[Per folder pause switches]
    P --> E[Exclude list, user controlled]
```

## The rules

1. The ask comes at first run, on one plain screen, before the watch starts. The screen states what the grant gives, what stays closed, and that the grant can be taken back at any time.
2. A standing panel, What Keeper cannot see, lives in the app. It holds the live list of paths the system keeps closed, first of all the SIP paths.
3. The panel holds per folder pause switches and an exclude list. A paused or excluded folder writes no records.
4. Keeper never claims full sight, in any screen, at any time. Where an answer may rest on a closed path, the answer states the limit.
5. If the grant is taken back, the watch stops and the face shows the paused state, per D-009.

## Scores

Five brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80. Grok gave no scores: its free tier limit blocked the run on 9 Dec 2026.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | D: Full ask, plus a live What I cannot see panel | 64.6 | 4 of 5 |
| 2 | C: Never ask, picked folders only | 62.2 | 1 of 5 |
| 3 | A: Full ask at once, closed paths in settings | 58.2 | 0 of 5 |
| 4 | B: Ask in steps | 55.8 | 0 of 5 |

Brains: three internal agents, Gemini, ChatGPT. The two Chrome brains ran in Abhinav's Chrome on 9 Dec 2026. One flag stands: option C scores well on trust and ease, but it kills the root level target locked in D-002. Its fit score shows that cost.

## Reason

1. Full sight from day one is the product. A step ask gives a half product first.
2. The panel turns the limit into a feature: the user sees the boundary and controls it.
3. Plain words at the ask, and a live list after it, build the trust the app lives on.

## Limits

1. The panel adds build work: a live path list, pause switches and an exclude list.
2. Some users will still refuse the grant at first run. For them the app offers picked folders as a small scope start, and states that the scope is small.
