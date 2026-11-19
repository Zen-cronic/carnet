# Preliminary runs in the iOS Simulator (2026-11-16)

These are early signals, not the headline. The iOS 26.5 Simulator on an Apple-silicon Mac runs Apple's on-device model through Firebase AI Logic (`SystemLanguageModel` reports "available"), so the full pipeline runs. The numbers that count come from an iPhone in airplane mode.

Both runs: 20 sentences, 25 planted errors, on-device route only, greedy sampling, a new session per sentence. Scored with `npm run eval:score -- <file>`.

| Run | What changed | Wrong facts, tools off → on | Caught (of 25), off → on | False alarms (3 correct sentences), off → on | Median s, off → on |
|---|---|---|---|---|---|
| a | Corrected sentence first, then the list of changes; `conjugate(verb, tense, person)` | 3 → **0** | 15 → 11 | 1 → 2 | 3.4 → 8.8 |
| b | Same, with `conjugate(verb)` returning the verb's whole table | 3 → 2 | 15 → **18** | 1 → 3 | 3.5 → 10.4 |

What the runs show:

- With a tense argument (run a), the model asked for the passé composé almost every time and then rewrote correct present or subjunctive verbs into the passé composé. Returning the whole table (run b) fixed most of that.
- The plain model's wrong facts are mostly noun genders (*devoirs* and *parents* called feminine). With tools on, the remaining wrong facts were an auxiliary (*arriver* with avoir) and a person (*viens* for *vous*).
- In the app, code checks every stated fact against the dictionary before it is shown, so a wrong fact is replaced, not displayed.
- In both runs, two tools-off calls (s01, s18) failed with a decoding error: the output could not be read into the result schema. A third, earlier configuration without a response-token cap also overflowed the 4,096-token context, so each check now caps its response at 800 tokens.

## Scorer correction (2026-11-18, applied to every run)
Found after the checked iPhone run. A planted error counted as caught through the corrected sentence only if that sentence no longer contained the wrong form, and the test was a plain substring check. When the wrong form is the start of the right one ("sont allé" / "sont allés", "ont né" / "sont nés", "sont sorti" / "sont sorties", "je lirai" / "je lirais"), a correct fix was scored as a miss. The check now matches whole words (`hasPhrase` in `eval/scripts/lib.ts`, with tests). The same rule was applied to every saved run and the score files were regenerated; the raw model outputs are unchanged. Effect on caught counts: tools off 15 → 19 on the iPhone runs; tools on 18 → 19 (only s07 changes). Earlier numbers in this README are the pre-correction scores.
