# 80 new correct sentences on the iPhone (2026-11-23)

How often does the check show a card on a correct sentence it has never seen? We ran 80 correct everyday French sentences (school, work, shopping, friends, going out), written for the Chrome test of the same day and never used to tune the rules, through Carnet's check on the iPhone 17 Pro: Apple's on-device model, no tools, then the dictionary checker and the check screen. One run, no repair, no sentence removed. The plan was written down before the run.

| Measure | Result |
|---|---|
| Sentences with a card | **5 of 80** (6 cards) |
| Wrong grammar facts shown | 0 |
| Answered on device | 78 of 80 (2 model errors, no card) |
| Median time | 3.5 s |

The five cards are changes the model made to correct French that the rules don't yet catch:

- an article added that changes the meaning ("à trois entreprises" → "aux trois entreprises");
- a change to a word the dictionary doesn't list, here a non-word ("conseillé" → "conseilli");
- a synonym swap outside the dictionary ("fêté" → "célébré"), with a rewritten preposition in the same sentence ("en" → "dans une");
- an inserted fragment ("allé chez" → "allé ét chez");
- a tense change ("ouvre" → "ouvrira").

None of the cards states a wrong grammar fact. They are false alarms: changes to French that was already right.

On the 75 everyday sentences of 2026-11-22 the iPhone showed no card. On these 80 it showed 5. Chrome's built-in model, with the same rules on the same 80 sentences, showed 3.

Files: `heldout80-sentences.json` (the input, in order n01–n80), `iphone-heldout80-2026-11-23T21-53-58Z.json` (every answer), `iphone-heldout80.score.txt` (the count and each card's cause).
