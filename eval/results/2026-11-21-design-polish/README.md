# Kill test after the design polish (2026-11-21)

Rerun of the 20-sentence test (25 planted errors) on the Simulator after the visual and accessibility pass (branch head d7b3bb4), to confirm the check is unchanged. The pass touched views only: layout, type sizes, tap areas and display text. The checker, the dictionary gate and the prompts were not edited.

- 19/25 caught, 0 wrong facts checked or shown, tools off and on (unchanged).
- False alarms shown: 0 with tools off, 2 with tools on (unchanged).
- Sentence s18 with tools off failed to decode on both tries, the known flaky one, so 19 of 20 answered; the catch count is unchanged.
- Median time 3.5 s with tools off and 10.2 s with tools on.

Started with `-autorunKillTest` on an iPhone 17 Pro Simulator clone (iOS 26.5, Apple's on-device model through the host), scored with:

```
npm run eval:score -- eval/results/2026-11-21-design-polish/killtest-2026-11-22T01-24-55Z.json --out eval/results/2026-11-21-design-polish/killtest-2026-11-22T01-24-55Z.score.json
```
