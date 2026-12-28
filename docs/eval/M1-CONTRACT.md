# Keeper M1 real-model gate contract
RA fix-first: ChatGPT 79, Gemini 78.
- Eval contract: eval/cases.json, 24 cases, dev 12 + holdout 12. Holdout never used for tuning.
- Citation split: explicit_valid / explicit_invalid / inferred / none, counted separate.
- Zero fabrication: invalid cite, forbidden term, or number absent from records+question = fail.
- False refusal cap: answerable refused <=10%.
- Holdout accuracy >=75%. Explicit citations at least half of correct answerable.
- Latency: cold first call separate, warm p50/p95, p95 <15s.
- Machine results: docs/eval/m1-results.json from eval/main.swift on real Apple Foundation Models.
Run: swift eval/main.swift eval/cases.json docs/eval/m1-results.json
