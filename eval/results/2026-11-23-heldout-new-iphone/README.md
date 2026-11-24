# 80 new correct sentences on the iPhone, after the second round of rule fixes (2026-11-23)

The check's rules were changed on 2026-11-23 to put back five kinds of change the model makes to correct French (a swap between two words the dictionary doesn't list, a tense the sentence doesn't call for, an added word that isn't a small grammar word, "the" added before a number, and "en" rewritten as "dans" or "sur" with an article), and the verb list grew from 416 to 1,008 verbs. Those fixes were written while looking at the 80 sentences of `../2026-11-23-heldout80-iphone/`, so those are in-sample now: on replay they show no card.

To measure the fixed rules on French they hadn't seen, a new set of 80 correct everyday sentences was written and published before any code changed (suite `research/kcx3-2026-11-23/PREREG-RULES2.md`), the rules were frozen and pushed, and the set ran once on the iPhone 17 Pro: Apple's on-device model, no tools, then the dictionary checker and the check screen.

| Measure | Result |
|---|---|
| Sentences with a card | **6 of 80** (6 cards) |
| Wrong grammar facts shown | 0 |
| Answered on device | 79 of 80 (1 model error, no card) |
| Median time | 3.3 s |

None of the six cards is one of the five kinds fixed in this round. They are new kinds:

- an adverb deleted ("aujourd'hui");
- "son amie" → "sa amie", shown with the true fact "amie is feminine": "son" is right before a vowel, so the change is wrong even though the fact is not;
- a singular noun made plural ("photographie" → "photographies");
- a participle given an agreement the sentence doesn't call for ("m'a rendu" → "rendue" after avoir; "je me suis trompé" → "trompée", where "je" can be either);
- "de" deleted from "travailler de chez lui".

Replaying the recorded answers on these rules (no model calls): the iPhone kill test of 2026-11-23 still gives 19 of 25 caught, 0 wrong facts and 0 false alarms with tools off; with tools on, one false alarm fewer (s18's "je suis" → "j'étais"). The 75 everyday sentences of 2026-11-22 still show no card.

Files: `heldout-new-sentences.json` (the input, in order r01–r80), `iphone-heldout-r-2026-11-24T00-07-40Z.json` (every answer), `iphone-heldout-new.score.txt` (the count and each card's cause).
