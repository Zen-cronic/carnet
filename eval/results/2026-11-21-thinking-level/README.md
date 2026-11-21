# Thinking level for `gemini-4-hydrogen`: default against LOW and MEDIUM (2026-11-21)

**Decision: inconclusive. The key `hydrogen_thinking_level` stays "" (the model's default, HIGH), and the app's behaviour does not change.** Pre-registered in `eval/prereg/thinking-level-2026-11-21.md` (commit db7af29) with the scorer and its decision rule, before the runner existed. The runner and the Remote Config plumbing came in the next commit (f521c45); this is the one scored launch, on that build.

All 12 calls to `gemini-4-hydrogen` returned HTTP 429, at every level. Rule 1 of the pre-registration makes a run with 429 on half or more of the hydrogen calls inconclusive. The server's message names the limit:

> Quota exceeded for metric: generativelanguage.googleapis.com/generate_content_free_tier_requests, limit: 20, model: gemini-4-hydrogen, description: Generate content requests per day limit exceeded on Free Tier.

So on the free tier, `gemini-4-hydrogen` takes **20 requests per day per project**, and this morning's review-order test (`../2026-11-21-var-latency/`, 24 hydrogen calls from 11:18 EST, the last ten already HTTP 429) had most likely used them up before this run began. No thinking setting can change a daily request cap.

| Level | Hydrogen answered (of 4) | Hydrogen calls: 429 / timeout / other | Plans (all by flash-lite) | Plan median | Plan bars (notebook only, 0 wrong facts, counts match) |
|---|---|---|---|---|---|
| default (HIGH) | 0 | 4 / 0 / 0 | 3 of 3 | 3.1 s | hold |
| LOW | 0 | 4 / 0 / 0 | 3 of 3 | 3.3 s | hold |
| MEDIUM | 0 | 4 / 0 / 0 | 3 of 3 | 3.1 s | hold |

HTTP 429 share of hydrogen calls: 100% (inconclusive at 50% or more). Scored with `npm run eval:score-thinking` (`thinking.score.txt`, `thinking.score.json`) and, per level, the unchanged `npm run eval:score-plan` (`plancheck-<level>.score.txt` / `.json`, all PASS).

## Setup

- iOS 26.5 Simulator (clone `carnet-harden`) on the M5 Pro, Debug build at f521c45, one launch with `-runThinkingCheck 3`, **Saturday 2026-11-21 from 11:39:12 to 11:45:29 EST**.
- Firebase project `build-hybrid-ai-2026` (bundled config, Spark, billing off), App Check debug provider; no 401 or 403. Remote Config had no published template at the time, so every value was the in-app default.
- 9 weekly plans (3 rounds, level order rotated per round) through the same `WeeklyPlanner`, ladder, timeouts and `PlanGate` as "Plan my week", with the Debug seed notebook (25 sightings, 15 rule-and-word items, one overturned call). Then 3 listening-scene drafts, one per level, hydrogen alone. A 30 s pause before every call after the first.
- Exports: `thinkingcheck-2026-11-21T16-39-12Z.json` (every plan row and attempt, every hydrogen call with its error text, the scene drafts), `plancheck-default|low|medium-2026-11-21T16-39-12Z.json`. Console lines: `console.txt`.

## What this shows

- **Whether hydrogen accepts LOW and MEDIUM is still untested.** Every hydrogen call was refused by the quota check in 0.1 to 0.6 s, before the request's settings were looked at by the model.
- **The fallback path holds at every level.** All 9 plans were written by `gemini-3.5-flash-lite` after hydrogen's 429, each in 2.9 to 4.2 s, and every plan passed the plan check: only rules from the notebook, 0 wrong grammar facts shown, every count matching the notebook. The thinking setting is sent only to hydrogen, so flash-lite's requests were identical at all three levels.
- **The daily cap is the bigger constraint.** At 20 hydrogen requests a day for the whole project, hydrogen can write at most a handful of plans a day for everyone using the app, judges included. The app already treats hydrogen as best-effort: the plan and scene ladders fall back to flash-lite, and the Challenge review asks flash-lite first (order C, decided this morning). Nothing here argues for moving the review back to hydrogen first (order A or B).

## Repeat allowed by the pre-registration

One repeat launch after the next daily quota reset (midnight Pacific = 03:00 EST), recorded as a second run in this folder, not a replacement. It costs 12 of the day's 20 hydrogen requests, so it should run before anything else uses hydrogen that day (pack generation, filming a hydrogen-written plan):

```bash
xcrun simctl launch --console-pty --terminate-running-process <simulator> com.kaungzinhein.carnet -runThinkingCheck 3
npm run eval:score-thinking -- eval/results/2026-11-21-thinking-level/<run 2>/thinkingcheck-<time>.json
```

Until a conclusive run picks a level, `hydrogen_thinking_level` stays "" in the app and in `remoteconfig.template.json`.

## The on-device numbers did not move

The thinking setting touches only cloud requests to hydrogen, and the AI traces only observe. The 20-sentence accuracy test was rerun on the branch's final build after merging main (Remote Config plumbing, AI traces, review fixes and the Speak tab), same Simulator, `-autorunKillTest`, finished at 12:00 EST, scored with `npm run eval:score` (`simulator-killtest-2026-11-21T17-00-19Z.json`, `simulator-killtest.score.txt`). The score table is identical, line for line, to the run on 2026-11-21 in `../2026-11-20-weekly-plan/`:

| Measure (the product path: no tool calls, then the dictionary checker, as shown) | Before | This build |
|---|---|---|
| Planted errors caught (of 25) | 19 | **19** |
| Wrong grammar facts shown | 0 | **0** |
| False alarms shown on correct sentences | 0 | **0** |
| Median latency | 3.5 s | **3.5 s** |
| Wrong facts stated by the model on its own | 3 | **3** |
