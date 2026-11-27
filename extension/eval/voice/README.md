# Voice input test

How well Chrome turns spoken French into text on this computer, for the Speak button in the page chat. Everything runs on the Mac: the audio is made with the system's French voices (`say`) and ffmpeg, Chrome transcribes it on the device, and the scoring is plain code. No cloud speech service is used, for transcribing or for scoring.

## The test set

`sentences.json`: 20 everyday sentences about school, work, shopping, friends and going out, short and medium length. Five keep a learner's mistake on purpose ("la match", "j'ai allé", "un robe", "si il", "que je vais"). A good transcript writes the mistake down as it was said; a transcript that quietly fixes it counts one word wrong, because the learner didn't say that word and the check would then miss the mistake.

`make-audio.ts` makes 160 clips (16 kHz mono WAV, plus the same audio as Opus in WebM, which is what Chrome's recorder hands over):

| Condition | Voices | Clips |
|---|---|---|
| Clean | Thomas, Jacques, Flo (France), Amélie | 80 |
| Light room noise: pink noise about 25 dB under the speech, short echo | Eddy (France), Sandy (France) | 40 |
| Low bitrate: an Opus round trip at 12 kbit/s | Shelley (France), Rocko (France) | 40 |

"Noisy" below means the noise and low-bitrate clips together (80). They use different voices from the clean clips. Each clip has half a second of quiet before the speech and most of a second after it, like pressing Speak, talking, then pressing Stop.

## Scoring

`../../src/chat/words.ts` and `score.ts`. Case, punctuation, curly apostrophes and hyphens don't count; accents do. Small numbers written as digits count as the words ("8h" is "huit heures").

- **WER**: words wrong (substituted, missing or added) divided by the words said, per clip.
- **Exact**: no word wrong.
- **Usable**: at most one word wrong, which is quick to fix in the message box before sending.
- **Latency**: from the end of the speech (pressing Stop) to the text in the box.

## The bar

Written down before any option was run, and not changed after.

An option passes when, on this Mac with Chrome 158:

1. the median WER on the clean clips is **10% or less**,
2. at least **70%** of clean clips are usable (14 of 20 sentences), and
3. at least **60%** of noisy clips are usable (12 of 20 sentences).

Latency and how many learner mistakes are kept are reported for every option but are not part of the pass.

If no option passes, voice input is called experimental.

## Results

One run of each option on 2026-11-27: Chrome 158.0.8127.37 on a MacBook (Apple M5 Pro), with Chrome's internet cut off for the whole run (`runs/environment.json`). One line per clip in `runs/<option>.jsonl`; recompute with `node eval/voice/report.ts`.

**No option passes the bar.** The best is Chrome's speech recognition with `processLocally`, run through the extension's own code (`sr-product`): on clean clips the median WER is 0% and 14 of 20 sentences are usable, which meets the first two conditions, but on noisy clips only 10.5 of 20 are usable, against the 12 needed. So voice input is called experimental.

| option | clean median WER | clean mean WER | clean exact | clean usable | noisy median WER | noisy usable | latency p50 | latency p90 | mistakes kept | errors | bar |
|---|---|---|---|---|---|---|---|---|---|---|---|
| sr-product | 0.0% | 12.3% | 49/80 | 56/80 (14.0 of 20) | 12.5% | 42/80 (10.5 of 20) | 0.00 s | 0.00 s | 21/40 | 0 | fail |
| sr-local | 0.0% | 10.9% | 53/80 | 60/80 (15.0 of 20) | 12.5% | 41/80 (10.3 of 20) | 0.00 s | 0.00 s | 21/40 | 0 | fail |
| sr-local-tail | 0.0% | 13.1% | 45/80 | 56/80 (14.0 of 20) | 17.4% | 40/80 (10.0 of 20) | 0.83 s | 0.83 s | 18/40 | 0 | fail |
| lm-shipped | 3.6% | 19.1% | 40/80 | 48/80 (12.0 of 20) | 57.1% | 16/80 (4.0 of 20) | 0.56 s | 0.64 s | 15/40 | 0 | fail |
| lm-strict | 10.0% | 20.4% | 37/80 | 47/80 (11.8 of 20) | 52.3% | 18/80 (4.5 of 20) | 0.61 s | 0.75 s | 19/40 | 0 | fail |
| lm-strict-16k | 3.6% | 20.9% | 40/80 | 48/80 (12.0 of 20) | 56.3% | 17/80 (4.3 of 20) | 0.56 s | 0.65 s | 15/40 | 0 | fail |
| lm-strict-wav | 0.0% | 20.1% | 41/80 | 49/80 (12.3 of 20) | 50.0% | 16/80 (4.0 of 20) | 0.56 s | 0.61 s | 18/40 | 0 | fail |
| lm-strict-blob | 8.6% | 21.1% | 38/80 | 44/80 (11.0 of 20) | 52.3% | 15/80 (3.8 of 20) | 0.56 s | 0.61 s | 18/40 | 0 | fail |
| lm-strict-cold | 5.0% | 20.6% | 40/80 | 47/80 (11.8 of 20) | 50.0% | 17/80 (4.3 of 20) | 0.55 s | 0.61 s | 16/40 | 0 | fail |
| lm-clone | 7.1% | 23.5% | 39/80 | 46/80 (11.5 of 20) | 57.1% | 14/80 (3.5 of 20) | 0.43 s | 0.50 s | 14/40 | 0 | fail |
| lm-fewshot | 0.0% | 15.6% | 45/80 | 54/80 (13.5 of 20) | 26.1% | 29/80 (7.3 of 20) | 1.02 s | 1.07 s | 21/40 | 0 | fail |
| lm-vote | 0.0% | 19.4% | 43/80 | 50/80 (12.5 of 20) | 50.0% | 19/80 (4.8 of 20) | 1.12 s | 1.19 s | 21/40 | 0 | fail |

"Usable" counts clips with at most one word wrong; "of 20" scales the count to 20 sentences. Latency runs from the end of the speech (Stop) to the text in the box: the speech recognition shows the words while the speaker talks, so Stop to text is under 0.1 s on almost every clip (the worst was 5.0 s, once).

What each option is (all in `run-chrome.ts`):

| Option | What it does |
|---|---|
| `sr-product` | Chrome's speech recognition with `processLocally`, through the extension's `recognizeLocally` (continuous, words as they come, Stop when the clip ends). What Speak uses |
| `sr-local` | The same recogniser in a plainer set-up: settled results only |
| `sr-local-tail` | The same, waiting after Stop until the recogniser has been quiet for 0.8 s |
| `lm-shipped` | Chrome's built-in model with audio input, as the extension had it: the WebM recording as an AudioBuffer, a short instruction after it |
| `lm-strict` | A transcription-only system prompt (write exactly what was said, keep mistakes, add nothing), French audio declared, the audio alone in the turn |
| `lm-strict-16k` | `lm-strict` with 16 kHz mono audio and the quiet before and after trimmed |
| `lm-strict-wav`, `lm-strict-blob` | `lm-strict` with a 16 kHz WAV file, or the WebM recording, passed as a Blob |
| `lm-strict-cold` | `lm-strict-16k` asking for temperature 0.1 and top-K 1 (Chrome 158 exposes no parameters to an extension page) |
| `lm-clone` | One session made ahead of time, a clone per recording |
| `lm-fewshot` | Two worked examples (other sentences, another voice) before the recording |
| `lm-vote` | `lm-strict-wav` twice; the transcript is marked unclear when the two share less than 80% of their words |

### Findings

- **The voice matters more than the option.** With the two natural-sounding voices, Thomas and Amélie, `sr-product` got 19 of 20 sentences usable each on clean audio (19 and 17 exact). With Jacques and the formant voices, which sound robotic (Flo, Eddy, Sandy, Shelley, Rocko), it got 8 to 12 of 20. The noisy clips use only formant voices, so they test robotic speech and degraded audio together.
- **The two engines fail in opposite ways.** The speech recognition leaves out stretches of words, at the start, middle or end of a sentence ("Tu veux manger une pizza après le match ?" came back as "après le match" for two voices). It rarely writes a word that wasn't said. The built-in model writes fluent French that wasn't said ("Je cherche un pull bleu en taille moyenne." came back as "Je cherche une blonde taïwanaise.").
- **The built-in model invents French from silence.** In an earlier smoke test, Chrome's fake microphone delivered only silence (sandboxed, it can't read its audio file) and the model still answered with sentences such as "Oui, je cherche des photos de la planète Mars." Speak no longer sends a silent recording to the model.
- **Chrome 158 has one on-device recognition mode for French.** The recogniser's `quality` setting defaults to "command"; "dictation" and "conversation" report `unavailable` for fr-FR (and en-US), online or offline (`runs/diagnostics/sr-packs.jsonl`). Playing the clip at 16 kHz, 10 dB quieter, with a faint noise floor, with two seconds of lead-in or as a single utterance didn't bring the missing words back (`runs/diagnostics/`). Neither did playing only the missing part on its own.
- **Prompt changes moved the built-in model by little.** The strict prompt, 16 kHz audio, WAV or Blob input, low temperature and a cloned session all stayed within a few clips of `lm-shipped`. Two worked examples helped most on noisy clips (7.3 of 20 usable, against 4.0), but they would mean shipping recordings with the extension.
- **The vote is a good warning, not a fix.** In `lm-vote`, 60 of the 63 transcripts marked unclear had two or more words wrong; 31 bad transcripts weren't marked. Speak uses it when it has to fall back to the built-in model. The speech recognition's own confidence was 1.00 on every result, so it can't warn this way, and a cross-check against one model pass marked 25 good transcripts out of 71 marked, too many false alarms to show.
- **The recogniser downloads once.** In a fresh Chrome profile, `SpeechRecognition.available()` reports fr-FR as `downloadable` until `SpeechRecognition.install()` is called from a click, even when the model files are already on the computer; then it reports `available` and works with the internet off. The French files are about 230 MB.
- **Scored as written down beforehand.** "9h30" for "neuf heures et demie" counts two words wrong: the scoring treats digits as the words said, and "trente" isn't "et demie".

### Supplementary set

Added after the first runs showed the split by voice, so it is not part of the bar: the same noise and low-bitrate versions with the two natural-sounding voices, Thomas and Amélie (80 clips; `node eval/voice/make-audio.ts --set supplementary`, `--set supplementary` for the runner and the report; lines in `runs/supplementary/`).

| option | noisy median WER | noisy usable | latency p50 | latency p90 | mistakes kept | errors |
|---|---|---|---|---|---|--- |
| sr-product | 0.0% | 74/80 (18.5 of 20) | 0.00 s | 0.00 s | 18/20 | 0 |
| sr-local | 0.0% | 75/80 (18.8 of 20) | 0.00 s | 0.00 s | 18/20 | 0 |
| lm-shipped | 0.0% | 71/80 (17.8 of 20) | 0.49 s | 0.53 s | 13/20 | 0 |
| lm-strict-wav | 0.0% | 70/80 (17.5 of 20) | 0.56 s | 0.60 s | 17/20 | 0 |
| lm-vote | 0.0% | 73/80 (18.3 of 20) | 1.11 s | 1.22 s | 17/20 | 0 |

## Run it

```bash
node eval/voice/make-audio.ts                        # about a minute; writes eval/voice/out/
npm run build
CARNET_CHROME_PROFILE=<a Chrome profile that holds the on-device model> node eval/voice/run-chrome.ts <option> [<option> …]
node eval/voice/report.ts                            # the tables, from eval/voice/runs/
```
