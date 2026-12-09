# D-005 research note: a light and fast index

| Field | Value |
|---|---|
| Date | 9 Dec 2026 |
| Rule from Abhinav | The index must be light and fast, not resource heavy |
| Machine | 8 GB M1 iMac is the low end target |

## Findings from search, 9 Dec 2026

| Item | Fact | Source type |
|---|---|---|
| sqlite-vec | Pure C SQLite extension, no dependencies. Vectors live in vec0 tables in the same SQLite file. Search is brute force KNN. It is pre-v1, so the version must be pinned | Project site and docs |
| all-MiniLM-L6-v2 | 23M parameters, 384 dimensions, about 90 MB in full form and about 23 MB quantized. Fastest of the small models in CPU tests, about two times the speed of bge-small. Retrieval quality sits below bge-small | CPU comparison tests, Nov 2026 |
| bge-small-en-v1.5 | 33M parameters, 384 dimensions, about 133 MB. Better retrieval scores than MiniLM. About half the speed. A query prefix is required for best scores | CPU comparison tests, Nov 2026 |
| Apple NLEmbedding, sentence form | Built into macOS. Zero bundle size, zero download. 512 dimensions. About 13 to 21 ms per note in one Swift test. Quality sits below the small models on its own | Swift on-device search test |
| Apple NLContextualEmbedding | Apple states it is not the tool for semantic similarity. One Swift test ranks it last and slow, at 200 to 300 ms per note | Apple docs note and Swift test |
| Hybrid search | Vector search plus FTS5 keyword search beats each part alone in the Swift test. Both indexes live in the same SQLite file | Swift on-device search test |
| nomic-embed-text via Ollama | 768 dimensions and a full Ollama runtime in memory. It breaks the light rule | Model cards |

## What this means for D-005

1. The model short list is MiniLM-L6-v2, bge-small-en-v1.5 and the Apple built in sentence embedding.
2. The vector store short list is sqlite-vec in the same file, or plain vector blobs with a brute force scan in Swift.
3. FTS5 keyword search joins the index in every option. The hybrid costs near nothing and lifts answer quality.
4. Chunk rule, fixed for all options: chunks of about 512 tokens, with a small overlap, one chunk row per chunk.
