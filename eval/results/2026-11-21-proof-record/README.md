# Kill test on the dictionary record build (2026-11-21)

The dictionary record adds a screen and one counting call after each check (Write and Speak). It
doesn't change the check itself, so the 20-sentence kill test was run again to confirm that: iOS 26.5
Simulator (iPhone 17 Pro), Apple Foundation Models through Firebase AI Logic, DEBUG `-autorunKillTest`,
started 17:50 EST. Scored from the repository root with `node eval/scripts/score.ts eval/results/2026-11-21-proof-record/killtest-2026-11-21T23-01-11Z.json --out eval/results/2026-11-21-proof-record/killtest.score.json`.

| View | Tools | Caught | Wrong facts | False alarms on clean sentences |
|---|---|---|---|---|
| shown | off | 19 / 25 | 0 | 0 |
| shown | on | 19 / 25 | 0 | 2 |
| raw (model alone) | off | 19 / 25 | 3 | 1 |
| raw (model alone) | on | 19 / 25 | 2 | 3 |

All 40 answers (20 tools off, 20 tools on) are the same as in `../2026-11-21-review-fixes-2/`
(`killtest-2026-11-21T17-20-11Z.json`), item for item.

Median time per sentence was 6.4 s with tools off (19.1 s with tools on), against 3.5 s in the
earlier run. The answers are identical, so the difference is the Mac: several other Simulators were
running at the same time (load average about 6). The phone numbers in the README come from the
iPhone 17 Pro run, not from this one.
