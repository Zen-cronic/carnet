# Pre-registration: does a lower thinking level get `gemini-4-hydrogen` to answer? (2026-11-21)

Written and committed on Saturday 2026-11-21 at about 11:40 EST, with the scorer and its decision rule (`eval/scripts/thinking.ts`, `eval/test/thinking.test.ts`), before the runner is built and before any call that sets a thinking level.

## Why

On the free tier, `gemini-4-hydrogen` has answered almost nothing in Carnet's recorded runs: 0 of 3 weekly plans on 2026-11-20 (one 45 s timeout, two HTTP 429), and 0 of 24 review calls on 2026-11-21 (timeouts at about 61 s, HTTP 500 and HTTP 429). Every plan and review the learner saw came from `gemini-3.5-flash-lite`.

Firebase's release note for hydrogen (2026-11-12) says it thinks at level HIGH by default and ignores temperature. Carnet never sets a thinking level. HIGH thinking before a long JSON answer is a likely cause of the timeouts. firebase-ios-sdk 12.19.3 can set one: `GenerationConfig(thinkingConfig: ThinkingConfig(thinkingLevel: .low | .medium | .high))` (`FirebaseAI/Sources/Types/Public/ThinkingConfig.swift` at tag 12.19.3). The release note says hydrogen rejects `MINIMAL` and a token budget, so neither is tested. HTTP 429 is a free-tier rate limit; no setting fixes that, and the rule below treats a mostly rate-limited run as inconclusive.

## Levels compared

- **default**: no thinking setting in the request (the model's default, HIGH). This is what the app sends today.
- **LOW**
- **MEDIUM**

Only calls to `gemini-4-hydrogen` get a thinking setting. Every other request, including the `gemini-3.5-flash-lite` fallback, is unchanged.

## How it runs

- iOS 26.5 Simulator (clone `carnet-harden`), Debug build of this branch at the commit after this one (the Remote Config plumbing and the runner), one launch with `-runThinkingCheck 3`.
- Firebase project `build-hybrid-ai-2026` (bundled config, Spark, billing off), App Check debug provider. The quota project is not used.
- **Weekly plans: 3 rounds × 3 levels = 9 plans.** Each plan goes through the same `WeeklyPlanner`, prompt, schema, `PlanGate` and ladder as "Plan my week": hydrogen first (45 s timeout, one retry after a fast 5xx, none after a timeout), then `gemini-3.5-flash-lite` (30 s). The notebook is the Debug seed (`LedgerSeed`, 25 sightings in 15 rule-and-word items plus one overturned call), held in memory, read as of the launch time. The level order is rotated per round so each level goes first, second and third once: round 1 default, LOW, MEDIUM; round 2 LOW, MEDIUM, default; round 3 MEDIUM, default, LOW.
- **Listening scene drafts: 1 per level = 3 drafts**, after the plans, in the order default, LOW, MEDIUM. Each is one call to hydrogen alone with the pack's prompt (6 scenes, the default everyday set) and schema, 150 s timeout as in the app, no fallback and no speech. The answer is decoded and put through `PackValidator.clean`.
- **A 30 s pause before every call** after the first, so a per-minute limit hits every level alike.
- The app writes `plancheck-default|low|medium-<time>.json` (the plan check's own format, scored with `npm run eval:score-plan`) and `thinkingcheck-<time>.json`: each plan row (round, position, level, start time, every model attempt), each scene draft (outcome, time, scenes drafted and kept), and every hydrogen call's error text (to tell a per-minute 429 from a daily quota).
- Scored with `npm run eval:score-thinking -- <thinkingcheck file>`. The time of day (EST) of every call is in the export and in the result README, because cloud load varies by hour.

## What is measured per level

- **Answered**: plans the hydrogen model wrote (the plan shown is hydrogen's), plus 1 if its scene draft came back as JSON with at least one scene kept. Out of 4.
- Hydrogen attempts by outcome: ok, HTTP 429, timeout, other.
- **Median hydrogen latency** over its answered calls, and the median time per plan from start to the checked plan (whatever model answered).
- **Plan bars, on every plan shown at that level:** every focus a rule and word in the notebook, 0 wrong grammar facts shown, 0 count mismatches (the plan check's scorer, unchanged), every plan run completed, median plan time 60 s or less.
- Scene draft: scenes drafted and kept after the code review.

## Decision rule (implemented in `decide()` in `eval/scripts/thinking.ts`)

1. **Inconclusive** if HTTP 429 is half or more of all hydrogen attempts in the run. Then no level is set (the Remote Config key `hydrogen_thinking_level` stays ""), and the result says so. One repeat launch is allowed after the next daily quota reset (midnight Pacific = 03:00 EST), recorded as a second run, not a replacement.
2. Otherwise LOW or MEDIUM is a **candidate** only if all hold:
   - every plan bar holds at that level;
   - if its scene draft answered, it kept at least 5 of 6 scenes;
   - it answered at least one more time than the default, **or** it answered as often as the default (at least 2 times) with a median hydrogen latency at most 75% of the default's.
3. Among candidates, the one that answered most wins; then the lower hydrogen median; then MEDIUM (more reasoning).
4. **No candidate: the key stays ""** (the model's default) and the app's behaviour does not change. The Remote Config plumbing ships either way.
5. A winning level becomes the in-app default (`CloudModelConfig.defaultThinkingLevel`) and the published Remote Config value, for every hydrogen call the app makes: the weekly plan, the scene writer and the challenge review's second opinion.

## Ground rules

- One scored launch. No change to the prompt, the schema, the gate, the ladder, the timeouts, the seed, the pause or the scorer after it starts.
- A crash, an export bug, or a request the server rejects on every level for a reason in our code (an HTTP 400 on the thinking field, for example) may be fixed and the launch repeated; that is recorded, with every file kept. An HTTP 400 at one level only is a result for that level (the model doesn't accept it).
- A cloud capacity failure (429, 5xx, timeouts) is a result, not a reason to rerun (except rule 1).
- Results go to `eval/results/2026-11-21-thinking-level/` with the decision, whichever way it goes.
- Not tested here: the challenge review. Its order was decided this morning by its own pre-registered test (`eval/prereg/var-latency-2026-11-21.md`) and is not changed by this run. If a level wins, the result notes whether hydrogen at that level would make order A or C worth a new test.

## The on-device numbers must not move

The thinking setting touches only cloud requests to hydrogen. The 20-sentence accuracy test is rerun on the final build of the branch (`-autorunKillTest`, Simulator) and scored with `npm run eval:score`. Expected, as on 2026-11-21 (`eval/results/2026-11-20-weekly-plan/`): on the shown view, 19 of 25 planted errors caught, 0 wrong grammar facts shown, 0 false alarms.
