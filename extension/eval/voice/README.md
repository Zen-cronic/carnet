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

## Run it

```bash
node eval/voice/make-audio.ts                        # about a minute; writes eval/voice/out/
npm run build
node eval/voice/run-chrome.ts <option> [<option> …]  # see the file for the options and the Chrome profile it needs
node eval/voice/report.ts                            # the tables, from eval/voice/runs/
```
