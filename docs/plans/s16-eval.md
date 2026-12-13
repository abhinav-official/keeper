# S16 answer quality eval

Generated: 2026-12-13 (deterministic harness, no real FM/network)
Corpus: seeded file chunks + git commit + system snapshot (synthetic fixture)
Model: scripted small-model outputs (includes marker-missing cases)

## Score (after S16)

| Metric | Score | Rate |
|---|---:|---:|
| Retrieval hit | 28/30 | 93% |
| Citation truth | 30/30 | 100% |
| Read quality | 30/30 | 100% |
| Retry rate | 0/30 | 0% |

## Before / after (S15 -> S16)

| Metric | Before (S15 contract) | After (S16) |
|---|---:|---:|
| Missing citation markers (single grounded record) | FAIL => retry | inferred safely (PASS) |
| Missing citation markers (multiple grounded records, no path mention) | FAIL => retry | top grounded citation attached (PASS) |
| Raw `[cite: ...]` markers shown in answer text | visible in text | stripped, chips carry proof |
| Retry action | appended new user+answer messages | reruns in place (same card) |
| Prompt style | long, marker-heavy | short plain paragraphs, citation tags required but hidden in UI |
| Golden set retrieval hit | n/a (no harness) | 28/30 (93%) |
| Golden set citation truth | n/a (no harness) | 30/30 (100%) |
| Golden set read quality | n/a (no harness) | 30/30 (100%) |
| Golden set retry rate | 14/30 marker-missing cases would retry under old validator | 0/30 (0%) |

Notes:
- The 2 retrieval misses (Q17/Q18) are git keyword phrasing misses in the synthetic fixture; the answer still returned a grounded citation (no unsafe retry). Retrieval ranking/keyword tuning remains a follow-up.
- "Read quality" in this harness means: non-empty, no raw `[cite:]` marker leakage, bounded length.

## Per-question

| ID | Retrieval | Citation | Readable | Retry | Question |
|---|---|---|---|---|---|
| Q01 | PASS | PASS | PASS | NO | What did I write about my budget? |
| Q02 | PASS | PASS | PASS | NO | How much is rent in my budget? |
| Q03 | PASS | PASS | PASS | NO | What was in my meeting notes? |
| Q04 | PASS | PASS | PASS | NO | When did I plan to launch Keeper beta? |
| Q05 | PASS | PASS | PASS | NO | What is on my todo list? |
| Q06 | PASS | PASS | PASS | NO | What bug do I need to fix? |
| Q07 | PASS | PASS | PASS | NO | Show me my pasta recipe. |
| Q08 | PASS | PASS | PASS | NO | What ingredients are in the pasta recipe? |
| Q09 | PASS | PASS | PASS | NO | Where am I planning to travel? |
| Q10 | PASS | PASS | PASS | NO | What did I plan for Tokyo? |
| Q11 | PASS | PASS | PASS | NO | What did I write in my journal? |
| Q12 | PASS | PASS | PASS | NO | Did I finish the chat panel refactor? |
| Q13 | PASS | PASS | PASS | NO | Who are my beta testers? |
| Q14 | PASS | PASS | PASS | NO | What is Alice's email? |
| Q15 | PASS | PASS | PASS | NO | What are my project ideas? |
| Q16 | PASS | PASS | PASS | NO | What is Keeper supposed to be? |
| Q17 | FAIL | PASS | PASS | NO | What commit fixed the retry flow? |
| Q18 | FAIL | PASS | PASS | NO | What did I commit for settings sidebar? |
| Q19 | PASS | PASS | PASS | NO | How busy was my Mac? |
| Q20 | PASS | PASS | PASS | NO | How much RAM was used? |
| Q21 | PASS | PASS | PASS | NO | What did I change in Keeper settings? |
| Q22 | PASS | PASS | PASS | NO | What files mention dark mode? |
| Q23 | PASS | PASS | PASS | NO | What did I say about launching beta? |
| Q24 | PASS | PASS | PASS | NO | What did I note about savings? |
| Q25 | PASS | PASS | PASS | NO | Which note mentions Shinjuku? |
| Q26 | PASS | PASS | PASS | NO | What did I say about being tired? |
| Q27 | PASS | PASS | PASS | NO | What's Bob's email address? |
| Q28 | PASS | PASS | PASS | NO | What was the launch checklist? |
| Q29 | PASS | PASS | PASS | NO | What did I write about groceries? |
| Q30 | PASS | PASS | PASS | NO | What did I say about olive oil? |