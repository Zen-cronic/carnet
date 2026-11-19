# Pre-registration: does a past-mistakes tool make on-device tool calls worth keeping? (2026-11-18)

Written and committed before any run of the variants below.

## Why

On the iPhone 17 Pro, with the dictionary checker on, the dictionary tools (`lookupNoun`, `conjugate`, `agreement`) added nothing: tools off and tools on both state 0 wrong facts after the checker and catch 19 of 25 planted errors, while tools on doubles the median latency (3.4 s to 6.6 s) and raises false alarms from 1 to 3 (`eval/results/iphone17pro-2026-11-18-checked/`). The checker now does the fact-checking the tools were meant to do.

The question here: if the tool call instead hands the model something it cannot know on its own, the learner's own past mistakes, does the call pay for itself?

## The tool

`pastMistakes` is a FoundationModels `Tool` the on-device model can call. It returns the learner's recorded past mistakes that are relevant to the sentence being checked, one line each: what they wrote, the fix, and the rule.

- **History.** In the app this is the learner's local mistake history. For this eval it is seeded from `eval/history/past-mistakes-seed.json`: 30 mistakes an A2-B1 learner made earlier (12 gender, 7 être/avoir, 4 participle agreement, 7 conjugation). The seed shares no sentence with the eval set and no word that decides a planted error (no *problème*, *voiture*, *aller*, *venir*...). It does share rule types, and some everyday nouns that appear correctly in eval sentences (*maison*, *plage*, *rue*, *musée*, *famille*, *métro*), which tests whether the history causes false alarms. `eval/test/past-mistakes-seed.test.ts` checks all of this and confirms every seed fact against the lexicon.
- **Argument.** `words`: the words the model wants to check. The tool also knows the sentence being checked (the app holds it), and matches against both, so the model's choice of argument cannot starve it.
- **Relevance** (deterministic code, no model):
  - *Word match:* the entry's noun is a word of the sentence, or a word of the sentence is a form of the entry's verb (any agreed past participle, or any form in its présent, imparfait, futur, conditionnel or subjonctif table, from the bundled lexicon).
  - *Rule cue:* être/avoir and agreement entries when the sentence has a passé composé (a form of avoir or être followed by a past participle the lexicon knows); conditionnel entries when it has *si*; subjonctif entries when it has *que*; imparfait entries when it has *quand*, *autrefois* or a form of *étais*; futur entries when it has *demain* or *prochain(e)*. Gender and présent entries match by word only (a gender mistake on another noun says nothing about this one).
  - Word matches first, then at most 2 cue matches per mistake type, in seed order; at most 5 lines. No match returns "No past mistakes recorded for these words."
- **Prompt.** The variants with `pastMistakes` add, at the start of the existing instructions: "First call pastMistakes once: it returns mistakes this learner made before (what they wrote, the fix and the rule). Treat them as hints about what to check, not as proof: a past mistake does not mean this sentence has it." Everything else in the instructions is unchanged from the current tools-off and tools-on prompts.

## Variants

All three run on the 20-sentence kill test (`eval/killtest/sentences.json`), on-device route only, greedy sampling, 800-token cap, a new session per sentence, the dictionary checker on, in one app launch:

| Variant | Tools the model can call | Run name in the export |
|---|---|---|
| A | none (current tools-off prompt) | `tools_off` |
| B | `pastMistakes` | `past_mistakes` |
| C | `pastMistakes`, `lookupNoun`, `conjugate`, `agreement` | `past_mistakes_dict` |

Scored with `npm run eval:score`, B and C each against A. All three measures are read from the checked view (what the app shows).

## Keep rule

Keep tool calls (B or C) only if, against A:

1. planted errors caught is at least 1 higher, **or** false alarms is at least 1 lower; **and**
2. wrong grammar facts stated is not higher; **and**
3. median latency on the iPhone is at most 8 s. If a phone run is impossible, Simulator median latency at most 1.5 times A's Simulator median, marked provisional.

If both B and C pass, keep the one with more caught, then fewer false alarms, then lower latency. If neither passes, drop tool calls: the default check is the model with no tools plus the dictionary checker, and the dictionary tools stay available behind a flag for an explanation path.

## Ground rules

- One scored run per variant. No change to the prompt, the seed or the matching after the first scored run. A crash or an export bug may be fixed and the run repeated; that would be recorded. A model that does not call the tool is a result, not a bug.
- Accuracy is measured on the Simulator (greedy decoding gives byte-identical answers on the Simulator and the phone, seen on the earlier runs). If the phone is available, the same build runs there for latency, its accuracy is reported too, and where the two differ the phone numbers decide.
- A should reproduce the tools-off answers of the earlier runs; any difference is reported.
- Results go to `eval/results/2026-11-18-past-mistakes/` with the decision, whichever way it goes.
