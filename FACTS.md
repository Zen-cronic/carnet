# Facts behind the numbers

Every number the README states, where its data lives, and how to recompute it. Rows marked **CI** are recomputed from the recorded run by `npm test` (`eval/test/claims.test.ts`), which fails if the README and the data stop agreeing. The others are rerun with the scorer named in the row.

## The everyday check (pre-registered accuracy test)

20 learner-style sentences with 25 planted errors and 3 correct sentences (`eval/killtest/sentences.json`). Every gold fact is checked against Lexique 3.83 by `npm run eval:check-gold`. Baseline: Apple's on-device model asked plainly with the same prompt, before the dictionary checker.

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Wrong grammar facts shown | 0 | `eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.json` (iPhone 17 Pro, iOS 26.7.1) | **CI** |
| Wrong grammar facts the model stated on its own | 3 | same run | **CI** |
| Planted errors caught | 19 of 25 | same run | **CI** |
| False alarms on the 3 correct sentences | 0 shown (the model alone: 1) | same run | **CI** |
| Median time per sentence | 3.3 s | same run | **CI** |
| The same answers on the earlier build on the iPhone | 19 of 25, 0 wrong facts, 0 false alarms, 3.2 s | `eval/results/2026-11-22-iphone/` | `npm run eval:score` |

## Measured choices

| Claim | Number | Source | Checked by |
|---|---|---|---|
| Dictionary tools on the device catch no more and are slower | 19 of 25 either way; 6.6 s against 3.4 s | `eval/results/iphone17pro-2026-11-18-checked/` | `npm run eval:score` |
| Past mistakes given to the model make it worse | 12 of 25 against 19; 9 false alarms against 1 | `eval/results/2026-11-18-past-mistakes/` | `npm run eval:score -- --on past_mistakes` |
| "Why?" without tools | 0 wrong facts shown, 4 visible dictionary overrides, 1.9 s median | `eval/prereg/why-tools-off-2026-11-22.md`, `eval/results/2026-11-22-why-tools-off/` | `npm run eval:score-why` |
| Challenge review order | 5 of 5 wrong calls overturned, 5 of 5 right calls upheld, 0 wrong facts, 0.9 s median | `eval/results/2026-11-21-var-latency/` | `npm run eval:score-challenge` |
| Weekly plan check | 13 of 13 focuses from the notebook, 0 wrong facts shown | `eval/results/2026-11-20-weekly-plan/` | `npm run eval:score-plan` |
| Speech engine choice | `SpeechTranscriber` fr-CA, picked by its word error rate in a pre-registered measurement | `eval/prereg/speaking-2026-11-21.md`, `eval/results/2026-11-21-speaking/` | `npm run eval:score-speaking` |

## The Built with Firebase table

| Claim | Source | Checked by |
|---|---|---|
| Every file the table cites exists, and one of them imports that row's Firebase module | README "Built with Firebase", `ios/Carnet/` | **CI** (`eval/test/sponsor-claims.test.ts`) |
| Every Gemini model the README names is one of the app's default models | README, `ios/Carnet/Setup/CloudModelConfig.swift` | **CI** (same test) |
| Every Remote Config key the README names is in the repo's template and declared by the app | `remoteconfig.template.json`, `ios/Carnet/Setup/CloudModelConfig.swift`, `ios/Carnet/Setup/AppCheckConfig.swift` | **CI** (same test) |

## Known limits

The limits we found ourselves are in the README, under "What we'll tell you before you find it".
