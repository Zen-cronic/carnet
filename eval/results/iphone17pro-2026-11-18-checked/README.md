# Kill test on an iPhone 17 Pro, with the dictionary checker (2026-11-18)

Same phone, OS, model, route and sentences as `../iphone17pro-2026-11-18/`: iPhone 17 Pro (iPhone18,1), iOS 26.7.1, Apple's on-device model through Firebase AI Logic, on-device route only, greedy sampling, 800-token cap, a new session per sentence. What changed is code after the model answers:

- **Dictionary checker** (`ios/Carnet/AI/AnswerChecker.swift`). Every grammar fact in the answer is confirmed, corrected from the lexicon when it has one answer, dropped when the lexicon disagrees but has no single answer, or kept as unverified. Gender and auxiliary claims in the explanation are checked when they are about a word the mistake is about. Double-gender nouns and verbs that take either auxiliary are never corrected. The checker does not touch the corrected sentence or the corrections.
- **One retry after a decoding failure**, with seeded sampling (a greedy retry would loop the same way).

The export carries both answers, so the scorer reports the model alone (raw) and what the app shows (checked). Scored with `npm run eval:score -- <file>`.

| Measure | Off, raw | On, raw | Off, checked | On, checked | Bar |
|---|---|---|---|---|---|
| Wrong grammar facts stated | 3 | 2 | 0 | **0** | on ≤ 1; off (raw) ≥ 2 |
| Planted errors caught (of 25) | 15 | 18 | 15 | **18** | on ≥ 19 |
| False alarms (3 correct sentences) | 1 | 3 | 1 | 3 | — |
| Median latency (s) | 3.4 | 6.6 | 3.4 | **6.6** | ≤ 8 |
| Answered on device | 19/20 | 20/20 | 19/20 | 20/20 | — |
| Failed calls | 1 (s18) | 0 | 1 | 0 | — |
| Retried after a decoding failure | 1 (s01, answered) | 0 | 1 | 0 | — |

**Verdict.** Model alone: FAIL (wrong facts and caught). Product (plain-model baseline vs checked tools-on answer): **FAIL on caught only** (18 of 25, bar 19). Wrong facts, baseline and latency pass.

What the run shows:

- The model's answers did not change: all 20 tools-on answers and 19 of 20 tools-off answers are identical to the 11-18 run (greedy decoding). The one difference is s01 tools off, which now answers after the retry instead of failing; s18 failed again on the retry.
- The checker corrected all five wrong facts the lexicon referee finds: tools on, *arriver* takes être (model: avoir) and *vous venez* (model: viens); tools off, *devoirs* and *parents* are masculine, and an agreement fact that gave the infinitive *trouver* was dropped. It also corrected one the referee cannot score: *né* (naître) takes être (model: avoir), on s14 tools on.
- Tools on, the checker confirmed 32 facts, corrected 3, dropped none and left 26 unverified (mostly facts about words that are not nouns or verbs, such as prepositions and pronouns, which the model files as facts).
- The checker cannot raise the catch count or remove false alarms: those come from the corrected sentence and the corrections, which it leaves as the model wrote them. The seven planted errors the scorer counts as missed with tools on are *j'ai allé* (s01), *a resté* (s02), *je lirai* (s07), *ont né* (s14), both errors in s17 (*vous venez* for the subjunctive, *mon fête*) and *je vais* for the imparfait (s20).
- Scorer note, not acted on: s07's corrected sentence does read *je lirais*, but the scorer's "drops the wrong form" test is a substring test and *je lirai* is a substring of *je lirais*, so it counts as missed. The scorer and pass bar are left unchanged for this run; with a whole-word test the count would be 19 of 25. The same applies to the earlier runs (s07 is fixed in their corrected sentences too).
- Median tools-on latency was 6.6 s here against 5.1 s on the earlier 11-18 run. The checker runs after the timer stops and takes well under a millisecond, so this is run-to-run variation on the phone (this was the third back-to-back run).

## Scorer correction (2026-11-18, applied to every run)
Found after the checked iPhone run. A planted error counted as caught through the corrected sentence only if that sentence no longer contained the wrong form, and the test was a plain substring check. When the wrong form is the start of the right one ("sont allé" / "sont allés", "ont né" / "sont nés", "sont sorti" / "sont sorties", "je lirai" / "je lirais"), a correct fix was scored as a miss. The check now matches whole words (`hasPhrase` in `eval/scripts/lib.ts`, with tests). The same rule was applied to every saved run and the score files were regenerated; the raw model outputs are unchanged. Effect on caught counts: tools off 15 → 19 on the iPhone runs; tools on 18 → 19 (only s07 changes). Earlier numbers in this README are the pre-correction scores.
