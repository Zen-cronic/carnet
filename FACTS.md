# Facts behind the numbers

Every number the README and `docs/technical.md` state, where its data lives, and how to recompute it. Rows marked **`npm test`** are recomputed from the recorded data by `npm test` (`eval/test/claims.test.ts`, `eval/test/sponsor-claims.test.ts`), which fails if the README and the data stop agreeing. The repo has no CI service, so run `npm test` yourself. The other rows are rerun with the scorer named in the row.

A **grammar fact** is one of four claims a model makes about a word: a noun's gender, whether a verb takes être or avoir in the passé composé, a conjugated verb form, or a past participle's agreement. The dictionary checker (`ios/Carnet/AI/AnswerChecker.swift`) rules on each one the model lists with a correction; in the model's explanation sentences it rules only on gender and être-or-avoir claims about the words being changed. A word that isn't in the dictionary is marked "Not checked".

## The everyday check (accuracy test fixed in advance)

20 learner-style sentences with 25 planted errors and 3 correct sentences (`eval/killtest/sentences.json`), committed with the scorer (1f6a815, 2026-11-16) before the first result was recorded. Every gold fact is checked against Lexique 3.83 by `npm run eval:check-gold`. Baseline: Apple's on-device model asked plainly with the same prompt, before the dictionary checker.

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Wrong grammar facts shown | 0 | `eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.json` (iPhone 17 Pro, iOS 26.7.1, a Debug build installed from Xcode) | **`npm test`** |
| Wrong grammar facts the model stated on its own | 3 | same run | **`npm test`** |
| Planted errors caught | 19 of 25 | same run | **`npm test`** |
| False alarms on the 3 correct sentences | 0 shown (the model alone: 1), counted on the 2 correct sentences that got an answer | same run | **`npm test`** |
| Median time per sentence | 3.3 s | same run | **`npm test`** |
| Sentences the model answered | 19 of 20; 1 call failed (s18, a correct sentence, a decoding failure after one retry) | same run | **`npm test`** |
| The same answers on the earlier build on the iPhone | 19 of 25, 0 wrong facts, 0 false alarms, 3.2 s | `eval/results/2026-11-22-iphone/` | `npm run eval:score` |
| The overrule quoted at the top of the README | "arriver takes être in the passé composé. Corrected by dictionary. The model said avoir." on *Le bus a arrivé à la gare à huit heures.* | `eval/results/2026-11-22-why-tools-off/README.md` (row e04, screen `eval/results/2026-11-22-why-tools-off/sim-why-e04.png`) | **`npm test`** |

## The "Your words were right" card

| Claim | Number | Source | Checked by |
|---|---|---|---|
| No live "Your words were right" card on 120 correct everyday sentences | 120 = 75 on the iPhone + 45 on the Simulator, 0 changes turned down | 75: `eval/results/2026-11-22-iphone/hunt.json`; 45: `eval/results/2026-11-21-try-it/hunt-round1.json` (25) and `eval/results/2026-11-21-try-it/hunt-round2.json` (20) | **`npm test`** |

## In Chrome (the extension)

One run on 2026-11-26: Chrome 158 on a MacBook, Chrome's built-in model through Firebase AI Logic (`ONLY_ON_DEVICE`), the prompt and checker the extension ships. The 20 accuracy-test sentences above plus 80 correct everyday sentences written before the run (`extension/eval/heldout-2026-11-26.json`). Scored by `extension/scripts/score-chrome.ts` with carnet's own scorer (`eval/scripts/lib.ts`).

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Correct held-out sentences that got a card | 5 of 80 | `extension/eval/runs/chrome-2026-11-26.jsonl` | **`npm test`** (`eval/test/chrome-claims.test.ts`) |
| Wrong grammar facts shown | 0 (the model stated 4 on its own) | same run | **`npm test`** |
| Planted errors caught | 23 of 25 | same run | **`npm test`** |
| False alarms on the 3 correct accuracy-test sentences | 0 | same run | **`npm test`** |
| Answered on the device | 100 of 100 | same run | **`npm test`** |
| Median time per sentence | 2.6 s | same run | **`npm test`** |
| The TypeScript checker gives the Swift checker's screens | 1,737 of 1,737 recorded answers, and 100 of 100 answers of this run | `extension/oracle/` | `npm test` in `extension/` (replay); `npm run oracle` in `extension/` rebuilds the Swift side |

The extension's page chat (talking about a web page) has no measured number. These numbers cover the sentence check only, which the chat also runs on the French you write in it.

## Measured choices

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Dictionary tools on the device catch no more and are slower | 19 of 25 either way; 6.6 s against 3.4 s | `eval/results/iphone17pro-2026-11-18-checked/` | `npm run eval:score` |
| Past mistakes given to the model make it worse | 12 of 25 against 19; 9 false alarms against 1 | `eval/results/2026-11-18-past-mistakes/` | `npm run eval:score -- --on past_mistakes` |
| "Why?" without tools | 0 wrong facts shown, 4 visible dictionary overrides, 1.9 s median | `eval/plans/why-tools-off-2026-11-22.md`, `eval/results/2026-11-22-why-tools-off/` | `npm run eval:score-why` |
| Challenge review order | 5 of 5 wrong corrections reversed, 5 of 5 right corrections kept, 0 wrong facts, 0.9 s median | `eval/results/2026-11-21-var-latency/` | `npm run eval:score-challenge` |
| Weekly plan check | 13 of 13 focuses from the notebook, 0 wrong facts shown | `eval/results/2026-11-20-weekly-plan/` | `npm run eval:score-plan` |
| Speech engine choice | `SpeechTranscriber` fr-CA, picked by its word error rate in a measurement planned in advance | `eval/plans/speaking-2026-11-21.md`, `eval/results/2026-11-21-speaking/` | `npm run eval:score-speaking` |

## What `gemini-4-hydrogen` did

The app asks it first for the weekly plan and the listening scenes, and for a Challenge review only as a second opinion (`ios/Carnet/Setup/CloudModelConfig.swift`, `ios/Carnet/Check/CallReviewer.swift`). On the free tier it takes 20 requests a day per Firebase project.

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Wrote the four listening packs that ship in the app | 4 of 4, each on the first try | each pack's `manifest.json` under `ios/Carnet/Resources/ListeningSeed/` (`writer.model`, `writer.attempts`) | **`npm test`** |
| Answered challenge reviews when it was asked first | 4 of the 10 cases | `eval/results/2026-11-20-var-challenge/` | `npm run eval:score-challenge` |
| Answered nothing in the later runs | 0 of 39 calls: 3 plans, 24 review calls, 12 thinking-level calls | `eval/results/2026-11-20-weekly-plan/`, `eval/results/2026-11-21-var-latency/`, `eval/results/2026-11-21-thinking-level/` | **`npm test`** |

## The Built with Firebase table and the Security table

| Claim | Source | Checked by |
|---|---|---|
| Every file the table cites exists, and one of them imports that row's Firebase module | README "Built with Firebase", `ios/Carnet/` | **`npm test`** (`eval/test/sponsor-claims.test.ts`) |
| Every Gemini model the README names is one of the app's default models | README, `ios/Carnet/Setup/CloudModelConfig.swift` | **`npm test`** (same test) |
| Every Remote Config key the README names is in the repo's template and declared by the app | `remoteconfig.template.json`, `ios/Carnet/Setup/CloudModelConfig.swift`, `ios/Carnet/Setup/AppCheckConfig.swift` | **`npm test`** (same test) |
| The plan and the scenes ask `gemini-4-hydrogen` first and `gemini-3.5-flash-lite` after it; a Challenge review asks flash-lite first | `ios/Carnet/Setup/CloudModelConfig.swift`, `ios/Carnet/Check/CallReviewer.swift`, `remoteconfig.template.json` | **`npm test`** (same test) |
| App Check is described as built and not enforced (or as enforced, with a date) | README "Security" | **`npm test`** (same test) |
| The 30-day clean-up of anonymous accounts is stated in the README and in the app's "What's stored" text | README "What we'll tell you", `ios/Carnet/FirstRun/OnboardingView.swift` | **`npm test`** (same test) |

## Known limits

The limits we found ourselves are in the README, under "What we'll tell you before you find it".
