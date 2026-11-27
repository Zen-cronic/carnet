# Chrome runs

Model answers from Chrome's built-in model, called through Firebase AI Logic with `InferenceMode.ONLY_ON_DEVICE` from a test page in installed Chrome 158 on a MacBook. One answer per line: the sentence, the model's answer as it came back, where it ran (`inferenceSource`), whether it was retried after an answer that couldn't be decoded, and the time.

The test page, unlike the extension, also set up App Check, so it loaded Google's reCAPTCHA script. In the 2026-11-26 run the page's network log held only those script loads: no request to App Check and none to a Gemini endpoint.

| File | What it is |
|---|---|
| `runs/chrome-2026-11-26.jsonl` | The run behind Chrome's numbers in the README: the 20 accuracy-test sentences (`../../eval/killtest/sentences.json`) and the 80 correct sentences in `heldout-2026-11-26.json`, with the prompt and checker the extension ships. One run, scored as it came out |
| `runs/chrome-2026-11-22.jsonl`, `runs/chrome-2026-11-23.jsonl` | Two earlier runs on older checker rules. Their answers are part of the comparison with the Swift checker (`../oracle/`) |
| `heldout-2026-11-26.json` | 80 correct everyday sentences, written before the 2026-11-26 run and not changed after it |

Recompute the numbers with `npm run score:chrome`.
