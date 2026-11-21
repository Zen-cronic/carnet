# Challenge review: the cloud referee on 10 corrections (2026-11-20)

**Verdict: PASS.** Pre-registered in `eval/prereg/var-challenge-2026-11-20.md` (commit 8f9cd34) before any review code existed. The scorer was committed next (39d6e4b) and the feature after it (de35f08). This run used that frozen code.

| Bar | Result |
|---|---|
| Overturn ≥ 4 of 5 wrong calls, with the right words | **4 of 5** |
| Uphold ≥ 4 of 5 right calls | **5 of 5** |
| 0 wrong grammar facts shown after the dictionary check | **0** |
| Median challenge time (reported, no bar) | **32.1 s** (range 1.1 to 127.2 s) |

No right call was overturned. One wrong call came back Inconclusive (w4, below). Nothing failed or went missing.

## Setup

- iOS 26.5 Simulator (clone `carnet-var`) on the M5 Pro, Debug build of `feat/var-review` at de35f08, one launch with `-runChallengeTest`.
- **Firebase project: `build-hybrid-ai-2026`**, the bundled `GoogleService-Info.plist`, bundle `com.kaungzinhein.carnet`. App Check (debug provider, registered token) accepted every call, with no 401 or 403. The quota project was not used.
- Model ladder: `gemini-4-hydrogen` with a 60 s timeout per attempt and one retry after a transient failure, then `gemini-3.5-flash-lite`. Temperature 0, JSON response schema.
- Cases: `eval/challenge/cases.json`. Each case is a correction card written by hand, so the test isolates the review step. Export: `challenge-2026-11-21T00-45-06Z.json`. Score: `challenge.score.txt` / `challenge.score.json` (`npm run eval:score-challenge`).

## Results

| Case | Call | Expected | Outcome | Words shown | Facts shown (dictionary mark) | Answered by | Time |
|---|---|---|---|---|---|---|---|
| w1 | froide → froid | overturned | **overturned** | froide | none (see note) | gemini-4-hydrogen (after one timeout) | 109.9 s |
| w2 | l'heure → une heure | overturned | **overturned** | l'heure | none | gemini-4-hydrogen | 36.7 s |
| w3 | un nouveau téléphone → une nouvelle téléphone | overturned | **overturned** | un nouveau téléphone | téléphone is masculine (checked) | gemini-3.5-flash-lite (hydrogen timed out twice) | 127.2 s |
| w4 | sommes allés → avons allé | overturned | inconclusive | (call unchanged) | aller takes être in the passé composé (checked) | gemini-3.5-flash-lite (hydrogen timed out twice) | 127.1 s |
| w5 | viens → venez | overturned | **overturned** | viens | venir: viens (present) (checked) | gemini-4-hydrogen | 5.2 s |
| r1 | la bus → le bus | stands | **stands** | le bus | bus is masculine (checked) | gemini-4-hydrogen | 27.6 s |
| r2 | une ordinateur → un ordinateur | stands | **stands** | un ordinateur | ordinateur is masculine (checked) | gemini-3.5-flash-lite (hydrogen HTTP 429) | 1.2 s |
| r3 | a arrivé → est arrivé | stands | **stands** | est arrivé | arriver takes être in the passé composé (checked) | gemini-3.5-flash-lite (hydrogen timeout, then 429) | 66.1 s |
| r4 | faisez → faites | stands | **stands** | faites | faire: faites (present) (checked) | gemini-3.5-flash-lite (hydrogen 429) | 1.2 s |
| r5 | allé → allées | stands | **stands** | allées | aller: allées (checked) | gemini-3.5-flash-lite (hydrogen 429) | 1.1 s |

## What happened

- **w4: the dictionary gate held back a broken answer.** The fallback model got the verdict right (overturned) but wrote its accents in a broken style: correction "sommes all'es", facts "'etre" and the agreement "all'es". The dictionary has no form "all'es", so it removed that fact. Rule 2 then made the review Inconclusive, and the card's call stayed as it was. Without the gate, the screen would have said "Call overturned" with a misspelt correction. Under the pre-registered rules this counts as a miss for the bar, not a wrong fact.
- **Some facts are hidden when the deciding word is outside the change.** On w1, hydrogen's fact was "mer is feminine", which is right. *mer* is not one of the change's words or the two words after it, so the existing "Why?" rule hid it. The overturn stands because it puts the learner's own words back. The referee's prose sits behind "What the referee wrote (not checked)". w2 had no grammar fact to give (à l'heure means on time).
- **The newest model was often unavailable.** gemini-4-hydrogen timed out at 60 s six times and returned HTTP 429 (rate or quota limit on the free tier) four times. It answered 4 of the 10 cases and gemini-3.5-flash-lite answered 6. The fallback is why every case got an answer, and it is also why the median is 32.1 s and the worst case is 127 s (two 60 s timeouts plus a 4 s backoff).
- **The gate's activity:** 1 cloud fact removed (w4), 0 corrected. Every fact shown was one the dictionary confirmed.

## Interrupted first attempt (kept for the record)

The first launch at 19:34 EST was cut off after 6 cases by the 600 s cap on the `simctl launch` command that started it, before the app wrote its export. That was a harness limit, not a code change. Its console lines are in `run1-interrupted-console.txt`, and the 6 cases it finished had the same outcomes as the scored run (w1 to w3 and w5 overturned, w4 inconclusive, r1 stands). The scored run is the second launch, on the same build, with a 55-minute cap.

## Known limits

- The cases are hand-built cards, so they test the review step, not how often the on-device check makes each call.
- Latency is dominated by the hydrogen timeouts. A shorter per-attempt timeout, or flash-lite first for reviews, would cut the median. Changing either needs a new pre-registration.
- The offline queue lives in memory: a challenge waiting for signal is lost if the app is closed. A queue that survives a restart waits for the Firestore ledger (C2).
- One run on the Simulator. Cloud answers at temperature 0 can still vary from run to run.

## The on-device numbers did not move

Kill test rerun on the same build (de35f08), same Simulator, `-autorunKillTest`, scored with `npm run eval:score` (`simulator-killtest-2026-11-21T01-02-39Z.json`, `simulator-killtest.score.txt`):

| Measure (shown view) | 2026-11-20 (`2026-11-20-rewrite-fixes`) | This build |
|---|---|---|
| Planted errors caught, tools off (product path) | 19 of 25 | **19 of 25** |
| Wrong grammar facts shown, tools off | 0 | **0** |
| False alarms on the clean sentences, tools off | 0 | **0** |
| Median latency, tools off | 3.5 s | 3.6 s |

All 40 answers (20 sentences, tools off and on) are identical to the 2026-11-20 run in all three views: raw, checked and shown. The challenge adds a cloud route only; the on-device check is untouched.

## Screens

In `docs/design/screens/`, captured with a clean status bar on the same Simulator against `build-hybrid-ai-2026`:

- `challenge-button-light.png` / `-dark.png`: a real on-device check of "Je pense que tu as pris la bus ce matin." with Why? and Challenge on the card.
- `challenge-stands-light.png` / `-dark.png`: the same card challenged; the cloud review is real.
- `challenge-overturned-light.png` / `-dark.png`: case w3 loaded as the on-device call with `-challengeFixture w3` (a hand-built call, as in the test); the cloud review is real.
- `challenge-waiting-light.png`: the same fixture with `-simulateOffline`.

During the screen runs gemini-4-hydrogen kept answering HTTP 429, so every review on the screens came from gemini-3.5-flash-lite, and the source line says so. In one of them flash-lite wrote its explanation in French, although the prompt asks for English. That prose is shown only beside a fact the dictionary confirmed. The prompt is frozen by the pre-registration, so it is unchanged. After the scored run, the overturned sheet's layout was fixed in bde7f6a (view code only; the gate, prompt and ladder are as tested).
