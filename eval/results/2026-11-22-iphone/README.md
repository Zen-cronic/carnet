# iPhone run of the current build: kill test and a "Your words were right" hunt (2026-11-22)

iPhone 17 Pro (iPhone18,1), iOS 26.7.1, Apple Intelligence on, `SystemLanguageModel` "available". Debug build of main `cd61f3f`, installed over the existing app (no data removed). Apple's on-device model through Firebase AI Logic, on-device route only, greedy decoding, the dictionary checker on. Wi-Fi was on; airplane mode was not used (see "Not covered" below). The check itself makes no network call: every answer below reports `apple-foundation-models-system-language-model`.

## 1. Kill test, 20 sentences

Launched with `-autorunKillTest` (tools off, then tools on, in one launch, started 11:43 EST). The export was copied off the phone from the app's Documents folder (Debug file sharing) and scored with `npm run eval:score`: `killtest-2026-11-22T16-46-57Z.json`, `.score.json`, `.score.txt`.

| Measure | Tools off, shown (the app) | Tools off, raw (model alone) | 2026-11-18 iPhone, tools off, shown/checked | Bar |
|---|---|---|---|---|
| Planted errors caught (of 25) | **19** | 19 | 19 | ≥ 19 |
| Wrong grammar facts shown | **0** | 3 | 0 | 0 |
| False alarms (3 correct sentences) | **0** | 1 | 1 (the screen rules that hide it came later) | — |
| Median time per sentence | **3.2 s** | 3.2 s | 3.3 s | ≤ 8 s |
| Answered on device | 19/20 | 19/20 | 19/20 | — |
| Retried after a decoding failure | 1 (s01, answered, 12.1 s) | | 1 (s01) | — |
| Failed | 1 (s18, decoding failure after the retry) | | 1 (s18) | — |

Tools on (kept for comparison, not the shipped path): 19/25 caught, 0 wrong facts shown (2 raw), 2 false alarms shown, median 5.1 s, 80 tool calls.

**Verdict: PASS** on the committed bar (19/25 caught, 0 wrong facts shown). The scorer's product verdict is also PASS.

- All 20 tools-off answers (raw and checked) are byte-identical to both 2026-11-18 iPhone runs (`../2026-11-18-past-mistakes/`, run A, and `../iphone17pro-2026-11-18-checked/`).
- All 40 answers, including what the screen shows, are byte-identical to the latest Simulator run (`../2026-11-21-try-it/killtest-2026-11-22T00-51-49Z.json`).
- So the phone and the Simulator give the same answers. Only latency differs: 3.2 s median on the phone, against 3.3 s on 11-18.
- No sentence produced a change the dictionary turned down (`shown.upheld` is empty in both runs).

## 2. Hunt for a live "Your words were right" card

The card appears when the model changes a learner's correct word with a wrong gender or être/avoir fact and the dictionary turns the change down. We ran correct everyday sentences through the same check the Write tab uses: on-device, no tools, then the dictionary checker and the screen's presentation rules. Started with the Debug flag `-tryIt -tryItHunt 3`. Round 3 reads its sentences from `Documents/try-it-hunt-sentences.json`, copied to the phone with `devicectl device copy to`, and needs no rebuild per list. Each sentence ran once: greedy decoding gives the same answer every time, and every answer that overlaps an earlier Simulator hunt matched it.

| File | Sentences | Turned-down changes |
|---|---|---|
| `hunt-a-try-it-hunt-r3-2026-11-22T16-51-40Z.json` | 63: Try it step 2, w3, w4, then 60 everyday sentences (school, work, shopping, going out, transport). Built around masculine nouns ending in -e, feminine nouns that end in a consonant, and correct être verbs | **0** |
| `hunt-b-try-it-hunt-r3-2026-11-22T16-53-13Z.json` | 12: nouns the model called feminine in the first file (magazine, dessert, lait) with the article next to them, and avoir-only verbs (marcher, courir, voyager, nager, attendre, dormir) | **0** |

**Result: no hit in 75 sentences on the iPhone** (0 errors, median 3.4 s). Together with the 45 sentences of `../2026-11-21-try-it/`, the shipping check has not produced the card live on any of 120 correct everyday sentences. Summary and every row: `hunt.json`.

- **w3** ("J'ai acheté un nouveau téléphone au magasin.") and **w4** ("Nous sommes allés à la bibliothèque après les cours.") show no card and no turned-down change on the phone. w4's raw answer rewrites the sentence (*nous étés*, *bibliothéque*), and the screen's rules put the learner's words back. The phone's answers are identical to the Simulator's.
- **Try it step 2** ("Après le cours, je range la salle.") **does not reproduce live on the iPhone.** The model lists *la salle → la salle* with "salle féminin", which is right and changes nothing, so there is nothing to turn down. Its answer is identical to the Simulator's. The step's "Prepared example, not a live check" label stays correct.
- **Why there are no hits.** The model does state wrong genders: *magazine* (3 times), *dessert* and *lait* are called feminine. But it states them on a "change" that leaves the words as they were (`magazine -> magazine`). The checker corrects or drops those facts (12 facts in 9 sentences), but a mistake with no change is never a card, so the learner sees nothing. It never wrote the matching article change (*un magazine → une magazine*). The model never changed a correct être verb to avoir, or an avoir verb to être.
- **Cards on correct sentences** (false alarms the hunt saw on the screen; none involve a gender or auxiliary fact):
  - "à vélo → en vélo" twice;
  - "ne marche plus → marche toujours", which changes the meaning;
  - "arrivés → arrives" and "rentré → rentre", which drop the accent: both new words exist, so the non-word guard lets them through;
  - "un ami → mon ami".

  These are product findings, not changed here.

## 3. Device screenshots

The phone's own screens were captured by the app (Debug `-checkShot`, and a new Debug `-screenShot <name>` flag that draws the window after `-screenShotDelay` seconds). These pictures have no status bar. The live correction card is a real check of "J'ai pris la bus pour aller au travail." (`-demoText … -autoCheck`), so it is also the first entry in this phone's notebook and the Dictionary record's one check. No trust card was captured, because the hunt found none.

## Not covered

- **Airplane mode.** The run was made online. The check's route is on-device only (a call fails rather than leaving the phone), but no export here was made with the radio off. For an airplane-mode rerun, someone must turn on airplane mode by hand on the phone: Control Center → Airplane Mode on, Wi-Fi tile grey. With the phone still on USB, run `xcrun devicectl device process launch --terminate-existing --device <id> com.kaungzinhein.carnet -- -autorunKillTest`, then copy the export off as above.
- **Swift unit tests** were not run for this change (device only). The Debug build compiles, and the two eval changes are `#if DEBUG`.
