# D-006: Chat answer route

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | Which model speaks in chat, and how does an answer get built? |
| Choice | Option C: Apple Foundation Models as the default, BYOK as an optional upgrade |

## Diagram

```mermaid
flowchart TD
    Q[User question] --> S[Hybrid search in the local index]
    S --> CH[Top chunks, with file and date]
    CH --> M[Apple Foundation Models, on the Mac]
    M --> R[Answer, with file and date cited]
    BYOK[User API key, by user choice only] -.-> M
    S -->|No record found| N[No answer. The app says so in plain words]
```

## The rules

1. The default answer model is Apple Foundation Models, the built in on-device model. It runs on the Mac. No data leaves the Mac on the default route.
2. An answer is built from the top chunks of the hybrid search only. The model gets the chunks, the question, and no other data.
3. Every answer cites the file and the date for each fact it states.
4. When no record supports an answer, the app gives no answer. It states that fact in plain words.
5. BYOK is an optional upgrade, off by default. The user adds a key by choice, for hard questions. The settings screen states in plain words that chunks then leave the Mac.
6. The key stays in the Mac Keychain. It is never logged and never sent to any other service.

## Scores

Six brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | C: Apple built in model default, BYOK as upgrade | 72.7 | 5 of 6 |
| 2 | D: Local Ollama only | 62.3 | 0 of 6 |
| 3 | B: BYOK, or local Ollama, user picks | 61.8 | 0 of 6 |
| 4 | A: BYOK cloud key only | 50.0 | 0 of 6 |

Brains: three internal agents, Gemini, ChatGPT, Grok. The three Chrome brains ran in Abhinav's Chrome on 9 Dec 2026. Grok gave no pick line; its top total was C. Two rank flags stand: Gemini ranked D fourth while its totals put D second, and Grok gave A a rank of 5 in a four option table. The grand means use the totals.

## Reason

1. The default route keeps the privacy promise: no data leaves the Mac.
2. The user pays zero and sets up zero. The model ships with the Mac.
3. BYOK stays one choice away for hard questions, and the choice is the user's, in plain words.

## Limits

1. The on-device model is small, with a small context window. Hard questions get short, plain answers on the default route.
2. The default route needs Apple Intelligence on. A Mac without it has no default model in v1. The app states that fact in plain words and offers the BYOK route.
3. This choice shifts plan v1, which held BYOK and Ollama as the two routes. Plan v1 gets an update note with this lock.
