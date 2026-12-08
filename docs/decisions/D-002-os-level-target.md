# D-002: OS level target

| Field | Value |
|---|---|
| Status | Locked |
| Date | 8 Dec 2026 |
| Question | At which level in the Mac does Keeper sit? |
| Choice | Option C as the target, option B as the first step |
| Target | Full Disk Access plus a system extension on the Endpoint Security framework |
| First step | Full Disk Access plus FSEvents on the home folder and user temp folders |

## Diagram

```mermaid
flowchart TD
    A[Any app writes a file] --> W[File write, real or temp]
    W --> B1[Step 1, B: FSEvents on home and user temp]
    B1 --> C1[Target, C: Endpoint Security system extension]
    C1 --> S[System wide events, with process name]
    B1 --> H[Home scope events, no process name]
    S --> K[Keeper record: path, time, size, app]
    H --> K
    SIP[SIP closed paths] -.->|No level sees these| K
    R[Apple entitlement request] --> C1
```

## Scores

Six brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | C: Full Disk Access plus Endpoint Security extension | 55.7 | 5 of 6 |
| 2 | B: Full Disk Access plus FSEvents, no helper | 51.5 | 0 of 6 |
| 3 | A: Sandbox, picked folders only | 43.8 | 0 of 6 |
| 4 | D: Kernel extension | 36.3 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. Grok gave no pick, and its table tied B and C at the top. The three Chrome brains ran in Abhinav's Chrome on 8 Dec 2026.

## Reason

1. C is the only option with system wide sight and the writing app name.
2. B is a part of C, not a side path. Keeper can work at B from the first build.
3. The entitlement request can run while the B build runs.

## Limits

1. Apple must approve the Endpoint Security entitlement. Apple can refuse or take time.
2. If Apple refuses, Keeper stays at B. The app states that fact in plain words.
3. No level sees the SIP closed paths. Keeper names what it cannot see.
4. At B, a record holds no writing app name. The app name field starts at C.
