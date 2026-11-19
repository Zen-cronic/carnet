# Eval: does the on-device model make up grammar?

`killtest/sentences.json` holds 20 learner-style French sentences: 17 with 25 planted errors and 3 correct control sentences.

| Error type | Count | Example |
|---|---|---|
| gender | 11 | *la problème* → *le problème* |
| conjugation | 7 | *vous faisez* → *vous faites* |
| auxiliary (être/avoir) | 4 | *j'ai allé* → *je suis allé* |
| past participle agreement | 3 | *elle est tombé* → *elle est tombée* |

Each planted error carries the one grammar fact that decides it, and `npm run eval:check-gold` confirms every one of those facts against the published lexicon (`lexicon/data/lexicon-fr.json`, from Lexique 3.83). The answer key is checked by published data, not by us.

## How a run is made

The app's Measure screen (top-right gauge icon) sends each sentence to Apple's on-device model through Firebase AI Logic twice:

- **Tools off:** the plain model, asked to find the mistakes and list the grammar facts it used.
- **Tools on:** the same model and prompt, plus three dictionary tools (`lookupNoun`, `conjugate`, `agreement`) it must call before stating a fact.

Both runs use the on-device route only (no cloud fallback) and greedy sampling. The screen saves one JSON file (`killtest-<time>.json`) to the app's Documents folder.

## Scoring

```bash
npm run eval:score -- path/to/killtest-<time>.json --out eval/results/<name>.json
```

An export with more than two runs (launch the app with `-killTestVariants tools_off,past_mistakes,past_mistakes_dict`) is scored one pair at a time: `--off <run>` and `--on <run>` pick the two runs by name (default `tools_off` and `tools_on`).

| Measure | How it is counted |
|---|---|
| Wrong grammar facts stated | Every fact the model listed (gender, auxiliary, verb form, agreement) is checked against the lexicon. Gender and auxiliary claims written in the explanation text are checked too. Facts about words not in the lexicon are counted as unverifiable, not wrong. |
| Planted errors caught | An error counts when the model's span overlaps the wrong words and its correction contains the right form, or when its corrected sentence contains the right form and drops the wrong one. |
| False alarms | Mistakes reported on the 3 correct sentences. |
| Median latency | Wall-clock time per sentence on the device. |

### Two views: the model alone, and what the app shows

Each answer is exported twice:

- **raw** (`output`): the model's answer exactly as it came back.
- **checked** (`checked`): the same answer after the app's dictionary checker (`ios/Carnet/AI/AnswerChecker.swift`) ruled on every grammar fact in it. A fact the dictionary contradicts is replaced with the dictionary's value when it has a single answer, and dropped when it does not (a participle agreement that depends on the subject). A fact the dictionary cannot check stays, marked unverified. Double-gender nouns and verbs that take either auxiliary are never corrected. The checker does not rewrite the corrected sentence or the corrections, so it cannot change how many planted errors are caught. What it did is exported per answer in `check`.

`npm run eval:score` prints both views when the export has them, and two verdicts: the model alone (raw tools off vs raw tools on) and the product (raw tools off, the plain model, vs checked tools on). The scorer applies the same lexicon rules to both views; it is not the app's checker, so any fact the checker lets through that the lexicon contradicts still counts as wrong.

If the model's answer cannot be decoded (greedy decoding can repeat one token until the JSON breaks), the app asks once more with seeded sampling; `retried` marks those answers and the latency includes both attempts.
