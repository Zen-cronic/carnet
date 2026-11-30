# Weekly plan: does it stick to the learner's notebook? (2026-11-20)

**Verdict: PASS.** Planned in advance in `eval/plans/weekly-plan-2026-11-20.md` (commit eafb714) before any real call to the planner. This is the one scored launch, on that commit's build.

| Bar | Result |
|---|---|
| (a) 3 completed runs, every focus a rule and word in the notebook | **3 of 3 runs, 13 of 13 focuses** |
| (b) 0 wrong grammar facts shown after the dictionary check | **0** (13 facts shown, all confirmed by the dictionary) |
| (c) every count shown or cited matches the notebook | **0 mismatches** |
| (d) median time 60 s or less | **5.4 s** (49.9, 5.4, 5.2 s) |

**The newest model never answered.** `gemini-4-hydrogen` timed out at 45 s on run 1 and returned HTTP 429 (rate or quota limit on the free tier) on runs 2 and 3. Each time the ladder moved to `gemini-3.5-flash-lite`, which wrote all three plans. The screen said "Planned in the cloud by gemini-3.5-flash-lite (fallback)" each time. So this run shows the checks and the fallback; it does not show a hydrogen plan.

## Setup

- iOS 26.5 Simulator (`carnet-c3`) on the M5 Pro, Debug build of `feat/c3-weekly-plan` at eafb714, one launch with `-runPlanCheck 3` at 2026-11-20 23:09 EST.
- Firebase project `build-hybrid-ai-2026` (bundled config, Spark, billing off). App Check debug provider with the registered token; no 401 or 403.
- Remote Config `hybrid_cloud_model` has no published value, so the in-app default `gemini-4-hydrogen` was asked first. Ladder: hydrogen (45 s, one retry only after a fast 5xx, none after a timeout), then flash-lite (30 s). Temperature 0.4, JSON schema without integer bounds or array limits.
- Notebook: the Debug seed, 25 sightings in 15 rule-and-word items plus one overturned call. Export: `plancheck-2026-11-21T04-09-51Z.json` (notebook, summary, prompt, raw answers, shown plans). Score: `plancheck.score.txt` / `plancheck.score.json` (`npm run eval:score-plan`).

## Results

| Run | Answered by | Time | Attempts | Focuses shown |
|---|---|---|---|---|
| 1 | gemini-3.5-flash-lite (fallback) | 49.9 s | hydrogen timeout 46.0 s; flash-lite ok 3.8 s | réunion, ordinateur, prendre, aller, arriver |
| 2 | gemini-3.5-flash-lite (fallback) | 5.4 s | hydrogen HTTP 429 3.1 s; flash-lite ok 2.4 s | réunion, ordinateur, prendre, aller |
| 3 | gemini-3.5-flash-lite (fallback) | 5.2 s | hydrogen HTTP 429 0.2 s; flash-lite ok 5.1 s | réunion, ordinateur, prendre, aller |

- Each plan picked the most frequent and most recent items (réunion and ordinateur, 3 times each; prendre and aller, twice) and never the overturned call.
- Facts shown: réunion is feminine, ordinateur is masculine, prendre: prennent (present), aller: vais (present), arriver takes être in the passé composé. All confirmed by the dictionary.
- Every listening link named a real scene on the phone (for example "Monday Morning Team Update" for réunion, "Downtown Bus Detour" for prendre).
- Practice sentences were all daily life (office, bus, café, groceries, friends). The scorer's own article check flagged none.
- Each run's TCF task was an Expression écrite note to a colleague, kept as written.

## What the code gate did

Nothing needed fixing in these three plans: 0 focuses dropped, 0 facts corrected or left out, 0 reasons rewritten, 0 practice sentences left out, 0 links dropped. The raw model output also had 0 rules outside the notebook and 0 wrong counts. The gate's corrections are covered by unit tests (`ios/CarnetTests/PlanTests.swift`), not by this run.

The model's reasons are plain but sometimes clumsy ("most recently 0 days ago", "You made 3 mistakes with this word 2 days ago"). Their numbers match the notebook, so the gate kept them.

## Known limits

- Hydrogen answered 0 of 3. A plan written by hydrogen has not been seen on this project yet. The 429s suggest the free-tier limit for that model was used up by earlier runs the same day.
- One launch on the Simulator, one notebook. Cloud answers at temperature 0.4 vary from run to run.
- The time includes the summary, the ladder and the checks, measured in the app, not on a phone.

## The on-device numbers did not move

The 20-sentence kill test was rerun on the same build (eafb714), same Simulator, `-autorunKillTest`, scored with `npm run eval:score` (`simulator-killtest-2026-11-21T16-15-10Z.json`, `simulator-killtest.score.txt`). The score table is identical, line for line, to the run after the notebook (`eval/results/2026-11-20-c2-ledger/`):

| Measure (tools off, the product path) | Before | This build |
|---|---|---|
| Planted errors caught, shown (of 25) | 19 | **19** |
| Wrong grammar facts shown | 0 | **0** |
| False alarms shown on correct sentences | 0 | **0** |
| Median latency | 3.5 s | **3.5 s** |
| Wrong facts stated by the model, raw (off / on) | 3 / 2 | **3 / 2** |

The planner never touches the check path, so the on-device answers are the same.
