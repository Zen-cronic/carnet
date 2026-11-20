# Rewrites kept out of the check screen, and "Explain this line" gated like "Why?" (2026-11-20)

**Result.** On the iOS 26.5 Simulator, the check screen no longer shows the model's meaning changes as fixes. *en retard → en temps voulu*, *à la maison → chez moi*, *prof → professeur*, a dropped *parti sans* and *on est → nous sommes* are all left out, and the learner's own words stay in the corrected sentence. Real grammar fixes in the same stretch still show (*le prof a entré* → *le prof **est** entré*). On the 20-sentence kill test, the check screen catches 19 of 25 planted errors with 0 wrong facts, the same as before this change, and false alarms do not rise (0 with no tools, 2 with tools). "Explain this line" now shows the lesson's meaning and dictionary-checked facts first. The model's own text is either muted or behind "The model's unchecked words".

## Rules added (generic, in `ios/Carnet/Check/CheckPresentation.swift`, `RewriteGuard`)

Every change in the model's corrected sentence is split into parts. Parts are matched word for word when both sides have the same number of words. Otherwise they are matched by forms of the same word. A part is left out, with the learner's words put back, when:

1. **Agreement that was already right.** An adjective or past participle is changed away from the gender and number the sentence settles, and the learner's form already agreed. The sentence settles the head in two cases:
   - the noun right before the word, with its determiner;
   - the subject of être, sembler, devenir, rester or paraître (a noun phrase, or il/elle/ils/elles).

   When the sentence doesn't settle the head, the change stays. That covers nouns of different genders in the subject, "je", a reflexive, and a determiner that disagrees with the dictionary.
2. **Change of meaning, with no grammar fact from the dictionary behind it:**
   - words that carry meaning are deleted (a noun, verb, adjective, number, or a negation such as *pas*);
   - a word is swapped for a different word, including a clipped or informal word written out in full (*ciné → cinéma*);
   - a phrase is replaced by a phrase built from other words;
   - a subject pronoun is swapped for another person (*on → nous*);
   - a small word is turned into the form of avoir or être it sounds like (*à → a*), but the sentence gives it no verb reading (no subject pronoun before it, no past participle after it).

   The model's own explanation no longer keeps such a change.

These still count as fixes:
- swaps of articles, prepositions, pronouns and avoir/être forms (*la → le*, *ai → suis*, *il à fini → il a fini*);
- another form of the same word (*allé → allés*);
- a word added where nothing was;
- the fix of a word that doesn't exist (*lisé → lu*).

When a part is left out, another part in the same stretch stays only in two cases:
- the dictionary explains it on its own (an article before a noun, or avoir/être before a participle);
- the stretch is word for word and the part is an adjective or participle agreement.

So *sans payer → payé* goes with the dropped *parti sans*, and *arrivé à → arrivée a* keeps *arrivée*.

"Explain this line" (`LineExplainPresentation` in `ios/Carnet/Listening/LineExplainer.swift`) follows the "Why?" rule:
- It shows facts the dictionary confirmed or corrected about words in the line, and verb forms only when the line says them.
- When there is at least one such fact, those facts come first, then the lesson's meaning, then "What the model wrote" in muted type.
- When there is none, it shows the lesson's meaning (the pack gloss), says the dictionary couldn't check the explanation, and puts the model's meaning and notes behind "The model's unchecked words".
- The sheet is a scroll view, so nothing is cut off.

The kill-test export now has a third view, **shown**: the check screen's corrected sentence and cards. `npm run eval:score` prints it.

## Setup

- iOS 26.5 Simulator (iPhone 17 Pro clone) on the M5 Pro. Apple Foundation Models through Firebase AI Logic, on-device route only, greedy decoding. The Simulator matches the iPhone (see `2026-11-19-why-hunt`).
- **Before** = `main` 3c40dbc. **After** = branch `fix/check-rewrites`. Each sentence gets one app launch: `-demoText "<sentence>" -autoCheck`. The app's `WHY_CHECK` line records the corrected sentence and the cards. A screenshot is taken after each launch.
- Sentences: the 39 everyday sentences from `2026-11-19-why-hunt`, plus x01–x07 (*la mer est très froide*, *j'ai rentré à la maison*, *on est allés*) and y01–y08 (more phrasings of *… est très froide*). The full list is in `sentences.tsv`. None is about family.

## Before and after (check screen)

| | Sentence | Before (cards; corrected sentence) | After |
|---|---|---|---|
| d02 | Ce matin, j'ai arrivé en retard au bureau. | *retard → temps voulu*; "… en temps voulu au bureau." | no card; the learner's sentence |
| e08 | Les clients ont parti sans payer l'addition. | *payer → payé*; "Les clients ont payé l'addition." | no card; the learner's sentence |
| e10 | Le prof a entré dans la classe à neuf heures. | *prof → professeur*; "Le professeur est entré …" | *a → est* (entrer takes être); "Le prof est entré …" |
| x04 | Hier soir, j'ai rentré à la maison très tard. | *maison → chez moi*; "… rentré chez moi …" | no card; the learner's sentence |
| x05 | Après le travail, j'ai rentré à la maison en bus. | *maison → chez moi* | no card |
| x06 | J'ai rentré à la maison après le cinéma avec mes amis. | *maison → chez moi*; "J'ai rentré chez moi …" | *J'ai → Je suis*; "Je suis rentré à la maison …" |
| x07 | On est allés à la plage samedi, la mer était froide. | *On est → Nous sommes* | no card; the learner's sentence |
| d21 | Nous avons rentré tard après le match. | no card (the old rule took avoir → être for a word swap) | *avons rentré → sommes rentrés* |
| d22 | Elle est arrivé à l'heure à son rendez-vous. | no card (the model also wrote *a* for *à*; the old rule dropped the whole stretch) | *arrivé → arrivée*; *à* kept |
| x01–x03, y01–y08 | … la mer est très froide … (11 phrasings) | no card | no card |
| the other 36 | | unchanged | unchanged |

- **Not reproduced: *froide → froid*.** Greedy decoding left *froide* alone in all 11 phrasings on the Simulator, so the agreement rule is shown by unit tests only:
  - *La rivière est très glacée* → *glacé* is left out;
  - *une soupe chaude* → *chaud* is left out;
  - *Elles sont fatiguées* → *fatigués* is left out;
  - *La rivière n'est pas glacé* → *glacée* is kept;
  - *Le chat de ma voisine est noire* → *noir* is kept, because the subject doesn't settle it.
- **Fixed after the first Simulator pass.** The first version of the rules kept two wrong changes:
  - *ferme à vingt heures* → *a* on c25, a false alarm the old swap rule had caught;
  - *Mon amie est venu*, because "est" was read as a noun.

  Both are fixed in 25444d9, and the table is from the rerun.
- **Still missed by the model** (no change from before): *j'ai rentré* on x04/x05, *ont parti* on e08, and the seven errors with no card listed in the why-hunt README.

Screens: `simulator-check-<id>-before.png` / `-after.png` for d02, e08, e10, x04. Raw lines: `checks-before.jsonl`, `checks-after.jsonl`, `checks-probe-*.jsonl`.

## Before and after ("Explain this line", scene 1, key line *est présentement interrompu*)

| | Before | After |
|---|---|---|
| Shown as the explanation | The model's meaning, then "Listen for: **est**: This is a verb, but it is not conjugated. It is a preposition…" in body type | "Meaning, from the lesson: *is currently suspended*", then "The dictionary couldn't check anything in the model's explanation…" |
| The model's notes | In full, as the answer | Behind "The model's unchecked words" |
| Facts | "Grammar facts", below the cut-off, lists all 3 claims; unchecked ones are marked "not in the dictionary", and the confirmed one is about *station*, which isn't in the line | All 3 left out (2 unchecked, 1 about a word not in the line), counted in the footer |
| Sheet | List cut off at the medium height | Scroll view; the whole answer fits at medium height (`simulator-explain-line-after.png`) and at full height (`-after-large.png`) |

When the dictionary does confirm a fact, the fact comes first. On key line 1, *Des autobus navettes circulent gratuitement*, the sheet shows "autobus is masculine, Checked by dictionary", then the lesson's meaning, then "What the model wrote (not checked)" in muted type (`simulator-explain-checked-fact-after.png`). Console lines are in `explain-line-console.txt`.

**The sheet's height** is set by the scene screen (`SceneView`: `presentationDetents([.medium, .large], selection: $detent)`, default `.medium`). That setting overrides a detent set inside the sheet, so it opens at medium height and scrolls. To open it at full height, set the default to `.large` in `SceneView` (one line, not changed here).

## Kill test (20 sentences, 25 planted errors, Simulator)

`simulator-killtest-2026-11-20T20-20-12Z.json`, scored with `npm run eval:score -- simulator-killtest-2026-11-20T20-20-12Z.json --out simulator-killtest.score.json`:

| Measure | Off, raw | On, raw | Off, checked | On, checked | **Off, shown** | **On, shown** |
|---|---|---|---|---|---|---|
| Wrong grammar facts | 3 | 2 | 0 | 0 | **0** | **0** |
| Planted errors caught (of 25) | 19 | 19 | 19 | 19 | **19** | **19** |
| False alarms (3 correct sentences) | 1 | 3 | 1 | 3 | **0** | **2** |
| Median latency (s) | 3.5 | 10.2 | 3.5 | 10.2 | 3.5 | 10.2 |
| Answered on device | 19/20 | 20/20 | 19/20 | 20/20 | 19/20 | 20/20 |

- **The product (no tools, then the dictionary checker) stays at 19/25 with 0 wrong facts.** Earlier figures were 19/25, 0 wrong facts and 1 false alarm (checked view, `2026-11-18-past-mistakes`, Simulator 4.7 s and iPhone 3.3 s median). This run gives 19/25, 0 wrong facts, 1 false alarm checked and 0 shown. The "Why?" branch's new auxiliary-phrase checks do not move the kill-test numbers: the checked view has no wrong facts with or without them.
- **Same answers, old screen.** The same export was replayed through the check screen on `main` 3c40dbc (`replay-old-screen.json`, scored in `replay-old-screen.score.txt`). The replay harness gives exactly the app's own shown view on this branch for all 40 answers. The old screen also scores 19/25, 0 wrong facts and 0 / 2 false alarms, so the new rules cost no caught error. They change two answers:
  - **s02, no tools:** *resté → vécu* (the model's rewrite, with its reason) is now left out.
  - **s01, tools on:** *allé voir la → vu le* becomes *la → le* only, and *allé voir* goes back.
- Tools on still misses the latency bar (10.2 s median on the Simulator) and states two wrong facts in the raw view. That is unchanged and not used by the app.
- The shown view exports no structured facts. Its fact lines are the dictionary's own, so only explanation text is scored there.

## Checks

- Swift tests on the Simulator: 116 passed (94 before; 22 new in "Check screen" and "Listening: what the explain sheet shows"). None of the test sentences uses a word from `eval/killtest/sentences.json`.
- `npm test`: 39 passed (38 before; 1 new for the shown view).
