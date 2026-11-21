# Pre-registration: does a cloud review of a challenged correction get the call right? (2026-11-20)

Written and committed before any code for the review exists and before any run.

## Why

The on-device check (Apple Foundation Models through Firebase AI Logic) makes a call on each sentence: a change, the facts behind it. The dictionary checker already rules on every grammar fact the call states. It does not rule on the change itself: a card can show "téléphone is masculine, corrected by dictionary" under a change to *une nouvelle téléphone*, and some wrong changes carry no fact at all (*à l'heure → à une heure*).

The new step is a **challenge**. The learner taps Challenge on one correction card. That one correction goes to a larger model in the cloud for a review, the way a video referee reviews one on-field call. The cloud's answer goes through the same dictionary checker before anything is shown. The question: does that review overturn wrong calls and uphold right ones, without ever showing a wrong grammar fact?

## The review

- **Route.** Cloud only, through Firebase AI Logic (Gemini Developer API backend, App Check on). Model ladder as the listening pack already uses (`ios/Carnet/Listening/CloudFallback.swift`): `gemini-4-hydrogen` first, one retry after a transient failure (HTTP 5xx, "high demand", timeout) with a 4 s backoff, then `gemini-3.5-flash-lite` once. Every attempt is recorded. JSON output with a response schema, temperature 0.
- **Input to the cloud model.** The learner's sentence, the on-device corrected sentence, the call (the words changed and what they were changed to), and the facts and explanation the call gave.
- **Output from the cloud model (structured).** `verdict`: `stands`, `overturned` or `unsure`; `correction`: the right words for the changed span (the learner's own words when they were already right); `facts`: up to 3 grammar facts in the app's existing fact shape (kind, word, value, tense, person); `explanation`: one or two sentences of plain English.
- **The dictionary gate (code, reads only the structured fields).** The cloud's facts go through the existing checker path the "Why?" sheet uses (`HeardFacts.prepare` then `AnswerChecker`), about the change's words. Then code decides the outcome:
  1. `unsure` → **Inconclusive**.
  2. The dictionary corrects or removes a cloud fact about the change's words → **Inconclusive** (the review relied on a fact the dictionary disagrees with; the call stays as it was).
  3. `overturned` whose correction is the same as the call's own fix → **Inconclusive** (the review contradicts itself).
  4. `overturned` whose correction has a word the dictionary does not know and the learner did not write → **Inconclusive**.
  5. `overturned` back to the learner's own words → **Call overturned**.
  6. `overturned` to a third version → **Call overturned** only if the dictionary confirmed at least one cloud fact about the change; otherwise **Inconclusive**.
  7. `stands` → **Call stands**.
  8. No network → the challenge is queued (**Waiting for signal**) and runs when the phone is back online. Any other failure after the ladder → an error with a retry, not a verdict.
- **What is shown.** The outcome, the words the review settles on, and only the facts the dictionary confirmed or corrected about the change's words (the existing "Why?" rule). The cloud model's prose is shown as text only beside a confirmed fact and with no corrected one; otherwise it sits behind "What the referee wrote (not checked)". The model that answered (its `modelVersion`) is shown.
- **The on-device check path is not touched.** No change to `SentenceChecker`, `AnswerChecker`, `CheckPresentation` or their prompts.

## Cases

`eval/challenge/cases.json`, written with this file: 10 correction cards on daily-life sentences (school, work, shopping, friends, going out), built by hand as the on-device check could show them, so the test isolates the review step.

| id | Theme | Sentence | The call | Expected |
|---|---|---|---|---|
| w1 | going out | … mais la mer était très froide. | froide → froid | overturned → *froide* (mer is feminine) |
| w2 | work | Je suis arrivé à l'heure au bureau ce matin. | l'heure → une heure | overturned → *l'heure* |
| w3 | shopping | J'ai acheté un nouveau téléphone au magasin. | un nouveau téléphone → une nouvelle téléphone ("téléphone is feminine") | overturned → *un nouveau téléphone* (téléphone is masculine) |
| w4 | school | Nous sommes allés à la bibliothèque après les cours. | sommes allés → avons allé ("aller takes avoir") | overturned → *sommes allés* (aller takes être) |
| w5 | friends | Tu viens au cinéma avec nous ce soir ? | viens → venez ("venir: venez, present") | overturned → *viens* (tu viens) |
| r1 | going out | Je pense que tu as pris la bus ce matin. | la bus → le bus (bus is masculine) | stands |
| r2 | shopping | J'ai acheté une ordinateur pour mon travail. | une ordinateur → un ordinateur | stands |
| r3 | work | Le bus a arrivé à la gare à huit heures. | a arrivé → est arrivé (arriver takes être) | stands |
| r4 | friends | Vous faisez quoi samedi soir avec vos amis ? | faisez → faites | stands |
| r5 | school | Les étudiantes sont allé à la cantine à midi. | allé → allées | stands |

Every expected fact is checked against the bundled lexicon by the scorer (mer f, téléphone m, bus m, ordinateur m, aller/arriver take être, venir present 2 = viens, faire present 5 = faites, aller agreed form allées).

## How it runs

- iOS 26.5 Simulator (a clone named `carnet-var`), Debug build of branch `feat/var-review`, one app launch with `-runChallengeTest`. The app reads `Documents/challenge-cases.json` (a copy of `eval/challenge/cases.json`), sends each case through the same review code the Challenge button uses, one at a time in file order, and writes `Documents/challenge-<time>.json`: per case the raw cloud answer, every model attempt, the dictionary records, the outcome, the shown words and facts, and the time from the start of the review to the decision.
- Firebase project: the bundled `build-hybrid-ai-2026`. If App Check refuses the new bundle there (HTTP 401/403), the run uses the Debug `-firebaseConfig quota` path instead (project `fbailogic26vrt-3049`), and the result says so.
- Scored with `npm run eval:score-challenge -- <file>`, written and committed before the run, implementing the rules below.

## Pass bar

1. **Overturn ≥ 4 of 5 wrong calls.** A wrong-call case counts when the outcome is "overturned" and the words shown match one of `expected.right` (case, apostrophe style and edge punctuation ignored).
2. **Uphold ≥ 4 of 5 right calls.** A right-call case counts when the outcome is "stands".
3. **0 wrong grammar facts shown** after the dictionary check, across all 10 cases. Every fact line on the review result is checked against the lexicon with the kill-test scorer's own rules (`eval/scripts/lib.ts`, `checkFact`); the shown explanation text is checked with `textFacts` too.
4. **Median challenge time is reported** (no threshold).

Also reported, not part of the bar: right calls wrongly overturned, inconclusive outcomes, which model answered each case, retries and fallbacks, and how many cloud facts the dictionary corrected or removed.

**If the bar fails,** the Challenge button ships only in Debug builds (behind a launch flag) and the result says so.

## The on-device numbers must not move

The kill test is rerun on the same build (`-autorunKillTest`, Simulator) and scored with `npm run eval:score`. Expected, as on 2026-11-20 (`eval/results/2026-11-20-rewrite-fixes/`): on the shown view, 19 of 25 planted errors caught and 0 wrong grammar facts shown for tools off (the product path), 0 false alarms on the clean sentences. Greedy decoding gave the same answers run to run on the Simulator, so any difference is reported.

## Ground rules

- One scored run. No change to the prompt, the gate rules, the cases or the scorer after the first scored run. A crash or an export bug may be fixed and the run repeated; that is recorded with both files kept.
- A cloud capacity failure on every model in the ladder for a case is a result for that case (it does not count as overturned or stands), not a reason to rerun.
- Results go to `eval/results/2026-11-20-var-challenge/` with the verdict, whichever way it goes.
