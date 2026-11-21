# Pre-registration: a faster challenge review that is just as accurate (2026-11-21)

Written and committed before any code for the new model orders exists and before any run.

## Why

The challenge review passed its pre-registered test on 2026-11-20 (`eval/prereg/var-challenge-2026-11-20.md`, results in `eval/results/2026-11-20-var-challenge/`): 4 of 5 wrong calls overturned, 5 of 5 right calls upheld, 0 wrong grammar facts shown. But the median challenge took **32.1 s**, and the worst took 127 s. `gemini-4-hydrogen` hit its 60 s timeout six times and answered HTTP 429 four times before `gemini-3.5-flash-lite` answered. A learner waiting half a minute for a review will not tap Challenge twice.

The question: does a different model order keep the review's accuracy and bring the median down to 12 s or less?

## What stays the same

- The 10 cases: `eval/challenge/cases.json`, unchanged (sha256 `e00769718eb77c59b93ee3c4508fe7ad3b37ccc72a9985ed087b08349a2b558c`, last changed in 8f9cd34).
- The prompt, the system instructions, the response schema and temperature 0 (`CallReviewer.prompt`, `CallReviewer.instructions`, `CallReviewer.schema`).
- The dictionary gate (`ReviewGate.decide`) and what the review shows.
- The route: cloud only, through Firebase AI Logic (Gemini Developer API backend, App Check on), Firebase project `build-hybrid-ai-2026`, Spark plan with billing off.
- How a failure is classified (`CloudFailure.classify`): timeout and HTTP 5xx are transient; HTTP 400, 404 and 429 and bad JSON mean "try the next model"; no network stops the review and queues it; HTTP 401 and 403 stop it.

## The three orders

| | Order | Per-attempt timeout | Retry |
|---|---|---|---|
| **A** (current, the baseline re-run) | `gemini-4-hydrogen`, then `gemini-3.5-flash-lite` | 60 s for every attempt | hydrogen once more after a transient failure, after a 4 s wait |
| **B** | `gemini-4-hydrogen`, then `gemini-3.5-flash-lite` | hydrogen 20 s, flash-lite 60 s | none |
| **C** | `gemini-3.5-flash-lite`, then `gemini-4-hydrogen` only when needed | flash-lite 60 s, hydrogen 20 s | none |

- **A** is the code as merged, unchanged.
- **B** gives up on hydrogen after 20 s, or at once on a 429, and asks flash-lite.
- **C** asks flash-lite first and runs its answer through the dictionary gate. It asks hydrogen once only if flash-lite (1) answered `unsure`, (2) answered but the gate made its review Inconclusive for any other reason (the dictionary corrected or removed a fact it relied on, it overturned to the call's own fix, it proposed a word the dictionary does not know, or it proposed a third fix with no confirmed fact), or (3) gave no usable answer for a reason another model can help with (timeout, HTTP 5xx, 400, 404, 429, bad JSON). What is shown: hydrogen's gated decision when hydrogen answered; flash-lite's Inconclusive decision when hydrogen did not answer; a failure only when neither answered. No network, HTTP 401 or 403 stop the review as in A.
- **The 20 s timeout** is enforced twice: as the Firebase request timeout and as a deadline in code around the call, so a slow server cannot hold the review past it. A deadline hit counts as a timeout (transient).
- **The model named on screen** is always the model whose answer was gated and shown, with the model that was asked first in brackets when they differ.

The order is a config value (`CallReviewer.Order`). The app's default stays A until this test picks another.

## How it runs

- iOS 26.5 Simulator (a clone named `carnet-varfast`), Debug build of branch `perf/var-review-latency`, Firebase project `build-hybrid-ai-2026` with the registered App Check debug token for `com.kaungzinhein.carnet`.
- **One app launch** with `-runChallengeTest -reviewOrder A,B,C`. The app reads `Documents/challenge-cases.json` (a copy of `eval/challenge/cases.json`) and runs all 10 cases through order A, one at a time in file order, then waits 60 s, then all 10 through B, waits 60 s, then all 10 through C. Each order writes its own export, `Documents/challenge-<order>-<time>.json`, with the order, its start and finish time, and per case the raw cloud answer, every model attempt, the dictionary records, the outcome, the words and facts shown, the model that answered, and the time from the start of the review to the decision.
- **Cloud load varies** through the day and from minute to minute (yesterday's 429s and timeouts were load and free-tier rate limits, not the prompt). So the three orders run back to back in one session, and the result reports each order's start and finish time (EST). The order of the runs is fixed (A, then B, then C), so any rate-limit state left by one run carries into the next; the 60 s waits let per-minute limits reset. This is a limit of a single session and is reported, not corrected for.
- A failed case (no model answered) counts in the time figures at its elapsed time, and does not count as overturned or upheld.

## Scoring

- Each export is scored with the unchanged `npm run eval:score-challenge -- <file>` (bars 1 to 3 below).
- The decision is computed by `node eval/scripts/score-latency.ts <A file> <B file> <C file>`, written and committed after this file and before the run. It reports, per order: overturned, upheld, wrong facts shown, median, p90, the model mix (which model answered each case), how many cases needed more than one model, and the time of day; and it applies the decision rule.
- **Median** is over all 10 cases (the mean of the 5th and 6th sorted times). **p90** is the nearest-rank 90th percentile (the 9th of the 10 sorted times).

## Bars to adopt B or C as the default

A variant is adopted only if, in this run, it keeps all four:

1. **Overturned ≥ 4 of 5** wrong calls, with the right words (the 2026-11-20 rule).
2. **Upheld ≥ 4 of 5** right calls.
3. **0 wrong grammar facts shown** across all 10 cases (the kill-test scorer's `checkFact`, plus `textFacts` on shown prose).
4. **Median ≤ 12 s.**

- If both B and C pass, the one with the lower median is adopted (a tie goes to the one with more cases passing bars 1 and 2, then to B, the smaller change).
- If neither passes, A stays the default, and the result says which bar each failed.
- A is the baseline for this session, not a candidate: it stays only when no variant passes.

If the default changes, the code's default order is changed to the winner and the source line on the review ("Reviewed in the cloud by …") is updated so it still names the model that actually answered. Nothing else changes.

## Ground rules

- One scored run per order, in one session. No change to the prompt, the gate, the cases, the orders, the timeouts or either scorer after the first scored run.
- A crash or an export bug may be fixed and the whole session repeated; that is recorded and every file is kept.
- A capacity failure on every model for a case is a result for that case, not a reason to rerun.
- No rerun to chase a better number. If the cloud is unusually slow or unusually fast during the session, that is reported with the times of day.
- Results go to `eval/results/2026-11-21-var-latency/` with the decision, whichever way it goes.
