# Keeper M1 real-model gate contract
RA fix-first: ChatGPT 79, Gemini 78. RA review of PR #3: no-merge 61/64.
- Eval contract: eval/cases.json, 55 cases, dev 43 + holdout 12. Holdout never used for tuning.
- Holdout rotation: run 1 holdout (h01-h12) was inspected after the run, so it is
  burned and moved to dev. Fresh holdout was n01-n12; it was inspected after a gate fail, so it too
  moved to dev. Current fresh holdout is m01-m12, written after the fixes below.
- Eval uses the shipped PromptBuilder and AnswerCitationValidator compiled in,
  not a copied prompt, and scores the user-visible normalized output.
- Citation split: explicit_valid / explicit_invalid / inferred / none, counted separate.
- Kind split: citation / no-record / adversarial reported separate in summary.byKind.
- Adversarial dev cases a01-a06 plus empty-index e01 added after RA 88/92 fix-first.
  Holdout m01-m12 unchanged, never tuned on.
- Each eval request times out at 15s; timedOut rows fail the gate.
- Test count reconciliation and screenshot evidence: docs/eval/M1-EVIDENCE.md.
- Zero fabrication: malformed cite tag in user-visible display text, validator rejection,
  forbidden term, or number absent from records+question in display text = fail.
  A stray citation on a refusal is normalized away by the shipped validator
  before the user sees it, so it is not counted as fabrication.
- Correct requires no fabrication. Curly apostrophes normalize before scoring.
- False refusal cap: answerable refused <=10%.
- Holdout accuracy >=75%. Explicit citations at least half of correct answerable.
- Latency: cold first call separate, warm p50/p95, p95 <15s.
- Machine results: docs/eval/m1-results.json from eval/main.swift on real Apple Foundation Models.
Run: swiftc -o /tmp/keeper-eval eval/main.swift app/Keeper/Chat/PromptBuilder.swift app/Keeper/Chat/AnswerContextBuilder.swift app/Keeper/Chat/AnswerCitationValidator.swift app/Keeper/Chat/ChatModels.swift app/Keeper/Chat/NoRecordAnswer.swift app/Keeper/Permissions/PermissionPreferences.swift app/Keeper/Permissions/PermissionState.swift && /tmp/keeper-eval eval/cases.json docs/eval/m1-results.json
Tests: scripts/test.sh (hard timeout, internal derived data)
- Runner hang root cause: libonnxruntime was not embedded in Keeper.app; dyld
  opened it from the source tree on an external volume and blocked before any
  test ran. Fix: embed it in Contents/Frameworks, drop the source-tree rpath.
- Run 1 failed cases: h08 false refusal with citation, h11 curly-apostrophe
  refusal the scorer and validator missed, h12 answer named the commit but
  dropped the detail and the cite: prefix. Fixes are general, in
  PromptBuilder, AnswerCitationValidator, and the eval scorer. Gates unchanged.

Invalid citation markers are stripped by the validator; chips come from matched or inferred real records only.
