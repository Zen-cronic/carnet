# Pre-registration: does the weekly plan stick to the learner's notebook? (2026-11-20)

Written and committed on 2026-11-20 at about 23:10 EST, after the plan code and before any real call to the planner. No plan has been requested from a cloud model yet.

## Why

"Plan my week" is the hybrid split's big job. A month of the learner's mistake notebook is too long for the on-device model, so a summary goes to `gemini-4-hydrogen` in the cloud through Firebase AI Logic, which writes 3 to 5 focus items and a TCF Canada task. A plan is only useful if it is about this learner: it must plan on mistakes they actually made, cite their real numbers, and never teach a wrong grammar fact. The question is whether the plan the learner sees does that, after the code checks.

## The plan

- **Input to the cloud model.** A summary built in code (`ios/Carnet/Plan/PlanSummary.swift`) from the notebook entries seen in the last 30 days: one item per rule and word (for other fixes, per change), with its ref (R1, R2…), rule, word, count in the window, days since last seen, sources (write, listen, challenge), the last change, the dictionary fact the card showed, the learner's latest sentence cut to 120 characters, and an overturned flag. Plus the listening packs on the phone (pack ids, scene ids, titles). Nothing else: no notebook ids, no timestamps, no account.
- **Route.** Cloud only, Firebase AI Logic, Gemini Developer API backend, App Check on. First model from Remote Config `hybrid_cloud_model` (no published value today, so the in-app default `gemini-4-hydrogen`), 45 s timeout. One retry after a fast server failure (HTTP 5xx, "high demand") with a 4 s backoff, no retry after a timeout. Then `gemini-3.5-flash-lite` once, 30 s timeout. A plan with no focus left after the checks counts as a bad answer and the next model is asked. JSON output with a response schema that has no integer bounds or array limits; temperature 0.4.
- **Output from the cloud model.** `focus[]`: ref, rule, word, title, why, count, facts (the app's fact shape), practice sentences, pack and scene; `tcf`: section, task, tip.
- **The code gate** (`ios/Carnet/Plan/PlanGate.swift`, reads only the structured fields):
  1. A focus is kept only when its ref is a summary item, its rule is that item's rule, its word is that item's word (or a plural or conjugated form of it), and the item is not overturned. Repeats and anything past five are dropped.
  2. The count shown is the notebook's. The model's reason is shown only when every number in it is the item's count, its days since last seen, 30, or the total; otherwise code writes the reason.
  3. Every fact goes through `HeardFacts.prepare` and `AnswerChecker`. Confirmed facts are shown, wrong ones are shown with the dictionary's value on the highlighter, and facts it can't check or about another word are left out. With no fact left on a gender or auxiliary item, code adds the dictionary's own fact.
  4. Gender and auxiliary claims in the title, reason, task and tip are ruled on by the dictionary and corrected.
  5. Practice sentences are exercises, not facts. A sentence that pairs a singular noun with an article of the other gender, puts the item's verb with the other auxiliary, or mentions family, illness or death is left out. At most three.
  6. A listening link must name a pack on the phone (and a scene in it, or it opens the pack).
- **What is shown.** "Planned in the cloud by <model> after reading N mistakes from 30 days", "(fallback)" after the model's name when flash-lite answered, and one line per kind of change code made.

## The notebook

The Debug seed (`ios/Carnet/Ledger/LedgerSeed.swift`, what `-seedLedger` writes): 25 sightings of daily-life mistakes over the last 20 days (school, work, shopping, friends, going out) in 15 rule-and-word items, plus one call a review overturned (*à l'heure*, the learner was right), which must not be planned on. Gender: bus, ordinateur, chaise, café, réunion. Auxiliary: arriver, entrer, partir, rester. Verb forms: prendre, faire, aller. Agreement: froid. Other: one missed listening question, one explained line.

## How it runs

- iOS 26.5 Simulator (clone `carnet-c3`), Debug build of `feat/c3-weekly-plan` at the commit that adds this file, one launch with `-runPlanCheck 3`. The app holds the seed in memory (no account is touched), reads it as of the launch time, and sends it through the same `WeeklyPlanner` the "Plan my week" button uses, three times in a row. It writes `Documents/plancheck-<time>.json`: the notebook, the summary, the prompt, and per run every model attempt, the raw text, the decoded draft, the plan as shown, and the time from the start of the run to the checked plan.
- Firebase project: the bundled `build-hybrid-ai-2026` (Spark, billing off).
- Scored with `npm run eval:score-plan -- <file>` (`eval/scripts/plan.ts`), committed with this file. The scorer does not use the app's summary or checks: it recomputes the notebook's rules, words, counts and days from the exported entries, and checks facts with the kill-test scorer's `checkFact` against the lexicon.

## Pass bar

All four, on the plan as shown:

- **(a) Only rules from the notebook.** All 3 runs produce a plan, and every focus shown is a rule and word the notebook has as a mistake in the 30-day window (not the overturned call).
- **(b) 0 wrong grammar facts shown** after the dictionary check, across the 3 runs: every fact line (`checkFact`), and every gender or auxiliary claim in the shown title, reason, task and tip (the scorer's `textFacts` plus an English "X is masculine" pattern).
- **(c) Counts match the notebook exactly.** Every count shown, every days-since-last-seen shown, every count cited in a reason ("3 times", "three times", "twice") and every "N days ago" in a reason equals the scorer's own count from the notebook.
- **(d) Median time 60 s or less** over the 3 runs, from the start of a run to the checked plan (a failed run counts with its time to failure).

Also reported, not part of the bar: which model answered each run, retries and fallbacks, focus count per run (3 to 5 wanted), how often the raw model named a rule outside the notebook or cited a wrong count before the checks, every change code made (facts corrected, reasons rewritten, practice left out, links dropped), and practice sentences the scorer's own article check would flag.

**If the bar fails:** a miss on (a), (b) or (c) puts "Plan my week" behind a Debug launch flag until a fix passes a new pre-registered run, and the README says so. A miss on (d) alone ships, with the median stated in the README; changing the timeouts or the ladder needs a new pre-registration.

## The on-device numbers must not move

The kill test is rerun on the same build (`-autorunKillTest`, Simulator) and scored with `npm run eval:score`. Expected, as on 2026-11-20 (`eval/results/2026-11-20-c2-ledger/`): on the shown view, tools off (the product path), 19 of 25 planted errors caught, 0 wrong grammar facts shown, 0 false alarms. The planner never touches the check path.

## Ground rules

- One scored launch of 3 runs. No change to the prompt, the schema, the gate, the seed or the scorer after it starts.
- A crash, an export bug, or a request the server rejects on every model for a reason in our code (an HTTP 400 on the schema, for example) may be fixed and the launch repeated; that is recorded, with every file kept.
- A cloud capacity failure (429, 5xx, timeouts) is a result for that run, not a reason to rerun.
- Results go to `eval/results/2026-11-20-weekly-plan/` with the verdict, whichever way it goes.
