# Keeper M1 evidence

RA review of PR #3 scored 88/92, fix-first. Evidence gaps closed here.

## Test count: 235 vs 234 vs 242

| Point | Tests | Why |
|---|---:|---|
| v0.1.0 | 235 | Count at beta launch |
| PR #3 first gate | 234 | 235 - 3 source-guard tests moved to scripts/test.sh + 2 validator tests |
| PR #3 evidence fix | 242 | 234 + 2 context tests + 1 timeout test + 1 refusal test + 1 empty-prompt test + 1 sanitizer test + 2 validator marker tests |

Source guards still run, in scripts/test.sh, before XCTest. They are not
counted in the XCTest total.

## Separate scores

docs/eval/m1-results.json summary.byKind reports citation, no-record, and
adversarial separately: total, correct, accuracy, fabrications, false
refusals, explicit valid citations. Adversarial cases carry distractors,
conflicting values, prompt injection inside a record, a fake citation, and
sensitive values absent from records. Holdout m01-m12 is unchanged.

## Context overflow and empty index

- AnswerContextBuilder caps chunks, per-chunk chars, and total chars. The
  first chunk alone is now capped too (testFirstChunkOverflowIsCappedToTotalLimit).
- Empty index: ChatService returns no-record without a model call
  (testNoRecordSkipsModelAndReturnsNoRecord), builder returns no context
  (testEmptyIndexBuildsNoContext), prompt says (no records), eval case e01.

## Timed requests

- App: generation timeout 15s, BYOK 20s (ChatLimits). Slow provider test
  proves a 0.1s injected timeout returns providerFailed timeout fast
  (testSlowProviderTimesOutFast).
- Eval: each request has a 15s timeout. Rows record timedOut and latencySec.
  Summary records timeouts, requestTimeoutSec, cold, warm p50 and p95.
  Gate includes no_request_timeouts.

## Screenshots

PR #3 changes no UI files, so the shipped state screenshots remain the UI
evidence. They predate M1 and are labelled as such, not fresh captures.

| State | Shot |
|---|---|
| Answered with citation | ../design/shots/e2e/state-answered-citation-full.png |
| No record | ../design/shots/e2e/state-no-record-full.png |
| Model unavailable | ../design/shots/e2e/state-model-unavailable-full.png |
| Full window light/dark | ../design/shots/s18/s18-full-window-light.png |
| Mini window | ../design/shots/s18/s18-mini-light.png |
| Settings | ../design/shots/s18/s18-settings-light.png |
