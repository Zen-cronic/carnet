# "Try it" step 2: looking for a live "Your words were right" card (2026-11-21)

Step 2 of "Try it in 60 seconds" shows the card Carnet shows when the French dictionary turns down
a change the model made to a word that was already right. Before labelling that step live, we looked
for an everyday sentence where the live on-device check produces the card.

Setup: iOS 26.5 Simulator (iPhone 17 Pro), Apple Foundation Models through Firebase AI Logic, the
everyday check (on-device only, no tool calls, greedy decoding), then the dictionary checker, as in
the app. Started with the Debug flag `-tryIt -tryItHunt` (`ios/Carnet/Eval/TryItHunt.swift`). Each
row records the model's raw answer, the cards shown and the changes turned down.

| File | Sentences | Runs each | Turned-down changes |
|---|---|---|---|
| `hunt-round1.json` | 25 correct everyday sentences (school, work, shopping, going out) | 2 | 0 |
| `hunt-round2.json` | 20 more, built around nouns the model called feminine in round 1 (parapluie, dentifrice, été, salle) | 1 | 0 |

- Greedy decoding gave the same answer twice for all 25 round-1 sentences.
- The model often states a wrong gender (*parapluie*, *dentifrice* and *été* called feminine), but on
  a "change" that leaves the words as they were. The app drops those, so there is nothing for the
  dictionary to turn down.
- "Après le cours, je range la salle." gives no change to *salle* live. The "le salle" answer used in
  the code review was a prepared probe, not a model recording.

So step 2 runs the live check first and labels it "Live result". When the live result has no
turned-down change (every run so far on the Simulator), the step says so and then shows a prepared
model answer that calls *salle* masculine, labelled "Prepared example, not a live check". That answer
goes through the real dictionary check on the phone. An iPhone's model may answer differently.

Step 3 (Challenge) is also a prepared call, labelled the same way: *viens* changed to *venez*, the
pre-registered challenge case w5 (`eval/challenge/cases.json`), the kind of person mix-up the
on-device model made in the accuracy test (sentence s17). The cloud review it starts is live.

## Kill test with onboarding and "Try it" in the build

The exam and level picked during onboarding are used only in code (the plan header, the Speak tab's
first role-play) and never reach a prompt; unit tests check the check's instructions for every exam
and level and scan the model-calling files. The 20-sentence kill test was run again on this build
(iOS 26.5 Simulator, DEBUG `-autorunKillTest`, started 19:32 EST) and scored with `npm run eval:score`:
`killtest-2026-11-22T00-37-54Z.json`.

| View | Tools | Caught | Wrong facts | False alarms on clean sentences |
|---|---|---|---|---|
| shown | off | 19 / 25 | 0 | 0 |
| shown | on | 19 / 25 | 0 | 2 |
| raw (model alone) | off | 19 / 25 | 3 | 1 |
| raw (model alone) | on | 19 / 25 | 2 | 3 |

Median 3.6 s per sentence with tools off and 10.7 s with tools on. Compared item by item with
`2026-11-21-review-fixes-2/killtest-2026-11-21T17-20-11Z.json`, all 40 answers (20 sentences, tools
off and on) are byte-identical: the model's output, the checked answer and what the screen shows.

After merging the third review round and the Dictionary record screen, the test was run again on the
merged build (started 19:40 EST): `killtest-2026-11-22T00-51-49Z.json`. Same numbers (19 / 25 caught,
0 wrong facts shown, 0 false alarms shown with tools off), and all 40 answers are byte-identical to
the run above and to `2026-11-21-review-xhigh/killtest-2026-11-21T23-02-47Z.json`. Median 4.3 s with
tools off and 11.8 s with tools on, with other Simulators running on the Mac.
