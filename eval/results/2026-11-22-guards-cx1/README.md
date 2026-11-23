# Check screen rules for moved phrases, added possessives, day articles and wrong-noun facts (2026-11-22)

Four new rules on the check screen, and one invariant. They change only what the screen shows; the prompt and the model call are untouched. Each rule has a test built from a real model answer (`ios/CarnetTests/CheckPresentationTests.swift`). The four answers came from a second on-device model (a browser's built-in model) that we tried on the same sentences; Apple's model has not produced these shapes, but nothing in the rules stopped them.

| Rule | The answer that showed the gap | Before | Now |
|---|---|---|---|
| A gender fact backs an article change only when it names the noun that article goes with | "La photo de classe est sur le mur." → "… sur mur.", listed as "le → la" because "photo is feminine" | card "le → la" | no card, "le mur" kept |
| A phrase that was only moved goes back where the learner wrote it, and is never written twice | "… resté à Montréal avec ma famille." → "… resté avec ma famille à Montréal." | "… à Montréal avec ma famille à Montréal." with a card "+ à Montréal" | no card, sentence unchanged |
| A possessive put for an article is left out at any word count | "la clé du bureau" → "de mon bureau" | card "du → de mon" | no card |
| The article before a day or time of day stays when its form is right | "joue au hockey le jeudi" → "jeudi" (every Thursday became this Thursday) | card "le → (removed)" | no card |
| A card quotes a listed change only when the corrected sentence made it in that place | the "sur le mur" answer: the sentence's first word "La" made "le → la" look consistent | quoted "le → la" | the change itself, without the model's explanation of a change it didn't make |

## Kill test on the Simulator (gate)

iOS 26.5 Simulator (clone of the earlier run's device), Debug build of branch `fix/guards-cx1`, `-autorunKillTest`, Apple Foundation Models through Firebase AI Logic, on-device route, greedy decoding. Export `killtest-2026-11-23T02-37-49Z.json`, scored with `npm run eval:score` (`.score.txt`, `.score.json`).

| Measure | Tools off, shown (the app) | Bar |
|---|---|---|
| Planted errors caught (of 25) | **19** | ≥ 19 |
| Wrong grammar facts shown | **0** | 0 |
| False alarms on the 3 correct sentences | **0** | 0 |
| Median time per sentence | 3.5 s | ≤ 8 s |

All 39 answers (raw and checked; s18 tools off is the known decoding failure) are byte-identical to the previous Simulator run (`../2026-11-22-why-tools-off/killtest-2026-11-22T18-35-10Z.json`), and so is every screen (`shown`), tools off and on. Only latency differs (3.5 s against 3.4 s).

## 75 correct everyday sentences

- **Simulator rerun** (`-tryIt -tryItHunt 3`, the sentence file of `../2026-11-22-iphone/`): `try-it-hunt-r3-2026-11-23T02-42-32Z.json`. All 75 model answers are identical to the previous Simulator run and to the iPhone's. **0 cards**, 0 turned-down changes, 0 errors, median 3.2 s.
- **Replay in the unit tests:** `everyCardOnRecordedAnswersIsAChangeTheSentenceMade` feeds the recorded iPhone answers of `../2026-11-22-iphone/` (kill test, tools off and on, and the 75 hunt sentences) through the dictionary check and the screen. The hunt files keep each mistake as a one-line summary without its explanation, so that replay rebuilds the answers without explanations; the Simulator rerun above is the exact one. Every one of the 43 kill-test cards is a change the corrected sentence made in that place, and the hunt still shows no card.

## Not covered

- The 75 everyday sentences on an iPhone with this build (the kill test was rerun there; see below).
- A moved phrase is recognized only when its words come back unchanged; a phrase moved and reworded at once is judged word by word by the older rules.
- An article deleted before an ordinary noun ("sur le mur" → "sur mur" with no fact listed) is still shown as a fix.
- A card whose listed mistake isn't quotable still shows that mistake's dictionary-checked facts, even when the fact is a verb form the change doesn't write.

## iPhone 17 Pro rerun

Debug build of e360b15 on the iPhone 17 Pro (iOS 26.7.1), launched with `-autorunKillTest` on 2026-11-22 at 22:17 EST. Tools off, shown view: **19/25 caught, 0 wrong facts shown, 0 false alarms, median 3.3 s** (19/20 answered; s18 is the known decoding failure), the same as before these rules. Score: `iphone-killtest-2026-11-23T03-20-27Z.score.txt`.
