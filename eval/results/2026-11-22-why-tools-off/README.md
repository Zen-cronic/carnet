# "Why?" with the plain on-device model, no dictionary tools (2026-11-22)

Planned in advance in `eval/plans/why-tools-off-2026-11-22.md` (bar, sentences and scorer committed before the first run).

**Result: PASS.** With the app's new default (no tool calls, then the dictionary checker), "Why?" showed **0 wrong grammar facts** on 44 cards from 59 everyday sentences, and the dictionary **visibly overruled the model on 4 cards** (d06, e04, h01, h06: an être verb the model said takes avoir). With the dictionary tools on, the same cards showed 0 overrides and took 3 to 3.5 times as long.

## Setup

- iOS 26.5 Simulator (clone `carnet-d2`, iPhone 17 Pro), Debug build of `fix/why-and-guards` at 94a5030. Apple Foundation Models through Firebase AI Logic, on-device route only, greedy decoding.
- One app launch per sentence: `-demoText "<sentence>" -autoCheck -autoWhy all`, collected by `node eval/scripts/why-run.ts` and scored by `npm run eval:score-why`.
- **A** = the app's default ("Why?" with no tools). **B** = the same build with `-whyTools on` (Debug only), for comparison.
- Sentences (`eval/why/sentences.json`): the 39 of 2026-11-19 (set `2026-11-19`) and 20 new everyday ones (set `hunt-2026-11-22`). No family members, nothing from the kill-test set.

## Results

| Measure | A: no tools, 39 sentences | B: tools on, 39 sentences | A: no tools, 20 new | B: tools on, 20 new | 2026-11-19 iPhone, tools on (the app then) | 2026-11-19 iPhone, no tools |
|---|---|---|---|---|---|---|
| Cards explained | 27/27 | 27/27 | 17/17 | 17/17 | 26/27 | 26/27 |
| **Wrong grammar facts shown** (bar 0) | **0** | 0 | **0** | 0 | 0 | 0 |
| Wrong facts the model stated | 9 | 13 | 5 | 8 | 13 | 8 |
| of which the dictionary caught (corrected or removed) | 8 | 6 | 5 | 5 | 6 | 8 |
| **Visible dictionary overrides** | **2** (d06, e04) | 0 | **2** (h01, h06) | 0 | 0 | 2 (d06, e04) |
| Cards showing a confirmed fact | 5 | 5 | 4 | 1 | 5 | 6 |
| Explanation shown as the answer / held back | 5 / 22 | 5 / 22 | 3 / 14 | 1 / 16 | 5 / 21 | 6 / 20 |
| Tool calls | 0 | 64 | 0 | 34 | 64 | 0 |
| **Median "Why?" time** | **1.9 s** | 6.6 s | **1.9 s** | 5.9 s | 3.5 s | 1.8 s |

The 2026-11-19 columns are the iPhone files of `../2026-11-19-why-hunt/`, rescored with the same scorer (`eval/test/why.test.ts` checks them).

- **Caught vs. not caught.** Every wrong fact the model stated that was not caught is a verb "form" whose value is the infinitive (*rentrer*, *partir*, *acheter*): the checker leaves a form it can't place as unverified, and the sheet only shows a form the change writes. None of them reached the screen. With tools the model states more of these (it copies the infinitive the tool was called with).
- **Held-back text.** No wrong gender or auxiliary claim was left in an explanation held back behind "The model's unchecked words" or "What the model wrote".
- **Decision (pre-planned rule): keep the no-tools default.** 0 wrong facts shown on both sets, and no more failed explanations than B (0 and 0).

## The overrides, for filming (0:39 beat)

Each repeats under greedy decoding: d06 and e04 gave the same override on the iPhone on 2026-11-19 and here, and all four repeated in a second launch for the screenshots.

| Id | Sentence | Card | The highlighted fact | Time |
|---|---|---|---|---|
| e04 | Le bus a arrivé à la gare à huit heures. | a → est | arriver takes être in the passé composé. Corrected by dictionary. The model said avoir. | 2.1 s |
| d06 | Les clients ont entré dans le magasin à neuf heures. | ont entré → sont entrés | entrer takes être in the passé composé. The model said avoir. | 2.0 s |
| h01 | Le train a arrivé à la gare en retard. | a → est | arriver takes être in the passé composé. The model said avoir. | 2.0 s |
| h06 | Elle a resté au bureau jusqu'à vingt heures. | a resté → est restée | rester takes être in the passé composé. The model said avoir. | 2.1 s |

Screens (saved by the app, no status bar): `sim-why-<id>.png` (the sheet) and `sim-why-<id>-check.png` (the result screen before the sheet opens).

## Kill test on this build (gate for the check-screen guards)

`killtest-2026-11-22T18-35-10Z.json`, scored in `.score.txt`. Tools off, shown: **19/25 caught, 0 wrong facts shown, 0 false alarms, 3.4 s median**, the same as the iPhone run of this morning (`../2026-11-22-iphone/`). Every model answer (raw and checked, 39 of 40, s18 tools off failing as before) is byte-identical to that run. The only screen that changed is s15, tools off: the old screen showed "regardé une → regarde un" (the learner's *regardé* after *avons* was right), and the new accent rule shows only "une → un". The tools-on column's 10.2 s median is not comparable: a device build ran on the Mac during that half.

## The check screen's new rules on 75 correct sentences

The 75 correct everyday sentences of the iPhone hunt (`../2026-11-22-iphone/hunt.json`, files a and b) were checked again on this build with `-tryIt -tryItHunt 3` (`try-it-hunt-r3-2026-11-22T18-39-46Z.json`). All 75 model answers are identical to the iPhone's. The screen showed **0 cards** (the iPhone showed 7 on 6 sentences), and nothing was turned down:

| Sentence | Card on the iPhone build | Now | Rule |
|---|---|---|---|
| J'ai traversé la forêt à vélo. | à → en | none | "à" is the standard form before vélo |
| Elle est partie au travail à vélo. | à → en | none | same |
| La souris de mon ordinateur ne marche plus. | ne → (removed), plus → toujours | none | negation taken out |
| Nous sommes arrivés à la gare à midi. | arrivés → arrives | none | accent dropped from a participle after être |
| Je suis rentré du travail à dix-neuf heures. | rentré → rentre | none | same |
| Hier, j'ai dormi chez un ami après la fête. | un → mon | none | possessive put for an article, no gender fix |

## Not covered

- An iPhone run of this build is in the section below when it was made; the Simulator and the iPhone have given byte-identical answers in every earlier run (`../2026-11-22-iphone/`, `../2026-11-18-past-mistakes/`).
- *d16* ("Le réunion commence à dix heures.", Le → La) shows a confirmed but irrelevant fact, "commencer takes avoir in the passé composé", next to the gender fix. It is true, so it isn't a wrong fact, but it doesn't explain the change.

## iPhone 17 Pro rerun

Debug build of 94a5030 (same app code as the branch head), launched with `-autorunKillTest` at 13:41 EST. Tools off, shown view: **19/25 caught, 0 wrong facts shown, 0 false alarms, median 3.3 s** (19/20 answered; s18 is the known decoding failure). Score: `iphone-killtest-2026-11-22T18-44-12Z.score.txt`.
