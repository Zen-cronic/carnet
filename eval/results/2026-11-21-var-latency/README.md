# Faster challenge review: three model orders on the same 10 cases (2026-11-21)

**Decision: C, flash-lite first, becomes the default.** Pre-registered in `eval/prereg/var-latency-2026-11-21.md` (commit 5cdc4f1) before any code for the new orders existed. The scorer was committed next (dab8c1f) and the orders after it (e64deee). This run used that frozen code.

| Order | Overturned (≥ 4/5) | Upheld (≥ 4/5) | Wrong facts shown (0) | Median (≤ 12 s) | p90 | Answered by | Cases that asked 2 models | Ran (EST) |
|---|---|---|---|---|---|---|---|---|
| **A** current: hydrogen 60 s + 1 retry, then flash-lite | 4/5 | 5/5 | 0 | 9.3 s | 127.2 s | flash-lite 10 | 10 | 11:18 to 11:25 |
| **B** hydrogen 20 s, no retry, then flash-lite | 4/5 | 5/5 | 0 | 1.1 s | 1.6 s | flash-lite 10 | 10 | 11:26 to 11:26 |
| **C** flash-lite, hydrogen only if needed | **5/5** | **5/5** | **0** | **0.9 s** | **1.0 s** | flash-lite 10 | 0 | 11:27 to 11:27 |

All three passed every bar. Under the pre-registered rule the lower median wins, so C is adopted (B also passed, at 1.1 s). Scored with `node eval/scripts/score-latency.ts` (`latency.score.txt`, `latency.score.json`) and, per order, the unchanged `npm run eval:score-challenge` (`challenge-<order>.score.txt` / `.json`). All on Saturday 2026-11-21, one app launch, 60 s pause between orders.

## Setup

- iOS 26.5 Simulator (clone `carnet-varfast`), Debug build of `perf/var-review-latency` at e64deee, one launch with `-runChallengeTest -reviewOrder A,B,C`.
- Firebase project `build-hybrid-ai-2026`, bundled `GoogleService-Info.plist`, bundle `com.kaungzinhein.carnet`, App Check debug provider with the registered token. No 401 or 403. Spark plan, billing off.
- Cases: `eval/challenge/cases.json`, unchanged. Prompt, schema, temperature 0 and the dictionary gate unchanged. No call sets a thinking level: the request's generation config has only temperature, the JSON response type and the schema, so each model runs at its own default.
- Exports: `challenge-A-2026-11-21T16-18-23Z.json`, `challenge-B-2026-11-21T16-26-33Z.json`, `challenge-C-2026-11-21T16-27-49Z.json`. Console lines: `console.txt`.

## What happened

- **gemini-4-hydrogen answered nothing in this session.** Order A asked it 14 times: 6 timeouts at about 61 s, 2 HTTP 500, 6 HTTP 429. Order B asked it 10 times: 10 HTTP 429, each in about 0.1 s. Order C never needed it. So every case in every order was answered by gemini-3.5-flash-lite, and the three orders differ in how long they take to reach it.
- **A is faster than yesterday only by luck.** Its median fell from 32.1 s (2026-11-20) to 9.3 s because 6 of today's 10 first calls hit 429 quickly instead of timing out. Its p90 is still 127 s: two 60 s timeouts and the 4 s backoff before flash-lite.
- **The extra overturn in C is not caused by the order.** On w4 (*sommes allés → avons allé*), flash-lite gave the right verdict in all three orders. In A it wrote its accents as HTML entities ("all&#233;s", "&#234;tre"), in B it dropped them ("alles", "1etre"). The dictionary did not know those forms and removed them, so the gate made the review Inconclusive and the call stayed as it was, as the gate is meant to do. In C it wrote clean accents ("allés", "être") and the overturn passed the gate. Same model, same prompt, temperature 0: this is run-to-run variation in flash-lite's output.
- **C's second-opinion path did not fire.** Flash-lite settled all 10 cases on its own, so hydrogen as a second opinion was not exercised live. It is covered by unit tests with a scripted model (unsure, failed gate, 429, timeout, both fail, offline).
- **The gate's activity:** A removed 2 cloud facts (w4), B removed 1 (w4), C removed 0. No fact was corrected, and every fact shown was one the dictionary confirmed.

## What changes in the app

- `CallReviewer.defaultOrder` is now C. A review asks gemini-3.5-flash-lite (60 s request timeout); it asks gemini-4-hydrogen once (20 s timeout, enforced in code too, no retry) only if flash-lite answers unsure, its review fails the dictionary gate, or it gives no usable answer. No network or a refused request stops the review as before.
- The source line still names the model that answered: "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary", or, after a second opinion, "Reviewed in the cloud by gemini-4-hydrogen after gemini-3.5-flash-lite couldn't settle it, checked against a French dictionary".
- Orders A and B stay in the code; Debug builds can pick one with `-reviewOrder A|B|C`.

## Known limits

- One session of 10 cases per order, on the Simulator, at one time of day. Cloud load varies, and today hydrogen was rate-limited or slow throughout.
- With C, most reviews now come from the smaller cloud model. The accuracy bars held for it here, and the dictionary gate is unchanged, but hydrogen's quality as a second opinion is untested on real calls.
- The orders ran in a fixed sequence (A, B, C), so any rate-limit state from A carried into B. B's ten fast 429s may reflect that.
- The on-device check was not rerun: this change touches only the cloud review route (`CallReviewer`, the review's source line and the Debug test runner).
