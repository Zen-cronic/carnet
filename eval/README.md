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

| Measure | How it is counted |
|---|---|
| Wrong grammar facts stated | Every fact the model listed (gender, auxiliary, verb form, agreement) is checked against the lexicon. Gender and auxiliary claims written in the explanation text are checked too. Facts about words not in the lexicon are counted as unverifiable, not wrong. |
| Planted errors caught | An error counts when the model's span overlaps the wrong words and its correction contains the right form, or when its corrected sentence contains the right form and drops the wrong one. |
| False alarms | Mistakes reported on the 3 correct sentences. |
| Median latency | Wall-clock time per sentence on the device. |

The scorer's facts are the model's own output before any check by the app. In the product, code then checks each fact against the lexicon and marks it.
