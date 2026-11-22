# Kill test after the third review round (2026-11-21)

Rerun of the 20-sentence test (25 planted errors) on the Simulator after the third round of review fixes, because the check screen's code changed.

- 19/25 caught, 0 wrong facts checked or shown, tools off and on (unchanged).
- False alarms shown: 0 with tools off, 2 with tools on (unchanged).
- Sentence s18 with tools off failed to decode on both tries, the known flaky one, so 19 of 20 answered; the catch count is unchanged.
- Median time was 6.6 s with tools off and 15.4 s with tools on, against 3.5 s and 10.3 s before. Five other Simulators were running on the Mac at the same time; the checker's work per sentence didn't change.
