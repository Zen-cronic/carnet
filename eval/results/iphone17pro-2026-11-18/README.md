# Kill test on an iPhone 17 Pro (2026-11-18)

The real-device run of the 20-sentence set: iPhone 17 Pro (iPhone18,1), iOS 26.7.1, Apple Intelligence on, `SystemLanguageModel` "available". Debug build of the current code (run b in `../simulator-2026-11-16/`: corrected sentence first, `conjugate(verb)` returns the whole table), launched with `-autorunKillTest`. On-device route only, greedy sampling, 800-token response cap, a new session per sentence. Scored with `npm run eval:score -- <file>`.

| Measure | Tools off | Tools on | Bar |
|---|---|---|---|
| Wrong grammar facts stated | 3 | **2** | tools on ≤ 1 (FAIL); tools off ≥ 2 (PASS) |
| Planted errors caught (of 25) | 15 | **18** | tools on ≥ 19 (FAIL) |
| False alarms (3 correct sentences) | 1 | 3 | — |
| Median latency (s) | 3.1 | **5.1** | ≤ 8 (PASS) |
| Answered on device | 18/20 | 20/20 | — |
| Failed calls | 2 (s01, s18: decoding error) | 0 | — |
| Tool calls | 0 | 80 | — |

**Verdict: FAIL** (wrong facts with tools on, and caught).

What the run shows:

- Every answered call reports the on-device model (`apple-foundation-models-system-language-model`); none went to the cloud. The route is on-device only, so a call fails rather than leaving the phone.
- Accuracy is identical to Simulator run b: all 40 outputs (20 tools off, 20 tools on) match it exactly, so the scores do too: same wrong facts (tools off: *devoirs* and *parents* called feminine, *trouver* agreement; tools on: *arriver* with avoir, *viens* for *vous*), same caught count, same two decoding failures. With greedy decoding the phone and the Simulator produce the same answers.
- Only latency differs: the phone is about twice as fast with tools on (5.1 s against 10.4 s in the Simulator), which clears the 8 s bar.
- In the app, code checks every stated fact against the dictionary before it is shown, so the two wrong tools-on facts would be replaced, not displayed.

## Scorer correction (2026-11-18, applied to every run)
Found after the checked iPhone run. A planted error counted as caught through the corrected sentence only if that sentence no longer contained the wrong form, and the test was a plain substring check. When the wrong form is the start of the right one ("sont allé" / "sont allés", "ont né" / "sont nés", "sont sorti" / "sont sorties", "je lirai" / "je lirais"), a correct fix was scored as a miss. The check now matches whole words (`hasPhrase` in `eval/scripts/lib.ts`, with tests). The same rule was applied to every saved run and the score files were regenerated; the raw model outputs are unchanged. Effect on caught counts: tools off 15 → 19 on the iPhone runs; tools on 18 → 19 (only s07 changes). Earlier numbers in this README are the pre-correction scores.
