# S6 plan: Chat (Foundation Models default, answers from indexed chunks only)

| Field | Value |
|---|---|
| Card | S6 |
| Status | Plan only. No app code in this step. |
| Date | 10 Dec 2026 |
| Rests on | D-006, D-005, D-004, D-008, S5 index (916de78), S4 WatchPolicy/scope |
| D-006 lock | Default = Apple Foundation Models on-device. BYOK optional upgrade (off by default). Ollama is not a v1 route. |

## Goal

Add a local chat answer path that takes a user question, retrieves relevant indexed chunks through S5 hybrid search, sends only the question plus those chunks to the answer model, and returns a plain answer that cites file and date for each fact. When no record supports an answer, Keeper gives no answer and says so in plain words.

## Scope (in)

- Chat service/orchestrator (no new UI panel in S6 beyond minimal wiring needed for tests; S7 owns panel).
- Default answer route: Apple Foundation Models (on-device), used only when available.
- BYOK route: optional, off by default, user-chosen; key stored in Mac Keychain; plain-words disclosure that chunks leave the Mac on this route.
- Retrieval: S5 `IndexStore.search(...)` hybrid FTS5 + sqlite-vec (RRF merge), with query embedding from existing `EmbeddingProvider`.
- Answer grounding: model receives question + retrieved chunks only (path, date, chunk text). No other files, no full DB, no hidden context.
- Citation rule: every answer cites file and date for each fact it states.
- No-record rule: if retrieval returns no supporting chunks, return a plain "no record found" answer (no model guess).
- S4 scope/pause enforcement: search and answer use current `WatchPolicy`; paused/excluded/out-of-scope paths are not used.
- Failure states and plain-language status/errors.
- Light/fast limits (small context, capped chunks, capped answer length, timeouts).
- Tests for each part.

## Scope (out)

- S7 chat panel UI, floating/resizable behavior, citation chips/open-file UX (S7 owns).
- S8 git read (commits/changed-files counts). No git data in S6.
- S9 Endpoint Security / app-name capture.
- S10 polish (sound/motion/dark mode states beyond existing).
- Ollama route (not a v1 route per D-006; do not implement).
- Cloud sync, telemetry, or any default network call.
- Indexing changes except minimal read-only use of S5 APIs.
- No "answer anyway" fallback when evidence is missing.

## D-006 rule mapping

| D-006 rule | S6 plan |
|---|---|
| 1. Default is Apple Foundation Models, on-device; no data leaves Mac on default route | `FoundationModelsAnswerProvider` is default. It runs only locally via Apple Foundation Models framework. No network client in default path. |
| 2. Answer built from top chunks of hybrid search only; model gets chunks, question, no other data | `ChatContextBuilder` takes only `question + [RetrievedChunk]` (path, event date, snippet/text). Prompt builder includes no other system data. |
| 3. Every answer cites file and date for each fact | Prompt requires per-fact citation; response validator checks citations map to retrieved chunks; UI/output model carries structured citations. |
| 4. No record found => no answer; app states fact in plain words | If retrieval returns zero allowed supporting chunks, skip model call and return `NoRecordAnswer`. |
| 5. BYOK optional upgrade, off by default; plain words that chunks leave Mac; user choice only | `AnswerRoute.byok` disabled by default. Settings/config surface (S7-facing seam) includes disclosure text constant. Route only used when user explicitly enabled + key present. |
| 6. BYOK key stays in Mac Keychain; never logged, never sent to any other service | `BYOKKeyStore` uses Keychain API only; redact key from logs/errors; only send key to user-chosen provider endpoint. |
| Limit 1. Small model/context; hard questions get short plain answers | Cap chunk count/total chars; require concise answer; set low max response tokens. |
| Limit 2. If Apple Intelligence not available, no default model in v1; state plainly and offer BYOK | Availability check returns explicit `foundationModelsUnavailable` state with plain message and BYOK option. |
| Limit 3. Ollama not a v1 route | No Ollama code path. Plan notes incompatibility with old plan v1 text; D-006 wins. |

## Existing S5/S4 code this plan uses

| Existing piece | How S6 uses it |
|---|---|
| `IndexStore.search(query:queryEmbedding:limit:policy:)` | Primary retrieval path. Already merges FTS + vector with RRF and filters by `WatchPolicy`. |
| `EmbeddingProvider` / `MiniLMEmbedder` | Embeds the user question for vector search. Load lazily on background queue; fail with explicit unavailable state. |
| `IndexStore.hasVec0()` / indexed counts | Used for readiness checks ("index not ready / no indexed records"). |
| `WatchPolicy` + `PermissionPreferences` | Current scope/paused/excluded policy passed into retrieval and used for citation eligibility. |
| `SQLiteStore.withDatabase` serialization | All DB reads stay on store queue via `IndexStore`. |
| `StorePaths` / store-backed app support dir | No new DB file. Any chat config stays local; BYOK secret stays in Keychain (not DB). |
| `SightLimitsViewModel` / policy change flow | S6 answer path reads current policy snapshot; no policy logic duplication. |

## Architecture

```mermaid
flowchart TD
    Q[User question] --> V[Validate question]
    V --> P[Read current WatchPolicy]
    P --> R[Hybrid retrieval via IndexStore.search]
    R --> E[Embed question with MiniLMEmbedder]
    E --> R
    R -->|no allowed supporting chunks| N[No record answer - plain words]
    R -->|chunks found| C[Build grounded context: path/date/text only]
    C --> ROUTE{Answer route}
    ROUTE -->|default| FM[Apple Foundation Models on-device]
    ROUTE -->|optional, user-enabled| BYOK[BYOK provider]
    FM --> A[Answer + citations]
    BYOK --> A
    A --> VAL[Validate citations against retrieved chunks]
    VAL --> OUT[Return answer]
    N --> OUT
```

## Proposed files (implementation step S6)

| File | Responsibility |
|---|---|
| `app/Keeper/Chat/ChatModels.swift` | Value types: `ChatQuestion`, `RetrievedChunk`, `Citation`, `ChatAnswer`, `ChatAnswerState`, `AnswerRoute`, `AnswerFailure`. |
| `app/Keeper/Chat/ChatService.swift` | Orchestrates question -> retrieval -> route -> validated answer. No UI. |
| `app/Keeper/Chat/HybridChunkRetriever.swift` | Uses `EmbeddingProvider` + `IndexStore` to fetch top chunks for a question under current `WatchPolicy`. |
| `app/Keeper/Chat/AnswerContextBuilder.swift` | Builds bounded context from retrieved chunks only (path, date, chunk text, chunk index). |
| `app/Keeper/Chat/PromptBuilder.swift` | Builds grounded prompt/messages with explicit rules: answer only from chunks, cite file+date per fact, no-record/no-guess. |
| `app/Keeper/Chat/AnswerProvider.swift` | Protocol for answer generation (`FoundationModels` / `BYOK`). |
| `app/Keeper/Chat/FoundationModelsAnswerProvider.swift` | Default on-device provider using Apple Foundation Models APIs; availability check + concise generation. |
| `app/Keeper/Chat/BYOKAnswerProvider.swift` | Optional user-enabled provider. Reads key from Keychain; sends only question+chunk context; clear network/error mapping. |
| `app/Keeper/Chat/BYOKKeyStore.swift` | Keychain save/load/delete for BYOK API key; no logging of secret. |
| `app/Keeper/Chat/AnswerCitationValidator.swift` | Ensures answer has citations and citations refer to retrieved chunks; rejects uncited/unsupported output. |
| `app/Keeper/Chat/NoRecordAnswer.swift` | Canonical plain-language no-record response. |
| `app/Keeper/Chat/ChatSettings.swift` | Local settings model: route selection (default FM), BYOK enabled flag, disclosure acknowledged flag; no secrets. |
| `app/KeeperTests/ChatServiceTests.swift` | End-to-end orchestration with fake retriever/providers. |
| `app/KeeperTests/HybridChunkRetrieverTests.swift` | Retrieval uses hybrid search + policy filter + query embedding. |
| `app/KeeperTests/AnswerContextBuilderTests.swift` | Context includes only allowed chunk fields; bounded size. |
| `app/KeeperTests/PromptBuilderTests.swift` | Prompt contains grounding/citation/no-record rules. |
| `app/KeeperTests/FoundationModelsAnswerProviderTests.swift` | Availability/unavailable mapping; no network dependency. |
| `app/KeeperTests/BYOKAnswerProviderTests.swift` | Key required, disclosure/route gating, request body contains only context+question, redaction behavior. |
| `app/KeeperTests/AnswerCitationValidatorTests.swift` | Rejects missing/foreign citations; accepts cited answer. |
| `app/KeeperTests/NoRecordAnswerTests.swift` | No-record path skips model and returns plain message. |

## Files likely to change (implementation step S6)

| File | Change |
|---|---|
| `app/Keeper/AppDelegate.swift` | Wire `ChatService` dependencies (index store/embedder/policy provider/answer providers). No S7 panel work. |
| `app/Keeper/Store/SQLiteStore.swift` or `IndexStore.swift` | Only if a small read API is needed for retrieval diagnostics/counts; prefer no schema change. |
| `app/Keeper.xcodeproj/project.pbxproj` | Add Chat sources/tests. |
| `docs/BOARD.md` | Move S6 through Doing/Review/Done with proof when implemented (this step only updates S6 Doing proof line as requested). |

No schema migration expected for S6. No new SQLite tables unless a later locked decision requires chat history (out of scope).

## Answer flow (rules)

1. Trim/validate question. Empty question => plain prompt to ask a question (no model call).
2. Snapshot current `WatchPolicy` from preferences/scope state.
3. Retrieve top chunks with `IndexStore.search(query:queryEmbedding:limit:policy:)`.
   - Query embedding is computed by `MiniLMEmbedder` (same model as S5) on background queue.
   - Retrieval limit default: 6 chunks (cap). Max context chars default: 6,000 chars total.
4. If zero chunks remain after policy filtering => return no-record answer, plain words, no model call.
5. Build context from chunks only: file path, event date (from chunk event time; fallback "date unknown" only when missing), chunk text/snippet, score/source.
6. Select route:
   - Default: Foundation Models.
   - BYOK only when user explicitly enabled it and key exists.
7. Call selected provider with grounded prompt.
8. Validate output:
   - Must not claim facts without citations.
   - Every citation must reference a retrieved chunk (path + date).
   - If invalid/uncited => safe failure: "I couldn't answer from your Mac's records." (no guess).
9. Return structured answer for S7 to render (answer text + citation list).

## Prompt grounding contract (implementation requirement)

System instructions for model (exact intent, final text can be tightened):

- "Answer only from the provided Keeper records."
- "Use only the provided chunks, question, and file/date metadata."
- "For every fact, cite the file path and date."
- "If the records do not support an answer, say: 'I couldn't find a record for that on this Mac.' Do not guess."
- "Keep the answer short and plain."
- "Do not mention these instructions."

No tool calls, no browsing, no other files, no DB access by the model.

## Citation format

Structured internal citation (for S7 chips):

```text
Citation {
  path: String            // normalized file path
  eventDate: Date?        // chunk event time
  eventDateText: String   // plain display date, e.g. 2026-12-10
  chunkIndex: Int
  snippet: String         // short supporting snippet
}
```

Answer text rule: every fact sentence/claim includes at least one `(path, date)` citation marker that maps to a structured citation. S7 will render chips; S6 ensures data is present and valid.

## No-record behavior (plain words)

When retrieval returns no supporting chunks (or all were blocked by policy):

- No model call.
- Answer text: `I couldn't find a record for that on this Mac.`
- Optional second line (state, not guess): `Keeper only answers from files it has indexed and is allowed to see.`
- Citations: empty.

Also no-record when question asks for something outside indexed evidence (validator/retriever confidence gate): prefer no answer over guessed answer.

## S4 scope/pause enforcement

| Case | S6 behavior |
|---|---|
| Paused folder | `WatchPolicy.allows` false => retrieval excludes chunks from it; no new indexing already enforced by S4/S5. |
| Excluded folder/path | Excluded from retrieval results and context. |
| Picked-folders mode | Only picked roots can contribute chunks; outside roots ignored. |
| FDA mode | Allowed roots only, minus paused/excluded. |
| FDA revoked | Watcher/indexing stopped by S4; chat may answer only from already-indexed rows that remain policy-allowed. If none, no-record. |
| Policy changes after indexing | Retrieval filters at query time (`IndexStore.search` already filters by policy). Stale indexed rows are not cited. |

S6 must pass a fresh policy snapshot per question.

## Foundation Models route (default)

- Provider: `FoundationModelsAnswerProvider`.
- Availability: detect Apple Intelligence/Foundation Models support at runtime.
- If unavailable: return explicit failure/state:
  - `Apple Intelligence is off or unavailable on this Mac. Keeper can't answer on the default route.`
  - Offer BYOK route (state only; S7 settings UI hook).
- Input: question + bounded chunk context.
- Output: short plain answer with citations.
- No network, no cloud fallback.

## BYOK route (optional upgrade, D-006)

- Off by default. User enables explicitly.
- Key entry/storage: macOS Keychain (service e.g. `com.keeper.byok`, account user-defined/provider-defined). Never in SQLite, never in logs, never in plain config.
- Disclosure (plain words, must be shown before enable/use): `If you turn this on, the chunks used for an answer leave this Mac and go to the provider you choose.`
- Request payload contains only: question + retrieved chunks + citation metadata needed for answer. No other local files, no full index, no keychain secrets except auth header to chosen endpoint.
- Errors: missing key, invalid key, network unavailable, provider error, timeout => plain-language failure; no silent fallback to sending data.
- No automatic retry loop that resends silently beyond one explicit retry policy (default: no auto-retry for non-idempotent failures).

## Ollama route

D-006 lock (9 Dec 2026) states: **Ollama is not a v1 route**. Plan v1 mentioned Ollama earlier; D-006 supersedes that mention.

S6 implementation rule:
- No Ollama provider.
- No Ollama settings.
- No hidden local-server route.
- If future work wants Ollama/local-server route, it needs a new decision that updates D-006.

## Failure states

| Failure | User-visible/state result | Behavior |
|---|---|---|
| Empty question | "Ask a question about your files." | No retrieval/model call. |
| Index unavailable (`hasVec0` false / schema missing) | "Keeper's index isn't ready yet." | No guess. |
| Embedder/model assets missing for retrieval | "Keeper can't search its index right now." | No guess; watcher/store unaffected. |
| No indexed chunks / no supporting records | "I couldn't find a record for that on this Mac." | No model call. |
| All retrieved chunks blocked by policy | Same as no record | No model call. |
| Foundation Models unavailable (Apple Intelligence off/unsupported) | "Apple Intelligence is off or unavailable..." + BYOK option | Default route unavailable; no data leaves Mac. |
| Foundation Models generation error/timeout | "Keeper couldn't answer right now." | No guess; log internal error. |
| BYOK disabled but selected | Route unavailable/plain settings state | Do not send data. |
| BYOK key missing | "Add an API key to use this route." | No network call. |
| BYOK network/provider error | Plain provider-unavailable message | No guess; no key leak. |
| Answer missing citations / cites unknown chunk | Treat as invalid answer | Return safe no-guess failure. |
| Store read error | "Keeper couldn't read its records right now." | No guess. |

## Light and fast limits

| Limit | Value (default) | Reason |
|---|---:|---|
| Retrieved chunks | 6 max | Keep prompt small for on-device model. |
| Per-chunk text | 500 chars max (trim/snippet) | Bound context size. |
| Total context chars | 6,000 chars max | Small context window (D-006 limit 1). |
| Question length | 500 chars max | Avoid prompt bloat. |
| Answer length | ~120 words / provider token cap | Short, plain answers. |
| Retrieval timeout budget | 2s local | Keep UI responsive. |
| FM generation timeout | 15s | Avoid hanging chat. |
| BYOK timeout | 20s | Network route, bounded. |
| Concurrency | 1 active answer per panel/session | Prevent queue pileup. |
| Embedding load | lazy, background | Do not block app launch/watcher. |
| Logging | metadata only | Never log chunk bodies in release logs, never log keys. |

All limits are constants in one place for tuning/tests.

## Tests

| Part | Test |
|---|---|
| Question validation | Empty/whitespace question returns prompt state; overlong question bounded/rejected per rule. |
| Retriever | Uses `IndexStore.search` with query embedding and current policy; returns top-N chunks. |
| Policy enforcement | Paused/excluded/out-of-scope chunks never appear in context/answer. |
| No-record path | Zero retrieval results => no model call, plain no-record answer, empty citations. |
| Context builder | Includes only path/date/chunk text; enforces chunk/char caps; deterministic ordering. |
| Prompt builder | Contains "only from chunks", "cite file and date", "no record/no guess" rules. |
| Citation validator | Accepts answer whose citations map to retrieved chunks; rejects missing citations; rejects unknown path/date citation. |
| Foundation Models provider | Available => returns answer; unavailable => explicit unavailable state; no network path. |
| BYOK provider | Disabled => blocked; missing key => blocked; enabled+key => request contains only question/context; key not logged; provider error mapped. |
| Keychain store | Save/load/delete round trip using test Keychain seam/mock; no plaintext persistence outside Keychain. |
| ChatService orchestration | Happy path returns cited answer; no-record skips provider; invalid provider output becomes safe failure. |
| Failure handling | Embedder unavailable, index unavailable, store error, timeout => plain failure states. |
| Regression | Existing S1-S5 tests remain green. |

Test style: unit tests with fakes/stubs (`FakeAnswerProvider`, `FakeEmbeddingProvider`, in-memory/fixture `IndexStore` DB). No real Apple Intelligence call required in CI; provider behind protocol. No real network for BYOK tests.

## Build and test commands (implementation step)

```bash
# Build (no signing, local debug)
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

# Tests
xcodebuild -project app/Keeper.xcodeproj -scheme Keeper -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

Run from repo root: `/Volumes/Bolt-SD/Projects/Labs/keeper`.

## Smoke check (manual, implementation step)

1. Launch app with indexed in-scope files and Apple Intelligence available.
2. Ask a question with known supporting file content; confirm answer is short and cites file path + date.
3. Ask about a file/path outside scope or paused/excluded; confirm no-record answer (no guess).
4. Ask about nonsense/no matching record; confirm no-record answer and no model hallucinated citation.
5. Turn Apple Intelligence unavailable/off (or simulate unavailable provider); confirm plain unavailable message and BYOK option state.
6. Enable BYOK without key; confirm blocked with plain message. Add key; confirm disclosure text shown before use.
7. Confirm no answer contains uncited facts.

## Manager review pass

- **Product fit:** Delivers D-006 chat core (FM default, grounded cited answers, no-record honesty) without touching S7 panel polish.
- **Trust:** Default route keeps data on Mac. BYOK is explicit opt-in with plain disclosure and Keychain storage.
- **Scope control:** No S7/S8/S9/ES/git/polish work. No Ollama route.
- **User risk:** Main risk is uncited/hallucinated output; validator + no-record gate reduce it.

## Engineer review pass

- **Grounding boundary:** Only `question + retrieved chunks` cross into provider. No file system scan, no raw DB dump.
- **Policy correctness:** Pass fresh `WatchPolicy` per query; rely on `IndexStore.search` filter and keep context builder policy-safe.
- **Determinism/safety:** No-record and invalid-citation paths return safe plain responses without calling provider when possible.
- **Performance:** Bounded chunks/chars/timeouts; one active request; lazy embedder load.
- **Secrets:** BYOK key in Keychain only; redacted logs/errors.
- **Testability:** Protocol-based providers/retriever; fake index/embedder for deterministic tests.
- **Compatibility:** No schema migration; uses existing S5 index APIs.

## Open questions (confirm before implementation)

1. **Foundation Models API shape on target macOS/SDK:** confirm exact framework availability/entry point in the build environment (Xcode/macOS SDK present on this Mac). If unavailable at build time, keep provider behind protocol and gate with runtime availability + compile guard.
2. **Citation enforcement strictness:** recommended hard rule = reject any answer with missing/unknown citations and return safe failure. Confirm.
3. **BYOK provider scope for v1:** D-006 says "BYOK" generally; implement one generic HTTPS chat-completions style provider with user-supplied endpoint+model+key, or one concrete provider first? Recommend one generic provider config to avoid provider sprawl.
4. **Disclosure UX placement:** S6 provides disclosure text/state; S7 renders settings UI. Confirm S6 may include a minimal non-panel setting seam only if needed for tests.

## Done when (implementation step)

- Foundation Models is the default route; default route makes no network call.
- Questions are answered from S5 hybrid-retrieved chunks only, under current S4 policy.
- Every returned answer includes file+date citations for facts; uncited output is rejected safely.
- No supporting record => plain no-record answer, no model guess.
- BYOK is optional/off by default, uses Keychain, and shows/stores disclosure intent in plain words.
- Apple Intelligence unavailable state is explicit and plain.
- No Ollama route exists.
- Tests and smoke checks pass; board moved with proof.
