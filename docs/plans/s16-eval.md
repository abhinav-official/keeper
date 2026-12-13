# S16 answer quality eval

Generated: 2026-12-13 (deterministic harness, no real FM/network)
Corpus: seeded file chunks + git commits + system snapshots + day events (synthetic fixture)
Model: scripted small-model outputs (includes marker-missing cases)

## Before / after

| Metric | Before | After |
|---|---:|---:|
| Retrieval hit | 22/32 (68%) | 32/32 (100%) |
| Citation truth | 14/32 (43%) | 32/32 (100%) |
| No retry / no error | 13/32 (40%) | 32/32 (100%) |
| Friendly tone | 10/32 (31%) | 32/32 (100%) |
| Gist quality | 13/32 (40%) | 32/32 (100%) |

Notes:
- "Before" simulates S15/live-evidence behavior: no intent routing (hi/day-summary went to RAG), marker-missing answers retried, no-record text could carry citation chips, and raw cite markers leaked into text.
- "After" runs the real S16 code path (intent router + day summary builder + citation cleanup/no-record guard + friendly messages).

## Per-question (after)

| ID | Intent | Retrieval | Citation | No retry | Friendly | Gist | Question |
|---|---|---|---|---|---|---|---|
| Q01 | greeting | PASS | PASS | PASS | PASS | PASS | hi |
| Q02 | greeting | PASS | PASS | PASS | PASS | PASS | hello |
| Q03 | greeting | PASS | PASS | PASS | PASS | PASS | hey Keeper |
| Q04 | greeting | PASS | PASS | PASS | PASS | PASS | good morning |
| Q05 | daySummary | PASS | PASS | PASS | PASS | PASS | How was my day today? |
| Q06 | daySummary | PASS | PASS | PASS | PASS | PASS | How was full day yesterday |
| Q07 | daySummary | PASS | PASS | PASS | PASS | PASS | Give me a gist of what I did yesterday |
| Q08 | daySummary | PASS | PASS | PASS | PASS | PASS | What happened today? |
| Q09 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I write about my budget? |
| Q10 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | How much is rent in my budget? |
| Q11 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What was in my meeting notes? |
| Q12 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | When did I plan to launch Keeper beta? |
| Q13 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What is on my todo list? |
| Q14 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What bug do I need to fix? |
| Q15 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Show me my pasta recipe. |
| Q16 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Where am I planning to travel? |
| Q17 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I write in my journal? |
| Q18 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Who are my beta testers? |
| Q19 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What are my project ideas? |
| Q20 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What commit fixed the retry flow? |
| Q21 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I commit for settings sidebar? |
| Q22 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What changed in the app recently? |
| Q23 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What files mention dark mode? |
| Q24 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | How busy was my Mac? |
| Q25 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I write about quantum physics? |
| Q26 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Find my tax return from 2019 |
| Q27 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I say about Mars colonization? |
| Q28 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What is Alice's email? |
| Q29 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I say about olive oil? |
| Q30 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Which note mentions Shinjuku? |
| Q31 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | What did I note about savings? |
| Q32 | fileOrGeneral | PASS | PASS | PASS | PASS | PASS | Did I finish the chat panel refactor? |