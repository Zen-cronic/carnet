# Pre-registration: "Why?" with the plain on-device model, no dictionary tools (2026-11-22)

Written and committed on Sunday 2026-11-22 at about 13:30 EST, with the runner and scorer (`eval/scripts/why-run.ts`, `eval/scripts/why.ts`, `eval/scripts/score-why.ts`, `eval/test/why.test.ts`), before any "Why?" run on this branch.

## Why

On 2026-11-19 (`eval/results/2026-11-19-why-hunt/`, iPhone 17 Pro, 39 everyday sentences, 27 cards) "Why?" with the dictionary tools (the app's setting then) showed a dictionary override on 0 cards; with the plain model it showed 2 (d06, e04: an être verb the model said takes avoir), at 1.8 s median against 3.5 s. Rescored with this branch's scorer, both runs showed 0 wrong grammar facts. This branch makes the plain model the app's default for "Why?" (`WhyExplainer.useTools = false`); a Debug launch flag, `-whyTools on`, still hands the model the tools. The dictionary checker still rules on every fact the explanation states, after the model answers.

## How it runs

- iOS 26.5 Simulator (clone `carnet-d2`), Debug build of this branch at the commit after this one, Apple Foundation Models through Firebase AI Logic, on-device route only, greedy decoding.
- One app launch per sentence: `-demoText "<sentence>" -autoCheck -autoWhy all`. The check runs as in the app (no tools, then the dictionary checker and the screen's rules), then "Why?" runs on each card in turn. `node eval/scripts/why-run.ts` collects the console lines into one JSON file.
- Two runs over the same sentences on the same build: **A, the app's default (no tools)** and **B, `-whyTools on`** (for comparison only).
- Sentences (`eval/why/sentences.json`): set `2026-11-19` (the 39 sentences of the 11-19 run, unchanged) and set `hunt-2026-11-22` (20 new everyday sentences built on the two error shapes that produced overrides: an être verb written with avoir, and a noun with the other gender's article; no family members, nothing from the kill-test set).
- After the Simulator runs pass, the same build may be run on the iPhone 17 Pro on a bounded subset (e04, d06 and any Simulator hit), to confirm the overrides repeat on the phone.
- Scored with `npm run eval:score-why -- <run.json>`.

## What is measured

- **Wrong grammar facts shown (the bar):** fact rows on the sheet, plus the explanation when it is shown as the answer, whose gender or auxiliary claim the lexicon contradicts.
- **Wrong facts the model stated** (its fact list and the gender or auxiliary claims in its explanation), and how many of those the dictionary checker **caught** (corrected or removed).
- **Visible overrides:** cards whose sheet shows "Corrected by dictionary. The model said …".
- Median "Why?" time, failures, tool calls, explanations shown or held back, and wrong claims left in held-back text (behind a tap, labelled as the model's).

## Bar and decision

- **Keep the no-tools default** if run A shows **0 wrong grammar facts** on both sets, and no more failed explanations than run B.
- If run A shows any wrong fact, put `useTools = true` back, record why, and stop.
- Latency, caught and the override count are recorded, not gated. The override count is expected to be 2 or more on set `2026-11-19` (d06, e04 repeated under greedy decoding); fewer is reported as a finding, not hidden.
