# Kill test after the second round of review fixes (2026-11-21)

The fixes change what the check screen shows (a change the dictionary turns down keeps the learner's
words, and "autre", "seul" and similar words no longer decide an article's gender), so the 20-sentence
kill test was run again on the iOS 26.5 Simulator (iPhone 17 Pro, Apple Foundation Models through
Firebase AI Logic, DEBUG `-autorunKillTest`), and each export was scored with `npm run eval:score`.

| Run | Build | Started (EST) |
|---|---|---|
| `killtest-2026-11-21T17-06-07Z.json` | the fixes on the speaking merge | 12:01 |
| `killtest-2026-11-21T17-20-11Z.json` | the fixes on the Remote Config and tracing merge (branch head) | 12:15 |

Both runs give the same numbers as the run before these fixes (`2026-11-21-review-fixes`):

| View | Tools | Caught | Wrong facts | False alarms on clean sentences |
|---|---|---|---|---|
| shown | off | 19 / 25 | 0 | 0 |
| shown | on | 19 / 25 | 0 | 2 |
| checked | off | 19 / 25 | 0 | 1 |
| checked | on | 19 / 25 | 0 | 3 |
| raw (model alone) | off | 19 / 25 | 3 | 1 |
| raw (model alone) | on | 19 / 25 | 2 | 3 |

Median time per sentence: 3.5 s with tools off and 10.3 s with tools on (second run). The pass bar's
latency check fails with tools on, as in every run since 11-18. No sentence in either run produced a
change the dictionary turned down (the export's `shown.upheld` is empty throughout).

The recorded referee answers for the 10 pre-registered challenge cases (orders A, B and C in
`2026-11-21-var-latency`, and `2026-11-20-var-challenge`) were replayed offline through `ReviewGate`
on the branch head: the outcome and settled words are the same for 10 of 10 cases in each recording.
