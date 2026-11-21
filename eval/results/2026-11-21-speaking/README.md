# Dictation measurement, 2026-11-21

Pre-registration: `eval/prereg/speaking-2026-11-21.md` (commit 3031156), amendment 1 (commit e804b18, written before the Mac run). Scored with `npm run eval:score-speaking -- <file>`.

## Where each engine could run

| Engine | iOS 26.5 Simulator | Mac (Apple M5 Pro, macOS 26.5.1) |
|---|---|---|
| `DictationTranscriber` | fr-CA and fr-FR supported, assets installed and reserved, but the analyzer offers no audio format: every clip fails ("no audio format") | runs, fr-CA and fr-FR installed on first use |
| `SpeechTranscriber` | `isAvailable` is false | runs, fr-CA already installed, fr-FR installed on first use |
| `SFSpeechRecognizer`, on-device required | `supportsOnDeviceRecognition` is true, but every clip fails with `kLSRErrorDomain 300 "Failed to initialize recognizer"` | not measured: the tool doesn't ask for permission, and the Mac hadn't given it |

The Simulator can't run any of Apple's on-device speech models, so no accuracy number comes from it (`simulator/`, two attempts). The numbers below are from the Mac (`mac/`), the proxy added by amendment 1.

## Results on the Mac (bars: WER ≤ 15%, form kept in ≥ 12 of 15, median ≤ 2 s after the audio ends)

| Engine | Locale | Voice | WER | Form kept | "?" written | Median latency | Bars |
|---|---|---|---|---|---|---|---|
| **SpeechTranscriber** | **fr-CA** | **Amélie (primary)** | **0.0%** | **13/15** | 0/15 | **0.07 s** | **pass** |
| DictationTranscriber | fr-CA | Amélie (primary) | 3.1% | 12/15 | 13/15 | 0.03 s | pass |
| SpeechTranscriber | fr-FR | Amélie | 0.0% | 13/15 | 0/15 | 0.10 s | pass |
| DictationTranscriber | fr-FR | Amélie | 4.7% | 12/15 | 13/15 | 0.03 s | pass |
| SpeechTranscriber | fr-CA | Thomas | 3.9% | 9/15 | 0/15 | 0.09 s | form fails |
| DictationTranscriber | fr-CA | Thomas | 4.7% | 11/15 | 11/15 | 0.02 s | form fails |
| SFSpeechRecognizer | both | both | not measured | | | | |

Per-clip transcripts: `mac/score.json`.

## Decision (the pre-registered rule)

Both iOS 26 engines pass all three bars in fr-CA on the primary voice. The rule takes the lower WER, so the Speak tab's microphone uses **`SpeechTranscriber`, fr-CA, on-device**.

What the misses look like, and why the choice matters for a grammar app:

- `DictationTranscriber` misheard verb endings, exactly the facts the grammar check looks at: *Vous livrez* → *Vous livrer*, *Offrez-vous* → *Offre-vous*, *places libres* → *places libre*. The learner would be marked wrong for a mistake they never made. `SpeechTranscriber` got all three right.
- On single short clips `SpeechTranscriber` wrote no question marks, so a yes/no question carried only by the rising tone (*Vous livrez à domicile*) is not counted as a question. On a longer recording of five questions with pauses (`eval/speaking/fixtures/cafe-job.json`) it wrote "?" after four of them. The screen says what makes a sentence count, and the learner can add "?" by editing.

## Limits

- Synthetic voices (macOS `say`) are clean and steady. A real learner on a real iPhone will do worse, so these numbers are a ceiling.
- The Mac is a proxy: same Speech framework and model family, different hardware and possibly a different model version. Latency on an iPhone is likely higher than 0.1 s.
- The keyboard's own dictation can't be driven by code; it was not measured. The Speak tab keeps it as the fallback.
- The real test is a learner's own voice on an iPhone, not yet run.

## Kill test after the Speak tab

The 20-sentence kill test, rerun on the Simulator build with the Speak tab (`killtest/`), gives the same answers as the last run (`eval/results/2026-11-20-c2-ledger/`): 19/25 caught with tools off and on, 0 wrong facts shown, the same 3 raw wrong facts with tools off and the same 2 with tools on, median 3.5 s with tools off. Tools on took 12.4 s against 10.3 s; the Simulator shares the Mac with other work, and the everyday check runs with tools off.
