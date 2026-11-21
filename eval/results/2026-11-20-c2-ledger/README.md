# Kill test after the mistake notebook

The 20-sentence kill test rerun on the Simulator (iOS 26.5, iPhone 17 Pro clone, Apple's on-device model through the host) after the Cloud Firestore notebook was added, to confirm it changes nothing on the check path. Started with `-autorunKillTest`, scored with:

```bash
npm run eval:score -- eval/results/2026-11-20-c2-ledger/simulator-killtest-2026-11-21T02-21-28Z.json --out eval/results/2026-11-20-c2-ledger/simulator-killtest.score.json
```

| Measure | Before (`2026-11-20-var-challenge`) | After |
|---|---|---|
| Planted errors caught, tools off (of 25) | 19 | 19 |
| Wrong facts shown, tools off | 0 | 0 |
| False alarms shown, tools off | 0 | 0 |
| Median latency, tools off | 3.6 s | 3.5 s |
| Wrong facts stated by the model, raw (off / on) | 3 / 2 | 3 / 2 |

Same wrong facts, same misses: the notebook is never part of a prompt, so the model's answers are the same.
