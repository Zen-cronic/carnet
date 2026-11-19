# Do on-device tool calls pay for themselves? The past-mistakes tool (2026-11-18)

Pre-registered in `eval/prereg/past-mistakes-2026-11-18.md` (variants, keep rule, seed history) before any of these runs.

**Decision: drop tool calls.** Neither tool variant passes the keep rule. The default check is now the on-device model with no tools, followed by the dictionary checker (`SentenceChecker.Tools.default`). The dictionary tools stay available behind a flag (`SentenceChecker.Tools.explain`) for a "show me why" path. The past-mistakes tool stays in the code for this eval and is not used by the app.

## Setup

- The 20-sentence kill test (`eval/killtest/sentences.json`, 25 planted errors, 3 correct sentences). Apple's on-device model through Firebase AI Logic, on-device route only, greedy sampling, 800-token cap, a new session per sentence, the dictionary checker on. All three variants ran in one app launch.
- **A**: no tools (the current tools-off prompt). **B**: the `pastMistakes` tool. **C**: `pastMistakes` plus the three dictionary tools.
- `pastMistakes` returns the learner's recorded past mistakes that bear on the sentence (word matches first, then rule cues such as a passé composé or *si*; at most 5 lines). For the eval it reads a separate 30-mistake history (`eval/history/past-mistakes-seed.json`) that shares no sentence and no deciding word with the eval set (checked by `eval/test/past-mistakes-seed.test.ts`).
- Scored with `npm run eval:score -- <export> --on past_mistakes` (and `--on past_mistakes_dict`). Every measure is read from the checked view (what the app shows).

## Results

| Measure (checked view) | A: no tools | B: past mistakes | C: past mistakes + dictionary |
|---|---|---|---|
| Wrong grammar facts stated | **0** | 2 | 0 |
| Planted errors caught (of 25) | **19** | 12 | 11 |
| False alarms (3 correct sentences) | **1** | 9 | 10 |
| Median latency, Simulator (s) | **4.7** | 6.1 | 12.5 |
| Median latency, iPhone 17 Pro (s) | **3.3** | 4.4 | 7.1 |
| Answered on device | 19/20 | 20/20 | 20/20 |
| Retried after a decoding failure | 1 | 2 | 0 |
| Tool calls (of which pastMistakes) | 0 | 33 (33) | 89 (20) |
| Listed mistakes copied from the history | 0 of 43 | 34 of 58 | 43 of 65 |

Keep rule, against A: caught +1 or false alarms −1, and wrong facts not higher, and median iPhone latency at most 8 s.

| | Caught or false alarms better? | Wrong facts not higher? | Latency | Result |
|---|---|---|---|---|
| B | no (−7 caught, +8 false alarms) | no (2 vs 0) | yes (4.4 s) | **drop** |
| C | no (−8 caught, +9 false alarms) | yes (0 vs 0) | yes (7.1 s) | **drop** |

Files: `simulator-killtest-2026-11-19T03-51-30Z.json` (Simulator export, all three runs), `simulator-past_mistakes.score.*` and `simulator-past_mistakes_dict.score.*` (each against A). `iphone-killtest-2026-11-19T03-58-33Z.json` and `iphone-*.score.*`: the same build on an iPhone 17 Pro (iPhone18,1, iOS 26.7.1).

## What happened

- **The model copies the history into its answer.** The prompt says the past mistakes are hints, not proof. Even so, in B 34 of the 58 mistakes the model listed are past mistakes copied from the tool's reply, in 12 of 20 sentences. In C it was 43 of 65, in 16 sentences. On the correct sentence s13 (*Nous sommes partis tôt et nous sommes arrivés à l'heure*), B lists *avons partis*, *est arrivé*, *sont parti* and *tu es* as mistakes, none of which are in the sentence. On s18 it rewrote the learner's *resté* as *arrivé*. That is where the extra false alarms come from.
- **The copying pushes out real corrections.** With the history in context, the model fixes fewer of the sentence's own errors (12 and 11 of 25, against 19). One of B's two wrong facts is about a verb from the history (*jouer*, on s20), which is not in the sentence.
- **Slower, with a long tail.** On the iPhone, B's median is 4.4 s against 3.3 s, and two sentences (s07, s12) hit a decoding failure and took 21 s and 31 s before the retry answered (169 s and 268 s on the Simulator). C calls 4 to 5 tools per sentence and its median is 7.1 s, just under the 8 s bar.
- **Determinism held.** A's 20 answers are byte-for-byte the same as the tools-off answers of the earlier iPhone run (`../iphone17pro-2026-11-18-checked/`). All 60 answers on the iPhone are byte-for-byte the same as on the Simulator, so the accuracy rows are the same on both; only latency differs.
- The Simulator latencies are noisy: A's median was 4.7 s here and 3.5 s in an earlier attempt on the same day (that attempt was cut off before it finished because the harness that held its console stopped; it wrote no export). The phone latencies are the ones the rule uses. Both tool variants pass the latency bar; they fail on accuracy.

## What this does and does not show

- It shows that, for Apple's on-device model, putting a list of past mistakes in context makes the sentence check worse. The model does not keep "this learner's history" apart from "this sentence".
- It does not show that a learner's history is useless. It may still help where code, not the model, uses it: ranking which mistakes to drill, or a review screen ("you wrote *a resté* last week too"). That was not tested here.
- One seed history and one prompt wording, each fixed before the run. A different wording might copy less; per the pre-registration it was not tuned after seeing results.
