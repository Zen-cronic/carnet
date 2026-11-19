# "Why?" on a real iPhone: how often does the dictionary visibly correct the model? (2026-11-19)

**Result.** 39 everyday sentences (school, work, shopping, going out, transport, sport) gave 27 mistake cards. With the shipping setting (dictionary tools on), the dictionary visibly corrected the model on **none** of them: 5 cards show a checked fact, and 21 hold the model's explanation back because the dictionary could confirm nothing in it. With the plain on-device model (no tools, debug flag `-whyTools off`), the dictionary visibly corrected it **twice**: on d06 and e04, both an être verb written with avoir. Decoding is greedy, so both repeat on the same build. They were captured again on the final build (screens below).

## Setup

- iPhone 17 Pro (iPhone18,1, iOS 26.7.1), online, branch `feat/why-path`, Debug. Apple Foundation Models through Firebase AI Logic, on-device route only, greedy decoding.
- One app launch per sentence: `-demoText "<sentence>" -autoCheck -autoWhy all`. The app checks the sentence as it always does (no tools, then the dictionary checker). It then runs "Why?" on each card in turn and prints one JSON line per card. The sheet opens by itself on the first card the dictionary corrected, and the app saves a picture of its screen (`-whyShot`, `-checkShot`).
- "Why?" asks the model about one change: the learner's sentence, the corrected sentence, and wrong → right. It then runs every stated fact, and every gender or auxiliary claim in the explanation, through the dictionary checker. The sheet shows only facts the dictionary confirmed or corrected that concern the change's words (the changed words plus the two after them). A verb form is shown only when the change writes that form.
- The model's explanation is shown as the answer only when the dictionary confirmed a fact and overruled none. Otherwise it sits behind "The model's unchecked words" (nothing checked) or "What the model wrote" (the dictionary overruled it). The mistake cards already follow the same rule.
- Sentences:
  - d01–d22: errors with être verbs, everyday noun genders (bus, billet, addition, réunion, magasin, chaise, ordinateur) and agreement.
  - c23–c27: correct sentences, to catch false alarms.
  - e01–e12: a second batch of être verbs written with avoir, the error type that produced the corrections.
  - None of them is about family, and none is from the kill-test set.

## Results

| | Dictionary tools on (shipping) | No tools (`-whyTools off`) |
|---|---|---|
| Sentences checked on device | 39/39 | 39/39 |
| Mistake cards | 27 | 27 (same cards) |
| Cards showing a dictionary-checked fact | 5 | 8 |
| Explanation held back | 21 | 18 |
| "Why?" declined by the model (d02, guardrail) | 1 | 1 |
| **Visible "Corrected by dictionary. The model said …"** | **0** | **2 (d06, e04)** |
| Median "Why?" time | 3.5 s | 1.8 s |
| Median check time | 3.4 s | 3.4 s |

| | Sentence | Card | Tools on | No tools |
|---|---|---|---|---|
| d01 | Hier soir, j'ai allé au cinéma avec des amis. | no card | – | – |
| d02 | Ce matin, j'ai arrivé en retard au bureau. | retard → temps voulu | declined by the model | declined by the model |
| d03 | Le train a parti sans moi ce matin. | a → est | held | held |
| d04 | Nous avons resté au café jusqu'à minuit. | no card | – | – |
| d05 | Elle a tombé en courant au parc. | a tombé → est tombée | held | held |
| d06 | Les clients ont entré dans le magasin à neuf heures. | ont entré → sont entrés | held | entrer takes être in the passé composé (**corrected**, model said avoir) |
| d07 | Mon collègue a venu à la réunion en retard. | a → est | held | held |
| d08 | Il a devenu chef d'équipe au bureau. | a → est | held | held |
| d09 | Le bus a revenu à la gare après le match. | a → est | revenir takes être in the passé composé ✓ | held |
| d10 | Nous sommes allé au marché samedi matin. | allé → allés | held | held |
| d11 | Mes amies sont sorti au restaurant vendredi soir. | sorti → sorties | held | held |
| d12 | Après le concert, elles sont retourné à l'hôtel. | elles sont retourné → elles sont retournées | held | held |
| d13 | J'ai pris la bus pour aller au travail. | la → le | bus is masculine ✓ | bus is masculine ✓ |
| d14 | J'ai acheté une billet pour le concert. | une → un | held | billet is masculine ✓ |
| d15 | Le serveur a apporté un addition à notre table. | no card | – | – |
| d16 | Le réunion commence à dix heures. | Le → La | held | commencer takes avoir in the passé composé ✓ |
| d17 | Il y a une nouveau magasin près de la gare. | une → un | magasin is masculine ✓ | magasin is masculine ✓ |
| d18 | Je cherche un chaise libre dans la classe. | un → une | held | chaise is feminine ✓ |
| d19 | Mon ordinateur est cassée depuis hier. | cassée → cassé | held | held |
| d20 | La piscine est fermé le dimanche. | fermé → fermée | fermer takes avoir in the passé composé ✓ | held |
| d21 | Nous avons rentré tard après le match. | no card | – | – |
| d22 | Elle est arrivé à l'heure à son rendez-vous. | no card | – | – |
| c23–c27 | five correct sentences (cinéma, bus, magasin, monter + object, réunion) | no card | – | – |
| e01 | Les étudiants ont arrivé en retard au cours. | ont arrivé → sont arrivés | held | held |
| e02 | Nous avons parti du bureau à dix-huit heures. | avons parti → sommes partis | held | held |
| e03 | Mes collègues ont allé au restaurant à midi. | ont allé → sont allés | held | held |
| e04 | Le bus a arrivé à la gare à huit heures. | a → est | held | arriver takes être in the passé composé (**corrected**, model said avoir) |
| e05 | Les joueurs ont entré sur le terrain à vingt heures. | ont entré → sont entrés | held | held |
| e06 | J'ai resté à la bibliothèque tout l'après-midi. | no card | – | – |
| e07 | Mon amie a venu au concert avec moi. | a venu → est venue | held | held |
| e08 | Les clients ont parti sans payer l'addition. | payer → payé | held | held |
| e09 | Nous avons tombé sur un bon restaurant. | no card | – | – |
| e10 | Le prof a entré dans la classe à neuf heures. | prof → professeur | entrer takes être in the passé composé ✓ | prof is masculine ✓ |
| e11 | Mes amis ont revenu du cinéma très tard. | ont revenu → sont revenus | held | held |
| e12 | Elle a devenu membre du club de sport. | a devenu → est devenue | held | held |

## What happened

- **Corrections come from être verbs written with avoir, and only with the plain model.**
  - On d06 the model stated *entrer: avoir* as a fact.
  - On e04 it wrote "the verb 'arriver' takes the auxiliary 'avoir' when the subject is masculine".
  - The dictionary says both take être, so the sheet highlights the dictionary's fact.
  - With the tools, the model looks the verb up and doesn't state the wrong auxiliary. What it gets wrong instead (e04: "the sentence is in the future tense… the correct form is 'arrivera'") is nothing the dictionary can rule on, so the explanation is held back.
- **Verbs that take either auxiliary can't produce a correction.** For sortir, monter, descendre, retourner and rentrer the dictionary accepts both être and avoir, so "takes avoir" is never wrong for them.
- **Rulings the sheet hides on purpose.** The dictionary also "corrected" verb forms that the model had filed under the wrong tense or person: for example *arrivés* filed as a present form became *arrives*, and *est* filed as person 1 became *suis*. These rulings are accurate, but shown on the card they would suggest *arrives* or *suis* belongs in the sentence, so a form is shown only when the change writes it. That hid 7 rulings with tools and 9 without. The no-tools set also includes "amis is feminine" on d11, which is about a word outside the change.
- **The check screen has its own problems (not caused by this branch, also on `main`):**
  - d02 rewrites *en retard* as *en temps voulu*, and the model then declines to explain it (guardrail).
  - e08 drops *parti sans* and changes the meaning.
  - e10 rewrites *prof* as *professeur* and misses *a entré*.
  - Seven errors get no card at all: d01, d04, d15, d21, d22, e06 and e09.
  - The five correct sentences raised no false alarms.

## For filming (everyday sentences)

1. **"Le bus a arrivé à la gare à huit heures."**: tap "Why?" on *a → est*. The highlighted fact is *arriver takes être in the passé composé*, with "Corrected by dictionary. The model said avoir." under it, and the model's own text sits under "What the model wrote". 1.9–3.0 s on the iPhone. See `iphone-why-corrected-e04-bus-tools-off.png`; the result screen is `iphone-check-e04-bus.png`.
2. **"Les clients ont entré dans le magasin à neuf heures."**: tap "Why?" on *ont entré → sont entrés*. The highlighted fact is *entrer takes être in the passé composé*, with "The model said avoir." under it, in 1.8 s (`iphone-why-corrected-d06-magasin-tools-off.png`).
3. **"J'ai pris la bus pour aller au travail."** or **"Il y a une nouveau magasin près de la gare."**: the clean confirmed case, *bus is masculine* / *magasin is masculine* with "Checked by dictionary". It works on the shipping build in both modes. The screen saved for this case uses the same correction in "Je pense que tu as pris la bus ce matin.", in 2.3–2.9 s (`iphone-why-checked-bus.png`).

Cases 1 and 2 need "Why?" to run without the dictionary tools. The shipping build has them on, and there "Why?" on the same card shows the held-back state, "The dictionary couldn't check anything in the model's explanation" (`iphone-why-held-e04-bus-tools-on.png`). Switching the default is a one-line change (`WhyExplainer.useTools`). It is also faster (1.8 s median against 3.5 s).

## Other device checks on the same branch

- **Check with the on-device badge:** "Je pense que tu as pris la bus ce matin." gives one card (*la → le*, *bus is masculine*), the badge "Checked on this iPhone with Apple Foundation Models", in 2.4–2.9 s. "Why?" on it says "Explained on this iPhone with Apple Foundation Models".
- **Listening pack:** the bundled pack `week-2026-11-18-2232` is installed (`manifest.json`, `s1.m4a`–`s6.m4a`). `-startTab listen -listenOpen s1 -listenExplain 0` opens scene 1 and runs "Explain this line" on `apple-foundation-models-system-language-model` in 3.2 s. Playback was not tapped (no one was at the phone).
- **Simulator vs iPhone:** an earlier 30-sentence run on this branch gave the same shown facts and verdicts on the iPhone and the iOS 26.5 Simulator.

## Files

- `iphone-tools-on.json`, `iphone-tools-off.json`: for each sentence, the check (corrected sentence, verdict, time). For each card: the model's raw explanation and facts, the dictionary's ruling on each, the lookups, what the sheet shows, and the time.
- `iphone-*.png`: screens saved by the app on the iPhone (the in-app capture leaves out the status bar).
