# D-005: Index and embeddings

| Field | Value |
|---|---|
| Status | Locked |
| Date | 9 Dec 2026 |
| Question | How does Keeper turn file text into a searchable index, light and fast? |
| Choice | Option A: all-MiniLM-L6-v2 in the app, sqlite-vec in the same file, FTS5 hybrid search |
| Rule | The index must be light and fast, not resource heavy (Abhinav, 9 Dec 2026) |
| Research | [d005-index-light-fast.md](../research/d005-index-light-fast.md) |

## Diagram

```mermaid
flowchart TD
    F[File text] --> CH[Chunks, about 512 tokens, small overlap]
    CH --> M[all-MiniLM-L6-v2, quantized, in the app]
    M --> V[Vectors, vec0 tables, same SQLite file]
    CH --> K[FTS5 keyword index, same SQLite file]
    V --> H[Hybrid search]
    K --> H
    H --> R[Chat answer, with file and date]
```

## The rules

1. The embedding model is all-MiniLM-L6-v2, quantized, run inside the app. It makes 384 dimension vectors. No model server runs beside the app.
2. Text is cut into chunks of about 512 tokens, with a small overlap. One chunk row per chunk, linked to its file and its date.
3. Vectors live in sqlite-vec vec0 tables, in the same SQLite file as the records. The sqlite-vec version is pinned, since the project is pre-v1.
4. FTS5 keyword search stands in the same file. A query runs both searches and merges the ranks. The search is hybrid in all cases.
5. Index work runs in the background, at low priority, in small batches. The watch and the chat never wait on the index.
6. If the sqlite-vec build ever fights the app build, the fallback is option C: Apple NLEmbedding with plain vector blobs. The fallback needs its own lock before use.

## Scores

Five brains scored four options. Each brain used eight criteria. Each criterion scored 0 to 10. Total per brain was 80. Grok gave no scores: its free tier limit blocked the run, twice, on 9 Dec 2026.

| Rank | Option | Grand mean /80 | Picks |
|---|---|---|---|
| 1 | A: MiniLM-L6-v2 in app, sqlite-vec, FTS5 hybrid | 69.4 | 5 of 5 |
| 2 | C: Apple NLEmbedding, plain blobs, brute force | 65.4 | 0 of 5 |
| 3 | B: bge-small in app, sqlite-vec, FTS5 hybrid | 63.2 | 0 of 5 |
| 4 | D: nomic via Ollama, sqlite-vec | 46.8 | 0 of 5 |

Brains: three internal agents, Gemini, ChatGPT. The two Chrome brains ran in Abhinav's Chrome on 9 Dec 2026. One flag stands: ChatGPT ranked C third while its own totals put C second. The grand means use the totals.

## Reason

1. A is the lightest full model and the fastest to index on CPU.
2. The FTS5 hybrid covers the quality gap to bge-small at near zero cost.
3. One file still holds all: records, chunks, vectors and keywords.

## Limits

1. Raw retrieval quality sits below bge-small. The hybrid narrows the gap, it does not close it in full.
2. sqlite-vec is pre-v1. A version change can break the vector tables. The pin holds until a planned upgrade.
3. A temp file can still die before the index reads its text. The metadata record stands, the text is gone. This limit comes from D-003 and stands open.
